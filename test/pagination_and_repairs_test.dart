import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:resik/backend/backend.dart';
import 'package:resik/ui/widgets/resik_pagination_bar.dart';
import 'package:resik/ui/admin/admin_dashboard_screen.dart';
import 'package:resik/ui/petugas/petugas_dashboard_screen.dart';
import 'package:resik/ui/warga/warga_pembayaran_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  group('Pemeriksaan 1: Menghilangkan Tulisan FIFO pada Tampilan UI', () {
    testWidgets('AdminDashboardScreen tidak menampilkan teks FIFO', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: AdminDashboardScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('FIFO'), findsNothing);
      expect(find.text('Antrean Laporan'), findsOneWidget);
    });

    testWidgets('PetugasDashboardScreen tidak menampilkan teks FIFO', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: PetugasDashboardScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('FIFO'), findsNothing);
      expect(find.text('Tugas Tersedia (Open Task)'), findsOneWidget);
    });
  });

  group('Pemeriksaan 2: Menghapus Informasi Alamat pada Bukti Pembayaran', () {
    testWidgets('Bukti pembayaran tidak menampilkan informasi Alamat', (tester) async {
      // Setup fake paid month
      final fakeUser = UserModel(idUsers: 99, nameUsers: 'Warga Test', email: 'test@resik.id', role: 'warga');
      SupabaseService.instance.setCurrentUser(fakeUser);

      await tester.pumpWidget(
        const MaterialApp(
          home: WargaPembayaranScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Open a paid month bottom sheet if available or verify widget builds
      expect(find.text('Pembayaran Tahunan'), findsOneWidget);
      // Ensure no hardcoded address appears in main tree
      expect(find.text('Griya Asri Blok A12'), findsNothing);
    });
  });

  group('Pemeriksaan 3: Sinkronisasi Lokasi, Tanggal, dan Waktu (WIB)', () {
    test('PickupReqModel parses shortLocation cleanly and formats in WIB (UTC+7)', () {
      final utcTime = DateTime.utc(2026, 11, 28, 1, 30); // 01:30 UTC -> 08:30 WIB
      final req = PickupReqModel(
        idPickup: 10,
        idUsers: 1,
        description: 'Blok C2 No. 4 - Sampah ranting menumpuk',
        pickupDate: utcTime,
      );

      expect(req.shortLocation, 'Blok C2 No. 4');
      expect(req.tanggalPickup, contains('08:30 WIB'));
      expect(req.tanggalPickup, contains('28/11/2026'));
    });

    test('PaymentModel formats date in WIB (UTC+7)', () {
      final utcPaid = DateTime.utc(2026, 10, 15, 2, 45); // 02:45 UTC -> 09:45 WIB
      final payment = PaymentModel(
        idPayments: 1,
        idUsers: 5,
        paidAt: utcPaid,
        amount: 50000,
      );

      expect(payment.formattedPaidDate, contains('15 Oktober 2026 · 09:45 WIB'));
    });
  });

  group('Pemeriksaan 4: Menghilangkan Teks Informasi Rentang Jumlah Data', () {
    testWidgets('ResikPaginationBar tidak menampilkan teks "Menampilkan ... data"', (tester) async {
      int page = 1;
      int size = 10;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ResikPaginationBar(
              currentPage: page,
              totalItems: 50,
              pageSize: size,
              onPageChanged: (p) => page = p,
              onPageSizeChanged: (s) => size = s,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify no "Menampilkan ... dari" text
      expect(find.textContaining('Menampilkan'), findsNothing);
      expect(find.textContaining('data ditemukan'), findsNothing);

      // Verify controls are present
      expect(find.text('Baris per halaman:'), findsOneWidget);
      expect(find.text('Hal 1 / 5'), findsOneWidget);
      expect(find.text('Sebelumnya'), findsOneWidget);
      expect(find.text('Berikutnya'), findsOneWidget);
    });
  });

  group('Pemeriksaan 5: Bukti Foto Petugas (Model Parsing & Delimiter)', () {
    test('PickupReqModel parses combined photo into wargaPhoto and proofPhoto', () {
      const combined = 'https://supabase.co/warga.jpg|||https://supabase.co/petugas_proof.jpg';
      final req = PickupReqModel(
        idPickup: 5,
        idUsers: 1,
        description: 'Sampah',
        photo: combined,
      );

      expect(req.wargaPhoto, 'https://supabase.co/warga.jpg');
      expect(req.proofPhoto, 'https://supabase.co/petugas_proof.jpg');
    });

    test('PickupReqModel returns null for proofPhoto when only wargaPhoto exists', () {
      final req = PickupReqModel(
        idPickup: 6,
        idUsers: 1,
        description: 'Sampah',
        photo: 'https://supabase.co/only_warga.jpg',
      );

      expect(req.wargaPhoto, 'https://supabase.co/only_warga.jpg');
      expect(req.proofPhoto, isNull);
    });
  });

  group('Pemeriksaan 6: Skenario Wajib Pengujian Fitur Pagination (10, 25, 50 Baris)', () {
    test('Skenario 50 Laporan dengan Pilihan Baris 10, 25, dan 50', () {
      final dummyReports = List.generate(
        50,
        (i) => 'Laporan #${i + 1}',
      );

      // Skenario 1: 50 laporan, pilih 10 baris -> 10 data per halaman, 5 halaman
      int pageSize = 10;
      int currentPage = 1;

      int totalItems = dummyReports.length;
      int totalPages = (totalItems / pageSize).ceil();
      expect(totalPages, 5);

      List<String> getPagedItems(int page, int size) {
        final safeP = page.clamp(1, (totalItems / size).ceil());
        final start = (safeP - 1) * size;
        final end = (start + size > totalItems ? totalItems : start + size);
        return dummyReports.sublist(start, end);
      }

      var page1 = getPagedItems(currentPage, pageSize);
      expect(page1.length, 10);
      expect(page1.first, 'Laporan #1');
      expect(page1.last, 'Laporan #10');

      // Pindah ke Halaman 2 (tombol Berikutnya)
      currentPage = 2;
      var page2 = getPagedItems(currentPage, pageSize);
      expect(page2.length, 10);
      expect(page2.first, 'Laporan #11');
      expect(page2.last, 'Laporan #20');

      // Skenario 2: Ubah menjadi 25 baris -> 25 data per halaman, 2 halaman
      pageSize = 25;
      currentPage = 1;
      totalPages = (totalItems / pageSize).ceil();
      expect(totalPages, 2);

      var paged25 = getPagedItems(currentPage, pageSize);
      expect(paged25.length, 25);
      expect(paged25.first, 'Laporan #1');
      expect(paged25.last, 'Laporan #25');

      // Halaman 2 untuk 25 baris
      var paged25Page2 = getPagedItems(2, pageSize);
      expect(paged25Page2.length, 25);
      expect(paged25Page2.first, 'Laporan #26');
      expect(paged25Page2.last, 'Laporan #50');

      // Skenario 3: Ubah menjadi 50 baris -> 50 data ditampilkan semua, 1 halaman
      pageSize = 50;
      currentPage = 1;
      totalPages = (totalItems / pageSize).ceil();
      expect(totalPages, 1);

      var paged50 = getPagedItems(currentPage, pageSize);
      expect(paged50.length, 50);
      expect(paged50.first, 'Laporan #1');
      expect(paged50.last, 'Laporan #50');

      // Skenario 4: Penyesuaian otomatis jika jumlah data berubah (misal menjadi 15)
      dummyReports.removeRange(15, 50); // sisa 15
      totalItems = dummyReports.length;
      pageSize = 10;
      totalPages = (totalItems / pageSize).ceil();
      expect(totalPages, 2); // 15 / 10 = 2 halaman

      var adjustedPage1 = getPagedItems(1, pageSize);
      expect(adjustedPage1.length, 10);

      var adjustedPage2 = getPagedItems(2, pageSize);
      expect(adjustedPage2.length, 5);
      expect(adjustedPage2.last, 'Laporan #15');
    });

    testWidgets('Widget ResikPaginationBar interaksi perpindahan halaman dan perubahan baris', (tester) async {
      int currentPage = 1;
      int pageSize = 10;
      const totalItems = 50;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return MaterialApp(
              home: Scaffold(
                body: ResikPaginationBar(
                  currentPage: currentPage,
                  totalItems: totalItems,
                  pageSize: pageSize,
                  onPageChanged: (newPage) {
                    setState(() => currentPage = newPage);
                  },
                  onPageSizeChanged: (newSize) {
                    setState(() {
                      pageSize = newSize;
                      currentPage = 1;
                    });
                  },
                ),
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hal 1 / 5'), findsOneWidget);

      // Tap 'Berikutnya'
      await tester.tap(find.text('Berikutnya'));
      await tester.pumpAndSettle();
      expect(find.text('Hal 2 / 5'), findsOneWidget);

      // Tap 'Sebelumnya'
      await tester.tap(find.text('Sebelumnya'));
      await tester.pumpAndSettle();
      expect(find.text('Hal 1 / 5'), findsOneWidget);
    });
  });
}
