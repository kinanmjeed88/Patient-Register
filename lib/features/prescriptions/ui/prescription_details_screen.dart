import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:printing/printing.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/age.dart';
import 'package:clinic_app/core/clinic_info.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/layout.dart';
import 'package:clinic_app/core/settings.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/time.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/providers/prescriptions_providers.dart';
import 'package:clinic_app/features/prescriptions/ui/clinic_sheet_lines.dart';
import 'package:clinic_app/features/prescriptions/ui/clinic_sheet_pdf.dart';
import 'package:clinic_app/features/prescriptions/ui/sheet_preview_screen.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';
import 'package:clinic_app/features/records/providers/records_providers.dart';

/// The answers of the print dialog.
enum _PrintChoice { preview, blackAndWhite, color }

/// Prescription details: numbered title, visit date, the one-line
/// treatments, "المراجعة بعد", and the A4 consultation-sheet print
/// (user 2026-12-19: letterhead + personal + vitals + record + treatments).
class PrescriptionDetailsScreen extends ConsumerWidget {
  const PrescriptionDetailsScreen({
    super.key,
    required this.prescription,
    required this.patientId,
  });

  final PrescriptionSummary prescription;
  final String patientId;

  Future<void> _printSheet(BuildContext context, WidgetRef ref) async {
    final choice = await showDialog<_PrintChoice>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(sheetPrintStyleTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(sheetPrintStyleHint),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(_PrintChoice.preview),
              icon: const Icon(Icons.visibility_outlined),
              label: Text(sheetPreviewLabel),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(_PrintChoice.blackAndWhite),
            child: Text(sheetBlackAndWhite),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(_PrintChoice.color),
            child: Text(sheetColorPrint),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    final patient = ref.read(patientDetailsProvider(patientId)).valueOrNull;
    if (patient == null) return;
    try {
      MedicalRecordSummary? record;
      final recordId = prescription.medicalRecordId;
      if (recordId != null) {
        final rows =
            await ref.read(recordsRepositoryProvider).listForPatient(patientId);
        for (final row in rows) {
          if (row.id == recordId) {
            record = row;
            break;
          }
        }
      }
      final vitals =
          await ref.read(vitalsRepositoryProvider).fetchForPatient(patientId);
      if (!context.mounted) return;

      final sheetImage = ref.read(sheetImageProvider);
      final sheetImageScale = ref.read(sheetImageScaleProvider);
      final sheetImagePosX = ref.read(sheetImagePosXProvider);
      final sheetImagePosY = ref.read(sheetImagePosYProvider);

      // Each style is built once, so the printer gets the very file that the
      // preview showed.
      final sheets = <bool, Future<Uint8List>>{};
      Future<Uint8List> sheet({required bool colorVersion}) =>
          sheets[colorVersion] ??= buildClinicSheetPdf(
            patient: patient,
            prescription: prescription,
            record: record,
            vitals: vitals,
            colorVersion: colorVersion,
            sheetImage: sheetImage,
            sheetImageScale: sheetImageScale,
            sheetImagePosX: sheetImagePosX,
            sheetImagePosY: sheetImagePosY,
          );

      final colorVersion = choice == _PrintChoice.preview
          ? await Navigator.of(context, rootNavigator: true).push<bool>(
              MaterialPageRoute(
                builder: (_) => SheetPreviewScreen(sheet: sheet),
              ),
            )
          : choice == _PrintChoice.color;
      if (colorVersion == null) return;
      final bytes = await sheet(colorVersion: colorVersion);
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: 'clinic-sheet-${prescription.rxNumber}.pdf',
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mapErrorToArabic(e))));
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    if (!ref.read(accountRoleProvider).isAdmin) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(deletePrescription),
        content: Text(deletePrescriptionConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirm),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(prescriptionsRepositoryProvider).delete(
            prescription.id,
            patientId: patientId,
          );
      ref.invalidate(patientPrescriptionsProvider(patientId));
      if (!context.mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mapErrorToArabic(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canManage = ref.watch(accountRoleProvider).isAdmin;
    final patient = ref.watch(patientDetailsProvider(patientId)).valueOrNull;
    final reviewText = prescription.reviewAfter?.trim() ?? '';
    final review = reviewText.isEmpty ? null : reviewText;

    return Scaffold(
      appBar: AppBar(
        title: Text(prescriptionTitle(prescription.rxNumber)),
        leading: IconButton(
          tooltip: back,
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            final navigator = Navigator.of(context);
            if (navigator.canPop()) {
              navigator.pop();
            } else {
              context.go('/patients/$patientId');
            }
          },
        ),
      ),
      body: CenteredContent(
        maxWidth: kDetailMaxWidth,
        child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          formatDate(prescription.visitDate),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        // One line per treatment, exactly as printed: `1- name  note`.
        for (var i = 0; i < prescription.items.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${i + 1}- ${treatmentRowText(prescription.items[i])}',
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
            ),
          ),
        if (prescription.notes != null && prescription.notes!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            '$notesLabel: ${prescription.notes}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
        if (review != null) ...[
          const SizedBox(height: 12),
          Text(
            fieldLineText(sheetReviewAfterLabel, review),
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ],
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: patient == null ? null : () => _printSheet(context, ref),
          icon: const Icon(Icons.print_outlined),
          label: Text(printSheetLabel),
        ),
        if (canManage) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => context.push(
              '/patients/$patientId/prescriptions/${prescription.id}/edit',
              extra: prescription,
            ),
            icon: const Icon(Icons.edit_outlined),
            label: Text(editAction),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => _delete(context, ref),
            icon: const Icon(Icons.delete_outline),
            label: Text(deletePrescription),
          ),
        ],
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
        ),
      ),
    );
  }
}
