import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:resik/backend/backend.dart';
import 'package:resik/ui/admin/admin_petugas_screen.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    // Reset currentUser to null
    SupabaseService.instance.setCurrentUser(null);
  });

  group('Pengujian Wajib Sistem Aktif/Nonaktif Akun Petugas & Warga', () {
    test('Skenario 1: Admin menonaktifkan akun Warga -> Login ditolak', () async {
      final service = SupabaseService.instance;
      const emailWarga = 'warga.budi@resik.id';
      const userIdWarga = 101;

      // Setup user warga
      final warga = UserModel(
        idUsers: userIdWarga,
        nameUsers: 'Budi Warga',
        email: emailWarga,
        role: 'warga',
        password: 'password123',
        isActive: true,
      );
      service.setCurrentUser(warga);

      // Admin menonaktifkan akun Warga
      await service.toggleUserActiveStatus(userIdWarga, false, email: emailWarga);

      // Pastikan status tersimpan sebagai nonaktif
      final isActive = await service.isUserActive(userIdWarga, email: emailWarga);
      expect(isActive, false);

      // Pastikan Warga tidak bisa login
      await expectLater(
        () => service.login(email: emailWarga, password: 'password123', role: 'warga'),
        throwsA(
          predicate(
            (e) => e.toString().contains('dinonaktifkan') || e.toString().contains('Administrator'),
          ),
        ),
      );
    });

    test('Skenario 2: Admin menonaktifkan akun Petugas -> Login ditolak', () async {
      final service = SupabaseService.instance;
      const emailPetugas = 'petugas.anto@resik.id';
      const userIdPetugas = 202;

      // Setup user petugas
      final petugas = UserModel(
        idUsers: userIdPetugas,
        nameUsers: 'Anto Petugas',
        email: emailPetugas,
        role: 'petugas',
        password: 'petugas123',
        isActive: true,
      );
      service.setCurrentUser(petugas);

      // Admin menonaktifkan akun Petugas
      await service.toggleUserActiveStatus(userIdPetugas, false, email: emailPetugas);

      // Pastikan status tersimpan sebagai nonaktif
      final isActive = await service.isUserActive(userIdPetugas, email: emailPetugas);
      expect(isActive, false);

      // Pastikan Petugas tidak bisa login
      await expectLater(
        () => service.login(email: emailPetugas, password: 'petugas123', role: 'petugas'),
        throwsA(
          predicate(
            (e) => e.toString().contains('dinonaktifkan') || e.toString().contains('Administrator'),
          ),
        ),
      );
    });

    test('Skenario 3: Nonaktifkan akun saat sedang login -> Akses langsung diputus (logout)', () async {
      final service = SupabaseService.instance;
      const emailUser = 'aktif.user@resik.id';
      const userId = 303;

      final activeUser = UserModel(
        idUsers: userId,
        nameUsers: 'User Aktif',
        email: emailUser,
        role: 'warga',
        password: 'pass',
        isActive: true,
      );
      service.setCurrentUser(activeUser);

      expect(service.currentUser, isNotNull);
      expect(service.currentUser?.idUsers, userId);

      // Admin menonaktifkan user yang sedang aktif
      await service.toggleUserActiveStatus(userId, false, email: emailUser);

      // Sesi pengguna harus langsung diputus (currentUser menjadi null)
      expect(service.currentUser, isNull);

      // SharedPreferences sesi juga harus dibersihkan
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('saved_user_session'), false);
    });

    test('Skenario 4: Buka kembali aplikasi dengan akun nonaktif -> Akses tetap ditolak (restoreSession null)', () async {
      final service = SupabaseService.instance;
      const emailUser = 'blocked.user@resik.id';
      const userId = 404;

      // Simpan status nonaktif untuk user
      await service.toggleUserActiveStatus(userId, false, email: emailUser);

      // Coba pulihkan sesi
      final restored = await service.restoreSession();
      expect(restored, isNull);
      expect(service.currentUser, isNull);
    });

    test('Skenario 5: Admin mengaktifkan kembali akun -> Pengguna bisa login kembali normal', () async {
      final service = SupabaseService.instance;
      const emailWarga = 'kembali.aktif@resik.id';
      const userIdWarga = 505;

      // Daftarkan akun awal
      final user = UserModel(
        idUsers: userIdWarga,
        nameUsers: 'Kembali Aktif',
        email: emailWarga,
        role: 'warga',
        password: 'password123',
        isActive: true,
      );
      service.setCurrentUser(user);

      // Status diubah menjadi nonaktif
      await service.toggleUserActiveStatus(userIdWarga, false, email: emailWarga);
      expect(await service.isUserActive(userIdWarga, email: emailWarga), false);

      // Admin mengaktifkan kembali akun
      await service.toggleUserActiveStatus(userIdWarga, true, email: emailWarga);
      expect(await service.isUserActive(userIdWarga, email: emailWarga), true);

      // User login kembali
      final loggedIn = await service.login(
        email: emailWarga,
        password: 'password123',
        role: 'warga',
      );

      expect(loggedIn, isNotNull);
      expect(loggedIn?.email, emailWarga);
      expect(loggedIn?.isActive, true);
    });

    test('Skenario 6: Data lama (laporan, pembayaran, profil) tetap utuh setelah akun diaktifkan kembali', () async {
      final service = SupabaseService.instance;
      const emailWarga = 'riwayat.data@resik.id';
      const userIdWarga = 606;

      // Warga membuat laporan sebelum dinonaktifkan
      final user = UserModel(
        idUsers: userIdWarga,
        nameUsers: 'Warga Data',
        email: emailWarga,
        role: 'warga',
        isActive: true,
      );
      service.setCurrentUser(user);

      final req = await service.createPickupRequest(
        PickupReqModel(
          idUsers: userIdWarga,
          description: 'Blok C No. 5 - Sampah Daun',
        ),
      );
      expect(req.idPickup, isNotNull);

      // Admin menonaktifkan akun
      await service.toggleUserActiveStatus(userIdWarga, false, email: emailWarga);

      // Admin mengaktifkan kembali akun
      await service.toggleUserActiveStatus(userIdWarga, true, email: emailWarga);

      // Pastikan laporan sebelumnya masih ada dan dapat diakses
      final reports = await service.getPickupRequestsByUserId(userIdWarga);
      expect(reports.any((r) => r.idPickup == req.idPickup), true);
    });

    test('Skenario 7: Pembatasan operasi database untuk akun nonaktif (Zero-Trust Guard)', () async {
      final service = SupabaseService.instance;
      const userId = 707;
      const email = 'zero.trust@resik.id';

      // Setup nonaktif
      await service.toggleUserActiveStatus(userId, false, email: email);

      final inactiveUser = UserModel(
        idUsers: userId,
        nameUsers: 'Inactive Warga',
        email: email,
        role: 'warga',
        isActive: false,
      );
      // Simulasikan jika bypass currentUser lokal
      service.setCurrentUser(inactiveUser);

      // Panggilan createPickupRequest harus ditolak dan sesi diputus
      await expectLater(
        () => service.createPickupRequest(
          PickupReqModel(
            idUsers: userId,
            description: 'Laporan Ilegal Saat Nonaktif',
          ),
        ),
        throwsA(
          predicate(
            (e) => e.toString().contains('Akses ditolak') || e.toString().contains('dinonaktifkan'),
          ),
        ),
      );

      // Sesi harus otomatis diputus
      expect(service.currentUser, isNull);
    });

    testWidgets('Tampilan AdminPetugasScreen: Menampilkan status Aktif/Nonaktif dan toggle dengan SnackBar', (tester) async {
      // Setup mock data
      final service = SupabaseService.instance;
      await service.toggleUserActiveStatus(101, true, email: 'petugas1@resik.id');
      await service.toggleUserActiveStatus(102, false, email: 'warga1@resik.id');

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: SupabaseService.navigatorKey,
          home: const AdminPetugasScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Pastikan halaman memuat header Data User
      expect(find.text('Data User'), findsOneWidget);

      // Temukan badge status Aktif di halaman
      expect(find.text('Aktif'), findsWidgets);
    });
  });
}
