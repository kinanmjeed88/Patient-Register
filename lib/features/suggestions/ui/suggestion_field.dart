import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:clinic_app/core/arabic_keyboard.dart';
import 'package:clinic_app/core/arabic_text.dart';
import 'package:clinic_app/features/suggestions/providers/suggestions_providers.dart';

/// Autocomplete text field. Suggestions are complete saved field values and
/// appear above the input. In [wordMode], only the last word is searched and
/// replaced; this remains available for callers that explicitly need it.
class SuggestionField extends ConsumerStatefulWidget {
  const SuggestionField({
    super.key,
    required this.controller,
    required this.scope,
    this.label,
    this.hint,
    this.maxLines = 1,
    this.keyboardType,
    this.validator,
    this.wordMode = false,
    this.textDirection,
    this.convertArabicKeyboard = false,
    this.convertToArabicKeyboard = false,
    this.capitalizeFirst = false,
    this.readOnly = false,
  });

  final TextEditingController controller;
  final String scope;
  final String? label;
  final String? hint;
  final int maxLines;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;

  /// Suggest words instead of full values.
  final bool wordMode;

  /// Input direction (e.g. LTR for English drug names on an RTL page).
  final TextDirection? textDirection;

  /// Convert Arabic-keyboard-layout keystrokes to the English characters
  /// on the same keys as they are typed (see `arabic_keyboard.dart`).
  /// Used by the prescription drug-name field so medicine names stay
  /// English even when the OS keyboard is left on Arabic.
  final bool convertArabicKeyboard;

  /// Convert English-layout keystrokes to the Arabic characters on the
  /// same keys as they are typed (see `arabic_keyboard.dart`), the
  /// reverse of [convertArabicKeyboard]. Used by the prescription note
  /// field, which always holds Arabic text. **Windows only**: on other
  /// platforms the field behaves normally, so phone keyboards are
  /// untouched.
  final bool convertToArabicKeyboard;

  /// Uppercase the first letter as the user types (runs after the Arabic
  /// keyboard conversion, so converted drug names are capitalized too).
  final bool capitalizeFirst;

  /// Display the stored value without allowing edits or suggestion selection.
  final bool readOnly;

  @override
  ConsumerState<SuggestionField> createState() => _SuggestionFieldState();
}

class _SuggestionFieldState extends ConsumerState<SuggestionField> {
  final _link = LayerLink();
  final _focus = FocusNode();
  OverlayEntry? _overlay;
  Timer? _debounce;
  Timer? _blurTimer;
  List<String> _options = const [];
  String _lastObservedText = '';
  TextEditingValue? _programmaticValue;
  int _queryVersion = 0;

  /// Keyboard/hover highlight inside the open suggestion menu (-1 = none).
  int _highlightedIndex = -1;

  @override
  void initState() {
    super.initState();
    _lastObservedText = widget.controller.text;
    _focus.onKeyEvent = _onKeyEvent;
    _focus.addListener(_onFocusChanged);
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(covariant SuggestionField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    oldWidget.controller.removeListener(_onTextChanged);
    widget.controller.addListener(_onTextChanged);
    _lastObservedText = widget.controller.text;
    _queryVersion++;
    _debounce?.cancel();
    _clearOptions();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _blurTimer?.cancel();
    _removeOverlay();
    _focus.removeListener(_onFocusChanged);
    widget.controller.removeListener(_onTextChanged);
    _focus.dispose();
    super.dispose();
  }

  /// [value] with its first letter uppercased; selection offsets shift
  /// by the expansion delta when the uppercase form is longer (ß -> SS).
  TextEditingValue _capitalizedValue(TextEditingValue value) {
    final capped = capitalizeFirstLetter(value.text);
    if (capped == value.text) return value;
    final delta = capped.length - value.text.length;
    int mapOffset(int offset) =>
        offset <= 0 ? 0 : (offset + delta).clamp(0, capped.length);
    final selection = value.selection;
    return value.copyWith(
      text: capped,
      selection: selection.isValid
          ? TextSelection(
              baseOffset: mapOffset(selection.baseOffset),
              extentOffset: mapOffset(selection.extentOffset),
            )
          : TextSelection.collapsed(offset: capped.length),
    );
  }

  void _onFocusChanged() {
    if (_focus.hasFocus) {
      _blurTimer?.cancel();
      _blurTimer = null;
      return;
    }
    // Delay so an option tap lands before the overlay disappears.
    _debounce?.cancel();
    _queryVersion++;
    _blurTimer?.cancel();
    _blurTimer = Timer(const Duration(milliseconds: 180), _clearOptions);
  }

  void _onTextChanged() {
    if (widget.readOnly) return;
    var value = widget.controller.value;
    if (_programmaticValue == value) {
      _programmaticValue = null;
      _lastObservedText = value.text;
      return;
    }
    // Selection/cursor changes alone do not require another lookup.
    if (value.text == _lastObservedText) return;
    if (widget.convertArabicKeyboard) {
      final converted = convertArabicKeyboardValue(value);
      if (converted.text != value.text) {
        // Setting the controller re-enters this listener synchronously;
        // the programmatic-value guard above absorbs that nested call,
        // and the lookup below then runs on the converted text.
        _programmaticValue = converted;
        widget.controller.value = converted;
        value = converted;
      }
    }
    // Honor an explicit test/debug platform override as well as the host
    // platform. This keeps Windows-only keyboard behavior testable on CI,
    // including Flutter versions with a separate platform abstraction.
    final platform =
        debugDefaultTargetPlatformOverride ?? defaultTargetPlatform;
    if (widget.convertToArabicKeyboard && platform == TargetPlatform.windows) {
      final converted = convertEnglishKeyboardValue(value);
      if (converted.text != value.text) {
        // Same reentrancy-safe pattern as the conversion above.
        _programmaticValue = converted;
        widget.controller.value = converted;
        value = converted;
      }
    }
    if (widget.capitalizeFirst) {
      final capitalized = _capitalizedValue(value);
      if (capitalized.text != value.text) {
        // Same reentrancy-safe pattern as the keyboard conversion above.
        _programmaticValue = capitalized;
        widget.controller.value = capitalized;
        value = capitalized;
      }
    }
    _lastObservedText = value.text;
    _queryVersion++;
    final version = _queryVersion;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), () => _query(version));
  }

  /// The text the lookup runs on: everything, or the word being typed.
  String get _prefix {
    final text = widget.controller.text;
    if (!widget.wordMode) return text;
    final lastSpace = text.lastIndexOf(RegExp(r'\s'));
    return text.substring(lastSpace + 1);
  }

  Future<void> _query(int version) async {
    if (!mounted || !_focus.hasFocus || version != _queryVersion) return;
    final prefix = _prefix;
    if (prefix.trim().isEmpty) {
      _clearOptions();
      return;
    }
    try {
      final values = await ref
          .read(suggestionsRepositoryProvider)
          .suggest(widget.scope, prefix);
      if (!mounted || !_focus.hasFocus || version != _queryVersion) return;
      setState(() {
        _options = values;
        _highlightedIndex = -1;
      });
      if (values.isEmpty) {
        _removeOverlay();
      } else {
        _showOverlay();
      }
    } catch (_) {
      // The dictionary is an enhancement; never block typing on it.
      if (!mounted || version != _queryVersion) return;
      _clearOptions();
    }
  }

  TextDirection _directionForSuggestion(String text) {
    if (widget.textDirection != null) return widget.textDirection!;
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(text)) {
      return TextDirection.rtl;
    }
    if (RegExp(r'[A-Za-z]').hasMatch(text)) return TextDirection.ltr;
    return Directionality.of(context);
  }

  void _showOverlay() {
    _removeOverlay();
    _overlay = OverlayEntry(
      builder: (context) => Positioned(
        width: _fieldWidth(),
        child: CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          // The list hangs below the field: the follower's top edge
          // sits on the field's bottom edge and suggestions stack
          // downward, first option closest to the box.
          targetAnchor: Alignment.bottomLeft,
          followerAnchor: Alignment.topLeft,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < _options.length; i++)
                  MouseRegion(
                    onEnter: (_) => _highlightOption(i),
                    cursor: SystemMouseCursors.click,
                    child: InkWell(
                      key: ValueKey('suggestion-${widget.scope}-${_options[i]}'),
                      // Never steal focus from the field on press: a mouse
                      // press on Windows used to blur the field, remove
                      // this overlay (180ms timer), and lose the tap
                      // before pointer-up fired onTap.
                      canRequestFocus: false,
                      // Select on press, not release, so a deliberate
                      // mouse click always lands.
                      onTapDown: (_) => _select(_options[i]),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: i == _highlightedIndex
                              ? Theme.of(context)
                                  .colorScheme
                                  .primaryContainer
                              : null,
                          border: Border(
                            bottom: BorderSide(
                              color: Theme.of(context)
                                  .colorScheme
                                  .outlineVariant,
                            ),
                          ),
                        ),
                      child: Builder(
                        builder: (context) {
                          final direction =
                              _directionForSuggestion(_options[i]);
                          return Text(
                            _options[i],
                            textDirection: direction,
                            textAlign: direction == TextDirection.ltr
                                ? TextAlign.left
                                : TextAlign.right,
                          );
                        },
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(_overlay!);
  }

  double _fieldWidth() {
    final box = context.findRenderObject() as RenderBox?;
    return box?.size.width ?? 300;
  }

  void _select(String option) {
    if (widget.readOnly) return;
    final currentText = widget.controller.text;
    final nextText = widget.wordMode
        ? '${currentText.substring(0, currentText.lastIndexOf(RegExp(r'\s')) + 1)}$option '
        : option;
    final nextValue = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextText.length),
    );

    // Ignore this programmatic controller notification so selecting a value
    // does not trigger a new query and reopen the same suggestion menu.
    _queryVersion++;
    _debounce?.cancel();
    _lastObservedText = nextText;
    if (widget.controller.value != nextValue) {
      _programmaticValue = nextValue;
      widget.controller.value = nextValue;
    }
    _clearOptions();
  }

  void _clearOptions() {
    if (mounted && _options.isNotEmpty) {
      setState(() {
        _options = const [];
        _highlightedIndex = -1;
      });
    } else {
      _options = const [];
      _highlightedIndex = -1;
    }
    _removeOverlay();
  }

  void _highlightOption(int index) {
    if (index == _highlightedIndex || index < 0 || index >= _options.length) {
      return;
    }
    if (mounted) setState(() => _highlightedIndex = index);
    _overlay?.markNeedsBuild();
  }

  /// Arrow keys move the highlight and Enter accepts it while the menu
  /// is open; everything else falls through to normal text editing.
  /// Attached to the field's own [FocusNode] so it runs before the
  /// editable text claims the key for cursor movement.
  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _options.isEmpty || _overlay == null) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final length = _options.length;
    if (key == LogicalKeyboardKey.arrowDown) {
      _highlightOption(
          _highlightedIndex < 0 ? 0 : (_highlightedIndex + 1) % length);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _highlightOption(_highlightedIndex < 0
          ? length - 1
          : (_highlightedIndex - 1 + length) % length);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _select(_options[_highlightedIndex >= 0 ? _highlightedIndex : 0]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _removeOverlay() {
    _overlay?.remove();
    _overlay = null;
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _link,
      child: TextFormField(
        controller: widget.controller,
        focusNode: _focus,
        readOnly: widget.readOnly,
        maxLines: widget.maxLines,
        keyboardType: widget.keyboardType,
        validator: widget.validator,
        textDirection: widget.textDirection,
        decoration: InputDecoration(
          labelText: widget.label,
          hintText: widget.hint,
        ),
      ),
    );
  }
}
