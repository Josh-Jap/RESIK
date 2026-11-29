import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:resik/backend/backend.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PickupReqModel serialization & normalization', () {
    test('toMap and toInsertMap never send id_pickup=0 on insert', () {
      final reqWithZero = PickupReqModel(
        idPickup: 0,
        description: 'Blok B - Sampah menumpuk',
        idUsers: 3,
        category: 'Laporan Warga',
        status: 'pending',
      );

      expect(reqWithZero.toMap().containsKey('id_pickup'), isFalse);
      expect(reqWithZero.toInsertMap().containsKey('id_pickup'), isFalse);

      final reqWithPositiveId = reqWithZero.copyWith(idPickup: 12);
      expect(reqWithPositiveId.toMap()['id_pickup'], 12);
      expect(reqWithPositiveId.toInsertMap().containsKey('id_pickup'), isFalse);
    });

    test('photo length is bounded to 500 chars and shortLocation parses prefix', () {
      final longPhoto = 'a' * 700;
      final req = PickupReqModel(
        description: 'Depan Pos - Penuh',
        idUsers: 3,
        photo: longPhoto,
      );

      expect((req.toMap()['photo'] as String).length, 500);
      expect(req.shortLocation, 'Depan Pos');
    });

    test('statusLabel normalizes all status variants', () {
      expect(PickupReqModel(description: 'd', idUsers: 1, status: 'pending').statusLabel, 'Baru');
      expect(PickupReqModel(description: 'd', idUsers: 1, status: 'in_progress').statusLabel, 'Diproses');
      expect(PickupReqModel(description: 'd', idUsers: 1, status: 'completed').statusLabel, 'Selesai');
      expect(PickupReqModel(description: 'd', idUsers: 1, status: 'Selesai').statusLabel, 'Selesai');
    });
  });

  group('ScheduleModel date & status matching', () {
    test('explicit date matches only that exact date even when day is also set', () {
      final s = ScheduleModel(
        idSchedule: 1,
        time: '08:00',
        area: 'Blok A',
        type: 'Jenis: Organik',
        date: '2026-11-28',
        day: 'Sabtu',
      );

      expect(ScheduleModel.matchesDate(s, DateTime(2026, 11, 28)), isTrue);
      // Different Saturday should NOT match when explicit date is set
      expect(ScheduleModel.matchesDate(s, DateTime(2026, 11, 21)), isFalse);
      expect(ScheduleModel.matchesDate(s, DateTime(2026, 11, 29)), isFalse);
    });

    test('recurring day schedule matches when date is null or Pilih tanggal', () {
      final s1 = ScheduleModel(
        time: '08:00',
        area: 'Blok B',
        type: 'Jenis: Campuran',
        date: null,
        day: 'Sabtu',
      );
      final s2 = s1.copyWith(date: 'Pilih tanggal');

      expect(ScheduleModel.matchesDate(s1, DateTime(2026, 11, 28)), isTrue);
      expect(ScheduleModel.matchesDate(s1, DateTime(2026, 11, 21)), isTrue);
      expect(ScheduleModel.matchesDate(s1, DateTime(2026, 11, 27)), isFalse);
      expect(ScheduleModel.matchesDate(s2, DateTime(2026, 11, 28)), isTrue);
    });

    test('isCompletedStatus handles Selesai and completed case-insensitively', () {
      expect(ScheduleModel.isCompletedStatus('Selesai'), isTrue);
      expect(ScheduleModel.isCompletedStatus('selesai'), isTrue);
      expect(ScheduleModel.isCompletedStatus('completed'), isTrue);
      expect(ScheduleModel.isCompletedStatus('Completed'), isTrue);
      expect(ScheduleModel.isCompletedStatus('Baru'), isFalse);
    });

    test('ScheduleModel parses id_users and omits id_schedule<=0 in toMap', () {
      final s = ScheduleModel.fromMap({
        'id_schedule': 0,
        'time': '09:00',
        'area': 'Taman',
        'type': 'Jenis: Organik',
        'status': 'Baru',
        'id_users': 2,
      });
      expect(s.idUsers, 2);
      expect(s.toMap().containsKey('id_schedule'), isFalse);
      expect(s.toMap()['id_users'], 2);
    });
  });

  group('PaymentModel serialization', () {
    test('toMap omits id_payments when 0 or null', () {
      final p = PaymentModel(idPayments: 0, idUsers: 3, amount: 50000);
      expect(p.toMap().containsKey('id_payments'), isFalse);
    });
  });

  group('SupabaseService offline fallback & notifier sync', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      SupabaseService.instance.setCurrentUser(null);
    });

    test('createPickupRequest rejects invalid user id <= 0', () async {
      await expectLater(
        () => SupabaseService.instance.createPickupRequest(
          PickupReqModel(description: 'Test', idUsers: 0),
        ),
        throwsException,
      );
    });

    test('createPickupRequest & updatePickupStatus update notifiers and user list', () async {
      final beforeVersion = SupabaseService.instance.pickupVersion.value;
      final created = await SupabaseService.instance.createPickupRequest(
        PickupReqModel(
          description: 'Blok C - Tumpukan plastik',
          idUsers: 3,
          category: 'Laporan Warga',
        ),
      );

      expect(created.idPickup, isNotNull);
      expect(created.idUsers, 3);
      expect(SupabaseService.instance.pickupVersion.value, greaterThan(beforeVersion));

      final userList = await SupabaseService.instance.getPickupRequestsByUserId(3);
      expect(userList.any((r) => r.idPickup == created.idPickup), isTrue);

      await SupabaseService.instance.updatePickupStatus(created.idPickup!, 'completed');
      final updatedList = await SupabaseService.instance.getPickupRequestsByUserId(3);
      expect(
        updatedList.firstWhere((r) => r.idPickup == created.idPickup).statusLabel,
        'Selesai',
      );
    });

    test('createSchedule and recordWasteReport mark schedule as Selesai and notify listeners', () async {
      final sBefore = SupabaseService.instance.scheduleVersion.value;
      final wBefore = SupabaseService.instance.wasteLogVersion.value;

      final schedule = await SupabaseService.instance.createSchedule(
        ScheduleModel(
          time: '08:00',
          area: 'Blok D',
          type: 'Jenis: Organik',
          status: 'Baru',
          date: '2026-11-28',
          day: 'Sabtu',
          officer: 'tania',
          idUsers: 2,
        ),
      );

      expect(schedule.idSchedule, isNotNull);
      expect(SupabaseService.instance.scheduleVersion.value, greaterThan(sBefore));

      await SupabaseService.instance.recordWasteReport(
        area: schedule.area,
        organikKg: 12.5,
        nonOrganikKg: 4.0,
        idSchedule: schedule.idSchedule,
        officerName: 'tania',
      );

      expect(SupabaseService.instance.wasteLogVersion.value, greaterThan(wBefore));

      final allSchedules = await SupabaseService.instance.getAllSchedules();
      final completed = allSchedules.where(
        (s) =>
            s.idSchedule == schedule.idSchedule &&
            ScheduleModel.isCompletedStatus(s.status),
      );
      expect(completed.length, 1);
    });
  });
}
