import 'package:flutter_test/flutter_test.dart';

import 'package:clinic_app/features/appointments/data/appointments_repository.dart';
import 'package:clinic_app/features/appointments/data/fake_appointments_repository.dart';

void main() {
  group('FakeAppointmentsRepository contract (DB guards mirrored)', () {
    test('listDay keeps only the Baghdad day, oldest first', () async {
      final day = DateTime(2026, 12, 18, 12);
      final repo = FakeAppointmentsRepository(
        items: [
          AppointmentListItem(
            id: 'a-late',
            appointmentTime: DateTime.utc(2026, 12, 18, 15),
            endsAt: DateTime.utc(2026, 12, 18, 15, 15),
            status: 'scheduled',
            patientId: 'p1',
            patientName: 'أحمد علي',
            patientPhone: '+9647701112223',
          ),
          AppointmentListItem(
            id: 'a-early',
            appointmentTime: DateTime.utc(2026, 12, 18, 9),
            endsAt: DateTime.utc(2026, 12, 18, 9, 15),
            status: 'confirmed',
            patientId: 'p1',
            patientName: 'أحمد علي',
            patientPhone: '+9647701112223',
          ),
          AppointmentListItem(
            id: 'a-other-day',
            appointmentTime: DateTime.utc(2026, 12, 19, 9),
            endsAt: DateTime.utc(2026, 12, 19, 9, 15),
            status: 'scheduled',
            patientId: 'p1',
            patientName: 'أحمد علي',
            patientPhone: '+9647701112223',
          ),
        ],
      );

      final items = await repo.listDay(day);
      expect(items.map((a) => a.id), ['a-early', 'a-late']);
    });

    test('create accepts a future non-overlapping slot', () async {
      final repo = FakeAppointmentsRepository();
      final future = DateTime.now().add(const Duration(hours: 2));
      await repo.create(AppointmentDraft(
        patientId: 'p1',
        appointmentTime: future,
      ));
      final items = await repo.listDay(future);
      expect(items, hasLength(1));
      expect(items.first.durationMinutes, 15);
    });

    test('create rejects past times', () async {
      final repo = FakeAppointmentsRepository();
      final past = DateTime.now().subtract(const Duration(hours: 3));
      expect(
        () => repo.create(
          AppointmentDraft(patientId: 'p1', appointmentTime: past),
        ),
        throwsA(
          isA<FormatException>()
              .having((e) => e.message, 'message', 'appointment_in_past'),
        ),
      );
    });

    test('create rejects an overlapping slot (23P01 mirror)', () async {
      final base = DateTime.now().add(const Duration(hours: 4));
      final repo = FakeAppointmentsRepository(
        items: [
          AppointmentListItem(
            id: 'a1',
            appointmentTime: base,
            endsAt: base.add(const Duration(minutes: 15)),
            status: 'scheduled',
            patientId: 'p1',
            patientName: 'أحمد علي',
            patientPhone: '+9647701112223',
          ),
        ],
      );
      expect(
        () => repo.create(AppointmentDraft(
          patientId: 'p2',
          appointmentTime: base.add(const Duration(minutes: 10)),
        )),
        throwsA(
          isA<FormatException>()
              .having((e) => e.message, 'message', 'conflict'),
        ),
      );
    });

    test('updateStatus follows the state machine', () async {
      final base = DateTime.now().add(const Duration(hours: 6));
      final repo = FakeAppointmentsRepository(
        items: [
          AppointmentListItem(
            id: 'a1',
            appointmentTime: base,
            endsAt: base.add(const Duration(minutes: 15)),
            status: 'scheduled',
            patientId: 'p1',
            patientName: 'أحمد علي',
            patientPhone: '+9647701112223',
          ),
        ],
      );

      await repo.updateStatus('a1', status: 'confirmed');
      expect((await repo.getById('a1'))?.status, 'confirmed');

      await repo.updateStatus('a1', status: 'completed');
      expect((await repo.getById('a1'))?.status, 'completed');

      expect(
        () => repo.updateStatus('a1', status: 'confirmed'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'invalid_status_transition',
          ),
        ),
      );
    });
  });

  test('unrestricted appointment update flags survive JSON round trip', () {
    final draft = AppointmentDraft(
      id: 'a1',
      patientId: 'p2',
      appointmentTime: DateTime.utc(2026, 12, 25, 10),
      status: 'completed',
      updatePatient: true,
      updateStatus: true,
    );
    final decoded = AppointmentDraft.fromJson(draft.toJson());
    expect(decoded.updatePatient, isTrue);
    expect(decoded.updateStatus, isTrue);
    expect(decoded.patientId, 'p2');
    expect(decoded.status, 'completed');
  });
}
