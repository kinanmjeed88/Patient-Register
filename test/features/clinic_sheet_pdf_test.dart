import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/prescriptions/data/prescriptions_repository.dart';
import 'package:clinic_app/features/prescriptions/ui/clinic_sheet_pdf.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('A4 PDF lays out the review line after a populated treatment list',
      () async {
    final pdf = await buildClinicSheetPdf(
      patient: PatientDetails(
        id: 'p1',
        fullName: 'أحمد محمد علي',
        phone: '07700000000',
        isActive: true,
        dateOfBirth: DateTime(1968, 1, 1),
        address: 'بابل - الحلة',
      ),
      record: MedicalRecordSummary(
        id: 'r1',
        patientId: 'p1',
        visitDate: DateTime.utc(2026, 12, 20),
        pmh: 'Hypertension and Type 2 Diabetes Mellitus',
        ph: 'No previous surgical history',
        complaint: 'Cough with shortness of breath on exertion',
        ecg: 'Normal sinus rhythm',
        echo: 'Preserved LV systolic function, EF 55%',
        cathReport: 'No previous cardiac catheterization',
        labTests: 'CBC, RBS, HbA1c, Lipid Profile, Renal Function',
      ),
      prescription: PrescriptionSummary(
        id: 'rx1',
        rxNumber: 1,
        visitDate: DateTime.utc(2026, 12, 20),
        medicalRecordId: 'r1',
        reviewAfter: 'بعد أسبوعين من بدء العلاج',
        items: const [
          DrugItem(name: 'Aspirin tab 100 mg', note: 'مرة واحدة يومياً'),
          DrugItem(name: 'Plavix tab 75 mg', note: 'مرة واحدة يومياً'),
          DrugItem(name: 'Metoprolol tab 50 mg', note: 'نصف قرص يومياً'),
          DrugItem(name: 'Rosuvastatin tab 40 mg', note: 'مرة يومياً'),
          DrugItem(
            name: 'Pantoprazole tab 40 mg',
            note: 'مرة واحدة يومياً قبل تناول الطعام',
          ),
        ],
      ),
      now: DateTime.utc(2026, 12, 20),
    );

    final pdfText = latin1.decode(pdf);
    expect(pdfText.substring(0, 5), '%PDF-');
    expect(pdf.length, greaterThan(1000));
    // A single pw.Page must stay a single physical PDF page, even with
    // populated history, investigations, treatments, and a review line.
    expect(RegExp(r'/Type\s*/Page\b').allMatches(pdfText), hasLength(1));
  });
}
