import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/age.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/ui/prescription_pdf.dart';

/// Prescription details: numbered title, visit date and the drug list,
/// plus the A5 preview/print/share action (Phase 6).
class PrescriptionDetailsScreen extends ConsumerWidget {
  const PrescriptionDetailsScreen({
    super.key,
    required this.prescription,
    required this.patientId,
  });

  final PrescriptionSummary prescription;
  final String patientId;

  Future<void> _previewA5(BuildContext context, WidgetRef ref) async {
    final patient =
        ref.read(patientDetailsProvider(patientId)).valueOrNull;
    if (patient == null) return;
    try {
      final bytes = await buildPrescriptionPdf(
        prescription: prescription,
        patient: patient,
      );
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        documentName: 'prescription-${prescription.rxNumber}.pdf',
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mapErrorToArabic(e))));
    }
  }

  Widget _field(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          Text(value, style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final patient = ref.watch(patientDetailsProvider(patientId)).valueOrNull;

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
                crossAxisAlignment: CrossAxisAlignment.start,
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
            '$notesLabel: ${prescription.notes}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed:
              patient == null ? null : () => _previewA5(context, ref),
          icon: const Icon(Icons.print_outlined),
          label: const Text(previewA5),
        ),
        const SizedBox(height: 8),
        if (patient == null)
          const SectionLoading()
        else
          Text(
            '$patientLabel: ${patient.fullName} · '
            '${formatAge(patient.dateOfBirth)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }
}
