import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
import 'package:printing/printing.dart';

import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/strings.dart';

/// Shows the clinic sheet before printing. Closes with the chosen style
/// (true = color) when the user prints, and with null when they go back.
class SheetPreviewScreen extends StatefulWidget {
  const SheetPreviewScreen({super.key, required this.sheet});

  /// The finished PDF in the requested style.
  final Future<Uint8List> Function({required bool colorVersion}) sheet;

  @override
  State<SheetPreviewScreen> createState() => _SheetPreviewScreenState();
}

class _SheetPreviewScreenState extends State<SheetPreviewScreen> {
  bool _colorVersion = false;

  // Keep one callback object per style: PdfPreview redraws whenever the
  // callback changes, so an inline closure would rebuild on every frame.
  late final LayoutCallback _blackAndWhiteLayout =
      (_) => widget.sheet(colorVersion: false);
  late final LayoutCallback _colorLayout =
      (_) => widget.sheet(colorVersion: true);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(sheetPreviewLabel)),
      body: PdfPreview.builder(
        build: _colorVersion ? _colorLayout : _blackAndWhiteLayout,
        initialPageFormat: PdfPageFormat.a4,
        useActions: false,
        dpi: 200, // Keeps the text sharp when zoomed in.
        onError: (_, error) => Center(child: Text(mapErrorToArabic(error))),
        // The whole page fits the screen; pinch or the mouse wheel zooms in.
        pagesBuilder: (_, pages) {
          final page = pages.single;
          return InteractiveViewer(
            minScale: 0.1,
            maxScale: 5,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Center(
                // The page is drawn on a transparent background.
                child: AspectRatio(
                  aspectRatio: page.aspectRatio,
                  child: ColoredBox(
                    color: Colors.white,
                    child: Image(
                      image: page.image,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 8,
            children: [
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, label: Text(sheetBlackAndWhite)),
                  ButtonSegment(value: true, label: Text(sheetColorPrint)),
                ],
                selected: {_colorVersion},
                onSelectionChanged: (selection) =>
                    setState(() => _colorVersion = selection.single),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(_colorVersion),
                icon: const Icon(Icons.print_outlined),
                label: Text(printAction),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
