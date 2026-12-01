import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:resik/backend/backend.dart';
import 'package:resik/ui/admin/admin_dashboard_screen.dart';
import 'package:resik/ui/admin/admin_payment_screen.dart';
import 'package:resik/ui/warga/warga_register_screen.dart';
import 'package:resik/ui/widgets/resik_policy_dialog.dart';
import 'package:resik/ui/widgets/resik_detail_laporan_screen.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SupabaseService.instance.setCurrentUser(null);
  });

  group('Fitur 1: Rekap Warga yang Belum Membayar', () {
    test('getUnpaidResidentsRecap mengembalikan data lengkap nama, perumahan, periode, tagihan, dan status', () async {
      final service = SupabaseService.instance;
      const testMonth = 'Oktober';
      const testYear = 2026;

      await service.setIuranTarif(75000);

      final recap = await service.getUnpaidResidentsRecap(
        month: testMonth,
        year: testYear,
      );

      // Pastikan format struktur item rekap lengkap
      for (final item in recap) {
        expect(item.containsKey('name'), true);
        expect(item.containsKey('housing'), true);
        expect(item.containsKey('period'), true);
        expect(item['period'], '$testMonth $testYear');
        expect(item.containsKey('amount'), true);
        expect(item.containsKey('status'), true);
        expect(['Lunas', 'Belum Lunas'].contains(item['status']), true);
      }
    });

    testWidgets('AdminPaymentScreen menampilkan filter Belum Lunas, perumahan, dan periode', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: AdminPaymentScreen(initialFilter: 'Belum Lunas'),
        ),
      );
      await tester.pumpAndSettle();

      // Chip filter Belum Lunas dan Lunas harus tampil
      expect(find.textContaining('Belum Lunas'), findsWidgets);
      expect(find.textContaining('Lunas'), findsWidgets);
      expect(find.textContaining('Total Tunggakan'), findsOneWidget);
    });
  });

  group('Fitur 2: Policy / Peraturan Saat Pendaftaran Warga', () {
    testWidgets('ResikPolicyDialog menampilkan isi peraturan dan mengunci tombol sampai checkbox disetujui', (tester) async {
      bool? dialogResult;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  dialogResult = await ResikPolicyDialog.show(context);
                },
                child: const Text('Buka Policy'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka Policy'));
      await tester.pumpAndSettle();

      // Pastikan seluruh poin peraturan tampil
      expect(find.text('Peraturan & Kebijakan'), findsOneWidget);
      expect(find.text('1. Pengelolaan & Pemilahan Sampah'), findsOneWidget);
      expect(find.text('2. Kewajiban Iuran Kebersihan'), findsOneWidget);
      expect(find.text('3. Ketentuan Pelaporan Sampah'), findsOneWidget);
      expect(find.text('4. Aturan Layanan & Ketertiban'), findsOneWidget);

      // Tombol Setujui & Lanjutkan awalnya tidak aktif (disabled) sebelum checkbox dicentang
      final btnFinder = find.widgetWithText(ElevatedButton, 'Setujui & Lanjutkan');
      expect(tester.widget<ElevatedButton>(btnFinder).onPressed, isNull);

      // Centang checkbox persetujuan
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();

      // Tombol Setujui & Lanjutkan sekarang aktif
      expect(tester.widget<ElevatedButton>(btnFinder).onPressed, isNotNull);

      // Klik tombol Setujui & Lanjutkan
      await tester.tap(btnFinder);
      await tester.pumpAndSettle();

      expect(dialogResult, true);
    });

    testWidgets('WargaRegisterScreen memunculkan pop-up Policy jika mendaftar sebelum mencentang persetujuan', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: WargaRegisterScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Pastikan checkbox policy tersedia di form
      expect(find.byType(Checkbox), findsOneWidget);

      // Isi form pendaftaran valid
      final textFields = find.byType(TextFormField);
      await tester.enterText(textFields.at(0), 'Warga Baru');
      await tester.enterText(textFields.at(1), 'wargabaru@resik.id');
      await tester.enterText(textFields.at(2), '081234567890');
      await tester.enterText(textFields.at(3), 'password123');
      await tester.enterText(textFields.at(4), 'password123');

      // Tekan Daftar tanpa mencentang checkbox terlebih dahulu
      final submitBtn = find.widgetWithText(ElevatedButton, 'Daftar Sebagai Warga');
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      // Modal Policy harus otomatis muncul!
      expect(find.text('Peraturan & Kebijakan'), findsOneWidget);
    });
  });

  group('Fitur 3: Counter & Link pada Card Payment di Dashboard Admin', () {
    testWidgets('AdminDashboardScreen menampilkan Card Monitoring Iuran dan menavigasi ke tab Payment dengan filter Belum Lunas', (tester) async {
      SharedPreferences.setMockInitialValues({
        'has_registered_housing': true,
        'saved_housing_name': 'Griya Asri',
        'saved_housing_code': '123456',
      });
      int? navigatedTab;
      String? navigatedFilter;

      final service = SupabaseService.instance;
      service.setCurrentUser(
        UserModel(
          idUsers: 1,
          nameUsers: 'Admin RESIK',
          email: 'admin@resik.id',
          role: 'admin',
          idHouse: 1,
          housing: HousingModel(
            idHouse: 1,
            nameHouse: 'Griya Asri',
            address: 'Jl. Mawar',
            houseCode: 123456,
            houseNum: 50,
            block: 'A',
          ),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AdminDashboardScreen(
            onNavigateTab: (idx, {String? filter}) {
              navigatedTab = idx;
              navigatedFilter = filter;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Card Monitoring Iuran harus muncul di dashboard
      expect(find.textContaining('Monitoring Iuran'), findsOneWidget);

      // Klik Card Monitoring Iuran
      final cardFinder = find.textContaining('Monitoring Iuran');
      await tester.ensureVisible(cardFinder);
      await tester.tap(cardFinder);
      await tester.pumpAndSettle();

      // Harus mengarahkan ke tab 6 (AdminPaymentScreen) dengan filter Belum Lunas
      expect(navigatedTab, 6);
      expect(navigatedFilter, 'Belum Lunas');
    });
  });

  group('Fitur 4: Validasi Foto Wajib untuk Petugas Sampah (Frontend & Backend)', () {
    test('Backend menolak updatePickupStatus completed oleh Petugas jika proofPhoto kosong', () async {
      final service = SupabaseService.instance;
      service.setCurrentUser(
        UserModel(
          idUsers: 55,
          nameUsers: 'Petugas Budi',
          email: 'petugas.budi@resik.id',
          role: 'petugas',
        ),
      );

      final created = await service.createPickupRequest(
        PickupReqModel(
          idUsers: 10,
          description: 'Sampah Blok D',
          status: 'in_progress',
          idPetugas: 55,
        ),
      );

      // Tanpa proofPhoto -> Wajib ditolak!
      await expectLater(
        () => service.updatePickupStatus(
          created.idPickup!,
          'completed',
          idPetugas: 55,
        ),
        throwsA(
          predicate((e) => e.toString().contains('Validasi Gagal') && e.toString().contains('foto')),
        ),
      );

      // Dengan proofPhoto -> Berhasil!
      await service.updatePickupStatus(
        created.idPickup!,
        'completed',
        idPetugas: 55,
        proofPhoto: 'https://supabase.co/storage/proof_123.jpg',
      );
    });

    test('Backend menolak updateScheduleStatus Selesai oleh Petugas jika proofPhoto kosong', () async {
      final service = SupabaseService.instance;
      service.setCurrentUser(
        UserModel(
          idUsers: 55,
          nameUsers: 'Petugas Budi',
          email: 'petugas.budi@resik.id',
          role: 'petugas',
        ),
      );

      // Tanpa proofPhoto -> Wajib ditolak!
      await expectLater(
        () => service.updateScheduleStatus(10, 'Selesai'),
        throwsA(
          predicate((e) => e.toString().contains('Validasi Gagal') && e.toString().contains('foto')),
        ),
      );

      // recordWasteReport tanpa proofPhoto -> Wajib ditolak!
      await expectLater(
        () => service.recordWasteReport(
          area: 'Blok A',
          organikKg: 10,
          nonOrganikKg: 5,
          idSchedule: 10,
        ),
        throwsA(
          predicate((e) => e.toString().contains('Validasi Gagal') && e.toString().contains('foto')),
        ),
      );
    });

    testWidgets('Frontend ResikDetailLaporanScreen menonaktifkan tombol Selesai dan menampilkan peringatan jika foto belum diunggah', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ResikDetailLaporanScreen(
            role: 'petugas',
            reportData: {
              'id': 1,
              'title': 'Sampah Rumah Tangga',
              'location': 'Blok A2',
              'reporter': 'Warga A',
              'time': '01/12/2026 · 08:00 WIB',
              'desc': 'Tumpukan sampah organik',
              'status': 'in_progress',
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Peringatan wajib unggah foto harus tampil
      expect(
        find.text('Wajib mengunggah foto bukti pengangkutan sampah sebelum tombol Selesai dapat digunakan.'),
        findsOneWidget,
      );

      // Tombol Selesaikan Pengambilan harus nonaktif (onPressed == null)
      final completeBtn = find.widgetWithText(ElevatedButton, 'Selesaikan Pengambilan');
      expect(completeBtn, findsOneWidget);
      expect(tester.widget<ElevatedButton>(completeBtn).onPressed, isNull);
    });
  });
}
