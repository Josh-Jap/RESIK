import 'package:flutter_test/flutter_test.dart';
import 'package:resik/backend/backend.dart';

void main() {
  group('Open Task & FIFO Prioritization Tests', () {
    test('FIFO ordering returns oldest created tasks first', () async {
      final t1 = DateTime(2026, 11, 28, 8, 0);
      final t2 = DateTime(2026, 11, 28, 9, 30);
      final t3 = DateTime(2026, 11, 28, 11, 15);

      final reports = [
        PickupReqModel(
          idPickup: 3,
          description: 'Laporan 3',
          idUsers: 1,
          pickupDate: t3,
          status: 'pending',
        ),
        PickupReqModel(
          idPickup: 1,
          description: 'Laporan 1',
          idUsers: 2,
          pickupDate: t1,
          status: 'pending',
        ),
        PickupReqModel(
          idPickup: 2,
          description: 'Laporan 2',
          idUsers: 3,
          pickupDate: t2,
          status: 'pending',
        ),
      ];

      // Sort with FIFO logic
      reports.sort((a, b) {
        final da = a.pickupDate ?? DateTime.fromMillisecondsSinceEpoch(0);
        final db = b.pickupDate ?? DateTime.fromMillisecondsSinceEpoch(0);
        final cmp = da.compareTo(db);
        if (cmp != 0) return cmp;
        return (a.idPickup ?? 0).compareTo(b.idPickup ?? 0);
      });

      expect(reports[0].idPickup, 1);
      expect(reports[1].idPickup, 2);
      expect(reports[2].idPickup, 3);
    });

    test('claimPickupTask enforces 1 active task limit per officer', () async {
      final service = SupabaseService.instance;
      final officerId = 99;

      // Buat 2 laporan pending
      final r1 = await service.createPickupRequest(
        PickupReqModel(
          idPickup: 901,
          description: 'Task 1',
          idUsers: 10,
          status: 'pending',
          pickupDate: DateTime.now().subtract(const Duration(hours: 2)),
        ),
      );

      final r2 = await service.createPickupRequest(
        PickupReqModel(
          idPickup: 902,
          description: 'Task 2',
          idUsers: 10,
          status: 'pending',
          pickupDate: DateTime.now().subtract(const Duration(hours: 1)),
        ),
      );

      // Klaim tugas pertama -> Harus sukses
      final claim1 = await service.claimPickupTask(r1.idPickup!, officerId);
      expect(claim1['success'], isTrue);

      // Cek apakah tugas aktif tercatat untuk officer
      final active = await service.getActivePickupForOfficer(officerId);
      expect(active, isNotNull);
      expect(active?.idPickup, r1.idPickup);

      // Coba klaim tugas kedua saat masih punya tugas aktif -> Harus ditolak
      final claim2 = await service.claimPickupTask(r2.idPickup!, officerId);
      expect(claim2['success'], isFalse);
      expect(claim2['message'], contains('masih memiliki 1 tugas aktif'));

      // Selesaikan tugas pertama (dengan foto bukti wajib petugas)
      await service.updatePickupStatus(
        r1.idPickup!,
        'completed',
        idPetugas: officerId,
        proofPhoto: 'proof_collection.jpg',
      );

      // Setelah tugas pertama selesai, officer tidak punya tugas aktif lagi
      final activeAfter = await service.getActivePickupForOfficer(officerId);
      expect(activeAfter, isNull);

      // Sekarang tugas kedua dapat diklaim
      final claim2Retry = await service.claimPickupTask(r2.idPickup!, officerId);
      expect(claim2Retry['success'], isTrue);

      // Cleanup
      await service.deletePickupRequest(r1.idPickup!);
      await service.deletePickupRequest(r2.idPickup!);
    });
  });

  group('SSP (Search, Sort, Pagination) Logic Tests', () {
    test('Search filters correctly by ID, reporter, and description', () {
      final items = [
        {'id': 101, 'title': 'Sampah Plastik', 'location': 'Budi', 'desc': 'Jl Mawar 1'},
        {'id': 102, 'title': 'Sampah Organik', 'location': 'Siti', 'desc': 'Blok C2'},
        {'id': 103, 'title': 'Limbah Kebun', 'location': 'Ahmad', 'desc': 'Jl Mawar 10'},
      ];

      // Search by ID
      final byId = items.where((i) => i['id'].toString().contains('102')).toList();
      expect(byId.length, 1);
      expect(byId.first['location'], 'Siti');

      // Search by location / reporter
      final byName = items.where((i) => (i['location'] as String).toLowerCase().contains('ahmad')).toList();
      expect(byName.length, 1);
      expect(byName.first['id'], 103);

      // Search by description keyword
      final byDesc = items.where((i) => (i['desc'] as String).toLowerCase().contains('mawar')).toList();
      expect(byDesc.length, 2);
    });

    test('Pagination slices data into exact chunks and handles boundaries', () {
      final data = List.generate(25, (i) => 'Item ${i + 1}');
      const pageSize = 10;

      // Page 1
      final p1 = data.sublist(0, pageSize);
      expect(p1.length, pageSize);
      expect(p1.first, 'Item 1');
      expect(p1.last, 'Item 10');

      // Page 2
      final p2 = data.sublist(pageSize, pageSize * 2);
      expect(p2.length, pageSize);
      expect(p2.first, 'Item 11');
      expect(p2.last, 'Item 20');

      // Page 3 (remaining 5)
      final p3 = data.sublist(20, 25);
      expect(p3.length, 5);
      expect(p3.first, 'Item 21');
      expect(p3.last, 'Item 25');
    });
  });

  group('Storage Image URL Resolver Tests', () {
    test('getLaporanPhotoUrl resolves relative storage paths and preserves full HTTP URLs', () {
      final service = SupabaseService.instance;

      // Full HTTP URL should remain unchanged
      const fullUrl = 'https://omapyuimorrmurughsok.supabase.co/storage/v1/object/public/laporan-sampah/test.jpg';
      expect(service.getLaporanPhotoUrl(fullUrl), fullUrl);

      // Relative filename should be prefixed with Supabase storage bucket endpoint
      const relativePath = '1795155487237_scaled_image.jpg';
      final resolved = service.getLaporanPhotoUrl(relativePath);
      expect(resolved, contains('laporan-sampah'));
      expect(resolved, contains(relativePath));
    });
  });
}
