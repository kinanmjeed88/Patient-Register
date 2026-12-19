import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:clinic_app/features/suggestions/data/suggestions_repository.dart';
import 'package:clinic_app/features/suggestions/providers/suggestions_providers.dart';

/// Autocomplete text field (approved scope extension, user 2026-12-19):
/// typing suggests the values already stored in this box's dictionary.
/// The suggestion list is drawn ABOVE the field, stacked one under the
/// other going up (the closest suggestion sits right on top of the box).
///
/// In [wordMode] the dictionary holds individual words and only the word
/// being typed is replaced on selection (the "المراجعة بعد" field).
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

  @override
  ConsumerState<SuggestionField> createState() => _SuggestionFieldState();
}

class _SuggestionFieldState extends ConsumerState<SuggestionField> {
  final _link = LayerLink();
  final _focus = FocusNode();
  OverlayEntry? _overlay;
  Timer? _debounce;
  List<String> _options = const [];

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _removeOverlay();
    _focus.removeListener(_onFocusChanged);
    widget.controller.removeListener(_onTextChanged);
    _focus.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!_focus.hasFocus) {
      // Delay so an option tap lands before the overlay disappears.
      Timer(const Duration(milliseconds: 180), _removeOverlay);
    }
  }

  void _onTextChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), _query);
  }

  /// The text the lookup runs on: everything, or the word being typed.
  String get _prefix {
    final text = widget.controller.text;
    if (!widget.wordMode) return text;
    final lastSpace = text.lastIndexOf(RegExp(r'\s'));
    return text.substring(lastSpace + 1);
  }

  Future<void> _query() async {
    if (!mounted) return;
    final prefix = _prefix;
    if (prefix.trim().isEmpty) {
      setState(() => _options = const []);
      _removeOverlay();
      return;
    }
    try {
      final values = await ref
          .read(suggestionsRepositoryProvider)
          .suggest(widget.scope, prefix);
      if (!mounted) return;
      setState(() => _options = values);
      if (values.isEmpty) {
        _removeOverlay();
      } else {
        _showOverlay();
      }
    } catch (_) {
      // The dictionary is an enhancement; never block typing on it.
      if (!mounted) return;
      setState(() => _options = const []);
      _removeOverlay();
    }
  }

  void _showOverlay() {
    _removeOverlay();
    final overlay = Overlay.of(context);
    _overlay = OverlayEntry(
      builder: (context) => Positioned(
        width: _fieldWidth(),
        child: CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          // The follower's bottom edge sits on the field's top edge, so the
          // list grows upward from the box.
          targetAnchor: Alignment.topLeft,
          followerAnchor: Alignment.bottomLeft,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(8),
            child: Column(
              // First suggestion ends up closest to the box.
              verticalDirection: VerticalDirection.up,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final option in _options)
                  InkWell(
                    onTap: () => _select(option),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: Theme.of(context).colorScheme.outlineVariant,
                          ),
                        ),
                      ),
                      child: Text(option, textAlign: TextAlign.right),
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
    if (widget.wordMode) {
      final text = widget.controller.text;
      final lastSpace = text.lastIndexOf(RegExp(r'\s'));
      final head = text.substring(0, lastSpace + 1);
      widget.controller.text = '$head$option ';
    } else {
      widget.controller.text = option;
    }
    widget.controller.selection =
        TextSelection.collapsed(offset: widget.controller.text.length);
    setState(() => _options = const []);
    _removeOverlay();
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
