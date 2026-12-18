import 'package:flutter/material.dart';

import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';

/// Prescription details: numbered title, visit date and the drug list.
/// Phase 6 adds the A5 preview/print/share actions here.
class PrescriptionDetailsScreen extends StatelessWidget {
  const PrescriptionDetailsScreen({super.key, required this.prescription});

  final PrescriptionSummary prescription;

  Widget _field(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignmentDirectional.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          Text(value, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          prescriptionTitle(prescription.rxNumber),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 4),
        Text(
          formatDate(prescription.visitDate),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        for (var i = 0; i < prescription.items.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignmentDirectional.start,
                children: [
                  Text(
                    '${i + 1}. ${prescription.items[i].name}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  if (prescription.items[i].dose != null &&
                      prescription.items[i].dose!.isNotEmpty)
                    _field(context, doseLabel, prescription.items[i].dose!),
                  if (prescription.items[i].frequency != null &&
                      prescription.items[i].frequency!.isNotEmpty)
                    _field(
                      context,
                      frequencyLabel,
                      prescription.items[i].frequency!,
                    ),
                  if (prescription.items[i].duration != null &&
                      prescription.items[i].duration!.isNotEmpty)
                    _field(
                      context,
                      durationLabel,
                      prescription.items[i].duration!,
                    ),
                  if (prescription.items[i].instructions != null &&
                      prescription.items[i].instructions!.isNotEmpty)
                    _field(
                      context,
                      instructionsLabel,
                      prescription.items[i].instructions!,
                    ),
                ],
              ),
            ),
          ),
        if (prescription.notes != null &&
            prescription.notes!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            '${notesLabel}: ${prescription.notes}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
        const SizedBox(height: 24),
        // Phase 6: FilledButton.icon «معاينة A5» -> PdfPreview(print/share).
      ],
    );
  }
}
