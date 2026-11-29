import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:resik/backend/backend.dart';
import 'package:resik/ui/warga/warga_pembayaran_screen.dart';
import 'package:resik/ui/admin/admin_payment_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  group('Tarif Iuran Synchronization Tests', () {
    test('getIuranTarif returns default 50000 when not set', () async {
      final service = SupabaseService.instance;
      final tarif = await service.getIuranTarif();
      expect(tarif, 50000);
    });

    test('setIuranTarif persists new amount and notifies paymentVersion', () async {
      final service = SupabaseService.instance;
      int notifiedCount = 0;
      void listener() => notifiedCount++;

      service.paymentVersion.addListener(listener);

      await service.setIuranTarif(85000);
      final updated = await service.getIuranTarif();

      expect(updated, 85000);
      expect(notifiedCount, greaterThan(0));

      service.paymentVersion.removeListener(listener);
    });
  });

  group('Admin Annual Income Calculation Tests', () {
    test('Calculates annual income summing all payments from Jan to Dec for selected year', () {
      final payments = [
        PaymentModel(
          idPayments: 1,
          idUsers: 5,
          month: 'Januari',
          year: 2026,
          amount: 50000,
          paidAt: DateTime(2026, 1, 10),
        ),
        PaymentModel(
          idPayments: 2,
          idUsers: 6,
          month: 'Februari',
          year: 2026,
          amount: 60000,
          paidAt: DateTime(2026, 2, 14),
        ),
        PaymentModel(
          idPayments: 3,
          idUsers: 7,
          month: 'Desember',
          year: 2026,
          amount: 75000,
          paidAt: DateTime(2026, 12, 5),
        ),
        // Payment from 2025 (should not be included in 2026 annual total)
        PaymentModel(
          idPayments: 4,
          idUsers: 5,
          month: 'November',
          year: 2025,
          amount: 50000,
          paidAt: DateTime(2025, 11, 20),
        ),
      ];

      const selectedYearInt = 2026;
      final yearPayments = payments.where((p) {
        final pYear = p.year ?? p.paidAt?.year;
        return pYear == selectedYearInt;
      }).toList();

      int annualIncome = 0;
      for (final p in yearPayments) {
        annualIncome += (p.amount ?? 50000);
      }

      // 50000 + 60000 + 75000 = 185000
      expect(yearPayments.length, 3);
      expect(annualIncome, 185000);

      // Monthly filter for Februari 2026
      final febPayments = payments.where((p) {
        return (p.month ?? '').trim().toLowerCase() == 'februari' &&
            (p.year ?? p.paidAt?.year) == selectedYearInt;
      }).toList();

      int febIncome = 0;
      for (final p in febPayments) {
        febIncome += (p.amount ?? 50000);
      }
      expect(febPayments.length, 1);
      expect(febIncome, 60000);
    });
  });

  group('Widget UI Integration Tests', () {
    testWidgets('WargaPembayaranScreen displays dynamic tarif from getIuranTarif', (tester) async {
      await SupabaseService.instance.setIuranTarif(65000);

      await tester.pumpWidget(
        const MaterialApp(
          home: WargaPembayaranScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Should display Rp65.000 instead of hardcoded Rp50.000
      expect(find.text('Rp65.000'), findsWidgets);
      expect(find.textContaining('Rp65.000 / bulan'), findsOneWidget);
    });

    testWidgets('AdminPaymentScreen displays Pemasukan Bulanan and Total Pemasukan Tahunan', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: AdminPaymentScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Pemasukan Bulanan'), findsOneWidget);
      expect(find.text('Total Pemasukan Tahunan'), findsOneWidget);
      expect(find.textContaining('Ubah Tarif'), findsOneWidget);
    });
  });
}
