import 'package:material_ui/material_ui.dart';

import '../core/errors.dart';
import '../core/strings.dart';

/// Loading block used by list/detail sections.
class SectionLoading extends StatelessWidget {
  const SectionLoading({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.all(24),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}

/// Empty-state block.
class EmptyBox extends StatelessWidget {
  const EmptyBox({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Center(child: Text(text)),
    );
  }
}

/// Error block with a retry button (spec section 8).
class SectionError extends StatelessWidget {
  const SectionError({super.key, required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(mapErrorToArabic(error), textAlign: TextAlign.center),
            const SizedBox(height: 8),
            FilledButton.tonal(
              onPressed: onRetry,
              child: Text(retry),
            ),
          ],
        ),
      ),
    );
  }
}

/// One vital-sign entry row as on the printed sheet: `Label: [n] [/ n]
/// unit`, always LTR and exactly one line tall. Shared by the patient
/// form (create/edit) and the patient-file vitals section so both edit
/// the numbers the same way.
class VitalNumberRow extends StatelessWidget {
  const VitalNumberRow({
    super.key,
    required this.label,
    required this.trailing,
    required this.fields,
    this.divider = '',
    this.readOnly = false,
  });

  final String label;
  final String trailing;
  final List<TextEditingController> fields;
  final String divider;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: [
            Text('$label:'),
            const SizedBox(width: 8),
            for (var i = 0; i < fields.length; i++) ...[
              SizedBox(
                width: 70,
                child: TextField(
                  controller: fields[i],
                  readOnly: readOnly,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.center,
                ),
              ),
              if (divider.isNotEmpty && i < fields.length - 1)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(divider),
                ),
            ],
            const SizedBox(width: 6),
            Text(trailing),
          ],
        ),
      ),
    );
  }
}
