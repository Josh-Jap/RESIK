import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../ui/admin/admin_login_screen.dart';
import '../contracts/i_auth_service.dart';
import '../contracts/i_housing_service.dart';
import '../contracts/i_user_service.dart';
import '../contracts/i_pickup_service.dart';
import '../contracts/i_payment_service.dart';
import '../models/housing_model.dart';
import '../models/user_model.dart';
import '../models/payment_model.dart';
import '../models/pickup_req_model.dart';
import '../models/schedule_model.dart';

/// Concrete Backend Service implementing SOLID Interfaces
class SupabaseService
    implements
        IAuthService,
        IHousingService,
        IUserService,
        IPickupService,
        IPaymentService {
  static final SupabaseService _instance = SupabaseService._internal();
  factory SupabaseService() => _instance;
  static SupabaseService get instance => _instance;

  SupabaseService._internal() {
    _initFallbackData();
  }

  SupabaseClient? get _client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  static const String _sessionPrefsKey = 'saved_user_session';

  // Global navigator key untuk menghentikan akses dan redirect saat akun dinonaktifkan
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  Timer? _statusCheckTimer;
  RealtimeChannel? _userStatusChannel;
  bool enableHeartbeatTimer = _detectHeartbeatEnabled();

  static bool _detectHeartbeatEnabled() {
    if (kIsWeb) return true;
    try {
      return !Platform.environment.containsKey('FLUTTER_TEST');
    } catch (_) {
      return true;
    }
  }

  // Reactive version notifiers untuk sinkronisasi otomatis antar tab & role
  final ValueNotifier<int> pickupVersion = ValueNotifier<int>(0);
  final ValueNotifier<int> scheduleVersion = ValueNotifier<int>(0);
  final ValueNotifier<int> wasteLogVersion = ValueNotifier<int>(0);
  final ValueNotifier<int> paymentVersion = ValueNotifier<int>(0);
  final ValueNotifier<int> userVersion = ValueNotifier<int>(0);

  // Active user session
  UserModel? _currentUser;
  @override
  UserModel? get currentUser => _currentUser;

  @override
  void setCurrentUser(UserModel? user) {
    _currentUser = user;
    _saveSessionToPrefs(user);
    if (user != null) {
      _startUserStatusMonitoring(user);
    } else {
      _statusCheckTimer?.cancel();
      _statusCheckTimer = null;
      try {
        _userStatusChannel?.unsubscribe();
      } catch (_) {}
      _userStatusChannel = null;
    }
  }

  /// Memaksa keluar (logout) dan memutus akses aplikasi secara langsung ketika akun dinonaktifkan
  Future<void> forceLogoutAndRedirect([String? message]) async {
    _statusCheckTimer?.cancel();
    _statusCheckTimer = null;
    try {
      await _userStatusChannel?.unsubscribe();
    } catch (_) {}
    _userStatusChannel = null;

    final userToKick = _currentUser;
    _currentUser = null;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_sessionPrefsKey);
    } catch (_) {}

    if (_client != null) {
      try {
        await _client!.auth.signOut();
      } catch (_) {}
    }

    debugPrint('forceLogoutAndRedirect triggered for user: ${userToKick?.email}');

    final nav = navigatorKey.currentState;
    if (nav != null) {
      nav.pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => AdminLoginScreen(
            deactivatedMessage: message ??
                'Akun Anda telah dinonaktifkan oleh Administrator. Akses aplikasi dihentikan.',
          ),
        ),
        (route) => false,
      );
    }
  }

  /// Memulai monitoring status keaktifan user (via Supabase Realtime & Heartbeat Polling)
  void _startUserStatusMonitoring(UserModel user) {
    _statusCheckTimer?.cancel();
    _statusCheckTimer = null;
    try {
      _userStatusChannel?.unsubscribe();
    } catch (_) {}
    _userStatusChannel = null;

    final role = (user.role ?? '').toLowerCase();
    if (role == 'admin') return;

    // 1. Supabase Realtime Channel
    if (_client != null && user.idUsers != null && user.idUsers! > 0) {
      try {
        _userStatusChannel = _client!
            .channel('user-active-monitor-${user.idUsers}')
            .onPostgresChanges(
              event: PostgresChangeEvent.update,
              schema: 'public',
              table: 'User',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'id_users',
                value: user.idUsers!,
              ),
              callback: (payload) {
                final newRecord = payload.newRecord;
                final activeVal = newRecord['is_active'];
                final isActive = activeVal == true ||
                    activeVal.toString() == 'true' ||
                    activeVal == 1;
                if (!isActive) {
                  forceLogoutAndRedirect(
                    'Akun Anda telah dinonaktifkan oleh Administrator. Akses aplikasi dihentikan.',
                  );
                }
              },
            )
            .subscribe();
      } catch (e) {
        debugPrint('Supabase realtime user monitor setup error: $e');
      }
    }

    // 2. Failsafe periodic polling (setiap 3 detik)
    if (!enableHeartbeatTimer) return;
    _statusCheckTimer = Timer.periodic(const Duration(seconds: 3), (timer) async {
      if (_currentUser == null) {
        timer.cancel();
        return;
      }
      final active = await isUserActive(_currentUser!.idUsers, email: _currentUser!.email);
      if (!active) {
        timer.cancel();
        await forceLogoutAndRedirect(
          'Akun Anda telah dinonaktifkan oleh Administrator. Akses aplikasi dihentikan.',
        );
      }
    });
  }

  /// Memverifikasi bahwa user saat ini aktif sebelum mengizinkan operasi database
  Future<void> _assertUserIsActive() async {
    if (_currentUser == null) return;
    final role = (_currentUser!.role ?? '').toLowerCase();
    if (role == 'admin') return;

    if (!_currentUser!.isActive) {
      await forceLogoutAndRedirect(
        'Akun Anda telah dinonaktifkan oleh Administrator. Akses aplikasi dihentikan.',
      );
      throw Exception('Akses ditolak: Akun Anda telah dinonaktifkan oleh Administrator.');
    }

    final active = await isUserActive(_currentUser!.idUsers, email: _currentUser!.email);
    if (!active) {
      _currentUser = _currentUser!.copyWith(isActive: false);
      await forceLogoutAndRedirect(
        'Akun Anda telah dinonaktifkan oleh Administrator. Akses aplikasi dihentikan.',
      );
      throw Exception('Akses ditolak: Akun Anda telah dinonaktifkan oleh Administrator.');
    }
  }

  /// Memastikan sesi pengguna aktif memiliki id_users yang valid dari tabel User Supabase
  Future<UserModel?> ensureCurrentUserSynced() async {
    if (_currentUser == null) {
      await restoreSession();
    }

    if (_currentUser == null && _client?.auth.currentUser?.email != null) {
      final authUser = _client!.auth.currentUser!;
      final email = authUser.email!.trim().toLowerCase();
      final dbUser = await getUserByEmail(email);
      if (dbUser != null) {
        _currentUser = dbUser;
        await _saveSessionToPrefs(_currentUser);
        return _currentUser;
      }
      final metaName =
          (authUser.userMetadata?['name'] as String?)?.trim().isNotEmpty == true
          ? (authUser.userMetadata!['name'] as String).trim()
          : email.split('@').first;
      final metaRole =
          (authUser.userMetadata?['role'] as String?)?.trim().isNotEmpty == true
          ? (authUser.userMetadata!['role'] as String).trim()
          : 'warga';
      _currentUser = UserModel(
        nameUsers: metaName,
        email: email,
        role: metaRole,
      );
    }

    final user = _currentUser;
    if (user == null) return null;

    if (_client != null && (user.idUsers == null || user.idUsers! <= 0)) {
      final cleanEmail = user.email?.trim().toLowerCase();
      if (cleanEmail != null && cleanEmail.isNotEmpty) {
        final existing = await getUserByEmail(cleanEmail);
        if (existing != null &&
            existing.idUsers != null &&
            existing.idUsers! > 0) {
          _currentUser = existing;
          await _saveSessionToPrefs(_currentUser);
          return _currentUser;
        }
        final inserted = await _insertUserToTable(user);
        if (inserted != null &&
            inserted.idUsers != null &&
            inserted.idUsers! > 0) {
          _currentUser = inserted;
          await _saveSessionToPrefs(_currentUser);
          return _currentUser;
        }
      }
    }

    if (_client != null &&
        _currentUser!.housing == null &&
        _currentUser!.idHouse != null) {
      final h = await getHousingById(_currentUser!.idHouse!);
      if (h != null) {
        _currentUser = _currentUser!.copyWith(housing: h);
        await _saveSessionToPrefs(_currentUser);
      }
    }

    return _currentUser;
  }

  bool _isMissingColumnError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('pgrst204') ||
        msg.contains('42703') ||
        msg.contains('could not find the') ||
        (msg.contains('column') && msg.contains('does not exist'));
  }

  Future<void> _saveSessionToPrefs(UserModel? user) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (user == null) {
        await prefs.remove(_sessionPrefsKey);
      } else {
        final map = user.toMap();
        if (user.housing != null) {
          map['Housing'] = user.housing!.toMap();
        }
        await prefs.setString(_sessionPrefsKey, jsonEncode(map));
      }
    } catch (e) {
      debugPrint('Gagal menyimpan sesi ke SharedPreferences: $e');
    }
  }

  /// Memulihkan sesi login terakhir dari SharedPreferences agar user tidak perlu login ulang
  Future<UserModel?> restoreSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_sessionPrefsKey);
      if (raw == null || raw.isEmpty) return null;

      final map = jsonDecode(raw) as Map<String, dynamic>;
      var user = UserModel.fromMap(map);

      // Jika online, coba segarkan data terbaru dari Supabase (misal id_house / Housing)
      if (_client != null && user.email != null) {
        try {
          final res = await _client!
              .from('User')
              .select('*, Housing(*)')
              .ilike('email', user.email!)
              .maybeSingle()
              .timeout(const Duration(seconds: 4));
          if (res != null) {
            user = UserModel.fromMap(res);
            await _saveSessionToPrefs(user);
          }
        } catch (e) {
          debugPrint('Refresh sesi dari Supabase gagal (pakai cache lokal): $e');
        }
      }

      // Verifikasi keaktifan akun sebelum memulihkan sesi
      final isActive = await isUserActive(user.idUsers, email: user.email)
          .timeout(const Duration(seconds: 4), onTimeout: () => true);
      if (!isActive) {
        debugPrint('Sesi akun \${user.email} dinonaktifkan. Menghapus sesi.');
        await logout();
        return null;
      }

      _currentUser = user.copyWith(isActive: true);
      _startUserStatusMonitoring(_currentUser!);
      return _currentUser;
    } catch (e) {
      debugPrint('Gagal memulihkan sesi: $e');
      return null;
    }
  }

  /// Helper untuk hashing password menggunakan SHA-256
  static String hashPassword(String password) {
    final bytes = utf8.encode(password.trim());
    return sha256.convert(bytes).toString();
  }

  // ==========================================
  // IN-MEMORY FALLBACK REPOSITORY (OFFLINE-SAFE)
  // ==========================================
  final List<HousingModel> _fallbackHousing = [];
  final List<UserModel> _fallbackUsers = [];
  final List<PaymentModel> _fallbackPayments = [];
  final List<PickupReqModel> _fallbackPickupRequests = [];
  final List<ScheduleModel> _fallbackSchedules = [];
  final List<Map<String, dynamic>> _fallbackWasteLogs = [];

  void _initFallbackData() {
    // Akun Default Admin - Siap pakai, perumahan belum diisi agar pop-up registrasi perumahan muncul pertama kali
    final adminUser = UserModel(
      idUsers: 1,
      nameUsers: 'Admin RESIK',
      email: 'admin@resik.id',
      phoneNum: 081244556677,
      role: 'admin',
      password: 'admin123',
      idHouse: null,
      housing: null,
    );
    _fallbackUsers.add(adminUser);

    // Jadwal awal kosong - siap diisi oleh Admin secara riil
  }

  // ==========================================
  // AUTHENTICATION & SESSION (IAuthService)
  // ==========================================

  @override
  Future<UserModel?> login({
    required String email,
    required String password,
    String? role,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanPassword = password.trim();

    // Verifikasi status keaktifan akun pengguna di awal login
    final isEmailActive = await isUserActive(null, email: cleanEmail);
    if (!isEmailActive) {
      throw Exception('Akun Anda telah dinonaktifkan oleh Administrator. Silakan hubungi admin komplek.');
    }

    // Cek apakah ada password yang diubah dan disimpan secara lokal di perangkat
    final prefs = await SharedPreferences.getInstance();
    final localSavedPassword = prefs.getString('user_password_$cleanEmail');

    // 1. Cek akun khusus Admin bawaan terlebih dahulu
    // Supaya Admin selalu bisa masuk langsung tanpa hambatan auth/verifikasi email
    if (cleanEmail == 'admin@resik.id') {
      var adminUser = _fallbackUsers.firstWhere(
        (u) => u.email?.toLowerCase() == 'admin@resik.id',
        orElse: () => UserModel(
          idUsers: 1,
          nameUsers: 'Admin RESIK',
          email: 'admin@resik.id',
          role: 'admin',
          password: 'admin123',
        ),
      );

      // Cek apakah di database Supabase Admin sudah punya data profil / perumahan
      if (_client != null) {
        try {
          final res = await _client!
              .from('User')
              .select('*, Housing(*)')
              .ilike('email', 'admin@resik.id')
              .maybeSingle();
          if (res != null) {
            adminUser = UserModel.fromMap(res);
          } else {
            // Jika akun User admin belum ada di DB, buatkan langsung agar id_house tersimpan permanen
            try {
              final insertRes = await _client!
                  .from('User')
                  .insert({
                    'name_users': adminUser.nameUsers,
                    'email': 'admin@resik.id',
                    'role': 'admin',
                    'password': hashPassword('admin123'),
                  })
                  .select('*, Housing(*)')
                  .single();
              adminUser = UserModel.fromMap(insertRes);
            } catch (insErr) {
              debugPrint('Insert default admin to User table: $insErr');
            }
          }
        } catch (dbErr) {
          debugPrint('Supabase fetch admin User: $dbErr');
        }
      }

      // Verifikasi password admin terhadap password terbaru (bisa plain, hash SHA-256, atau lokal)
      final hashedInput = hashPassword(cleanPassword);
      final storedAdminPass = localSavedPassword ?? adminUser.password ?? 'admin123';
      if (storedAdminPass != cleanPassword &&
          storedAdminPass != hashedInput &&
          (localSavedPassword != null || cleanPassword != 'admin123')) {
        throw Exception('Email atau kata sandi salah. Silakan coba lagi.');
      }

      if (adminUser.housing == null && adminUser.idHouse != null) {
        final h = await getHousingById(adminUser.idHouse!);
        if (h != null) adminUser = adminUser.copyWith(housing: h);
      }

      _currentUser = adminUser;
      await _saveSessionToPrefs(adminUser);
      return adminUser;
    }

    // 2. Cek Akun Pengguna (Petugas, Warga, dll) langsung di tabel DB 'User' atau local override
    // Memastikan akun yang login dengan password lokal/DB yang diubah di profile langsung valid!
    if (localSavedPassword != null) {
      final hashedInput = hashPassword(cleanPassword);
      if (localSavedPassword != cleanPassword && localSavedPassword != hashedInput) {
        throw Exception('Email atau kata sandi salah. Silakan coba lagi.');
      }

      UserModel? user;
      if (_client != null) {
        try {
          final res = await _client!
              .from('User')
              .select('*, Housing(*)')
              .ilike('email', cleanEmail)
              .maybeSingle();
          if (res != null) user = UserModel.fromMap(res);
        } catch (_) {}
      }

      user ??= _fallbackUsers.firstWhere(
        (u) => u.email?.toLowerCase() == cleanEmail,
        orElse: () => UserModel(
          email: cleanEmail,
          nameUsers: cleanEmail.split('@').first,
          role: role ?? 'warga',
        ),
      );

      if (user.housing == null && user.idHouse != null) {
        final h = await getHousingById(user.idHouse!);
        if (h != null) user = user.copyWith(housing: h);
      }
      final isActive = await isUserActive(user.idUsers, email: cleanEmail);
      if (!isActive) {
        throw Exception('Akun Anda telah dinonaktifkan oleh Administrator. Silakan hubungi admin komplek.');
      }
      _currentUser = user.copyWith(isActive: true);
      await _saveSessionToPrefs(_currentUser);
      _startUserStatusMonitoring(_currentUser!);
      return _currentUser;
    }

    // 2. Cek Akun Pengguna (Petugas, Warga, dll) langsung di tabel DB 'User'
    // Memastikan akun yang login dengan password lokal/DB yang diubah di profile langsung valid!
    if (_client != null) {
      try {
        final res = await _client!
            .from('User')
            .select('*, Housing(*)')
            .ilike('email', cleanEmail)
            .maybeSingle();

        if (res != null) {
          final userDb = UserModel.fromMap(res);

          // Cek apakah akun dinonaktifkan
          final isActive = await isUserActive(userDb.idUsers, email: cleanEmail);
          if (!isActive) {
            throw Exception('Akun Anda telah dinonaktifkan oleh Administrator. Silakan hubungi admin komplek.');
          }

          final userRole = (userDb.role ?? '').toLowerCase();
          final hashedInput = hashPassword(cleanPassword);
          final storedPass = userDb.password;

          // Jika ada password tersimpan di tabel User, cek kecocokannya
          if (storedPass != null && storedPass.isNotEmpty) {
            final isMatch = storedPass == cleanPassword || storedPass == hashedInput;

            // Untuk Petugas, Admin atau akun internal, verifikasi langsung dari tabel User
            if (userRole == 'petugas' || userRole == 'admin' || cleanEmail.endsWith('@resik.id')) {
              if (!isMatch) {
                throw Exception('Email atau kata sandi salah. Silakan coba lagi.');
              }
              var fullUser = userDb;
              if (fullUser.housing == null && fullUser.idHouse != null) {
                final h = await getHousingById(fullUser.idHouse!);
                if (h != null) fullUser = fullUser.copyWith(housing: h);
              }
              _currentUser = fullUser.copyWith(isActive: true);
              await _saveSessionToPrefs(_currentUser);
              _startUserStatusMonitoring(_currentUser!);
              return _currentUser;
            } else if (isMatch) {
              // Untuk Warga jika password tabel DB cocok langsung, bisa langsung login
              var fullUser = userDb;
              if (fullUser.housing == null && fullUser.idHouse != null) {
                final h = await getHousingById(fullUser.idHouse!);
                if (h != null) fullUser = fullUser.copyWith(housing: h);
              }
              _currentUser = fullUser.copyWith(isActive: true);
              await _saveSessionToPrefs(_currentUser);
              _startUserStatusMonitoring(_currentUser!);
              return _currentUser;
            }
          }
        }
      } catch (e) {
        debugPrint('Direct check for User table login: $e');
        if (e.toString().contains('Email atau kata sandi salah')) {
          rethrow;
        }
      }
    }

    // 2. Coba lewat Supabase Auth (Verifikasi Email Supabase untuk Warga/Petugas) jika online
    if (_client != null) {
      try {
        final authRes = await _client!.auth.signInWithPassword(
          email: cleanEmail,
          password: cleanPassword,
        );

        // Login auth berhasil (email telah diverifikasi)
        UserModel? user;
        try {
          final res = await _client!
              .from('User')
              .select('*, Housing(*)')
              .ilike('email', cleanEmail)
              .maybeSingle();

          if (res != null) {
            user = UserModel.fromMap(res);
          }
        } catch (dbErr) {
          debugPrint('Supabase fetch User table after auth: $dbErr');
        }

        user ??= UserModel(
          nameUsers:
              authRes.user?.userMetadata?['name'] as String? ??
              cleanEmail.split('@').first,
          email: cleanEmail,
          role: authRes.user?.userMetadata?['role'] as String? ?? 'warga',
          password: hashPassword(cleanPassword),
        );

        // Jika akun Auth belum punya baris di tabel User (misal insert sebelumnya gagal),
        // otomatis sinkronkan ke tabel User agar muncul di daftar Admin.
        if (user.idUsers == null) {
          final synced = await _insertUserToTable(user);
          if (synced != null) {
            user = synced;
          }
        }

        final isActive = await isUserActive(user.idUsers, email: cleanEmail);
        if (!isActive) {
          try {
            await _client!.auth.signOut();
          } catch (_) {}
          throw Exception('Akun Anda telah dinonaktifkan oleh Administrator. Silakan hubungi admin komplek.');
        }

        _currentUser = user.copyWith(isActive: true);
        await _saveSessionToPrefs(_currentUser);
        _startUserStatusMonitoring(_currentUser!);
        if (!_fallbackUsers.any((u) => u.email?.toLowerCase() == cleanEmail)) {
          _fallbackUsers.add(_currentUser!);
        }
        return _currentUser;
      } on AuthException catch (e) {
        debugPrint('Supabase AuthException: ${e.message}');
        final msg = e.message.toLowerCase();
        if (msg.contains('email not confirmed') ||
            msg.contains('not confirmed') ||
            msg.contains('unconfirmed')) {
          throw Exception(
            'EMAIL_NOT_CONFIRMED:Email Anda belum diverifikasi. Silakan periksa inbox atau folder spam email Anda dan klik tautan verifikasi Supabase sebelum masuk.',
          );
        } else if (msg.contains('invalid login credentials') ||
            msg.contains('invalid credentials') ||
            msg.contains('invalid email or password')) {
          throw Exception('Email atau kata sandi salah. Silakan coba lagi.');
        } else {
          throw Exception(e.message);
        }
      } catch (e) {
        debugPrint('Supabase login check: $e');
        if (e.toString().contains('EMAIL_NOT_CONFIRMED') ||
            e.toString().contains('Email atau kata sandi salah') ||
            e.toString().contains('dinonaktifkan')) {
          rethrow;
        }
      }
    }

    // 3. Fallback in-memory
    final matchedIndex = _fallbackUsers.indexWhere(
      (u) => u.email?.toLowerCase() == cleanEmail,
    );

    if (matchedIndex != -1) {
      var matched = _fallbackUsers[matchedIndex];
      final isActive = await isUserActive(matched.idUsers, email: cleanEmail);
      if (!isActive) {
        throw Exception('Akun Anda telah dinonaktifkan oleh Administrator. Silakan hubungi admin komplek.');
      }
      final hashedInput = hashPassword(cleanPassword);
      if (matched.password != null &&
          matched.password != cleanPassword &&
          matched.password != hashedInput) {
        throw Exception('Email atau kata sandi salah. Silakan coba lagi.');
      }
      if (matched.housing == null && matched.idHouse != null) {
        final h = await getHousingById(matched.idHouse!);
        if (h != null) {
          matched = matched.copyWith(housing: h);
          _fallbackUsers[matchedIndex] = matched;
        }
      }
      _currentUser = matched.copyWith(isActive: true);
      await _saveSessionToPrefs(_currentUser);
      _startUserStatusMonitoring(_currentUser!);
      return _currentUser;
    }

    throw Exception('Akun dengan email "$cleanEmail" belum terdaftar.');
  }

  @override
  Future<UserModel> registerWarga({
    required String name,
    required String email,
    required String password,
    String? phone,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanPhone = phone != null
        ? num.tryParse(phone.replaceAll(RegExp(r'[^0-9]'), ''))
        : null;

    final hashedPassword = hashPassword(password);
    final newUser = UserModel(
      nameUsers: name,
      email: cleanEmail,
      role: 'warga',
      password: hashedPassword,
      phoneNum: cleanPhone,
      idHouse: null,
      housing: null,
    );

    if (_client != null) {
      try {
        // 1. Mendaftar via Supabase Auth (Memicu pengiriman link verifikasi email resmi Supabase)
        await _client!.auth.signUp(
          email: cleanEmail,
          password: password,
          data: {'name': name, 'phone': phone, 'role': 'warga'},
        );

        // 2. Simpan profil ke tabel User
        final synced = await _insertUserToTable(newUser);
        if (synced != null) {
          _fallbackUsers.add(synced);
          return synced;
        }

        _fallbackUsers.add(newUser);
        return newUser;
      } on AuthException catch (e) {
        debugPrint('Supabase Auth signUp error: ${e.message}');
        if (e.message.toLowerCase().contains('already registered') ||
            e.message.toLowerCase().contains('already exists')) {
          throw Exception(
            'Email "$cleanEmail" sudah terdaftar. Silakan login atau periksa email verifikasi Anda.',
          );
        }
        throw Exception(e.message);
      } catch (e) {
        debugPrint('Supabase register warga fallback: $e');
        if (e.toString().contains('sudah terdaftar')) rethrow;
      }
    }

    if (_fallbackUsers.any((u) => u.email?.toLowerCase() == cleanEmail)) {
      throw Exception('Email "$cleanEmail" sudah terdaftar. Silakan login.');
    }

    final created = newUser.copyWith(idUsers: _fallbackUsers.length + 1);
    _fallbackUsers.add(created);
    _currentUser = created;
    await _saveSessionToPrefs(created);
    return created;
  }

  @override
  Future<UserModel> registerAdmin({
    required String name,
    required String email,
    required String password,
    String? phone,
  }) async {
    return registerWarga(
      name: name,
      email: email,
      password: password,
      phone: phone,
    );
  }

  @override
  Future<void> resendVerificationEmail(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    if (_client != null) {
      try {
        await _client!.auth.resend(type: OtpType.signup, email: cleanEmail);
      } catch (e) {
        debugPrint('Supabase resend email error: $e');
        throw Exception('Gagal mengirim ulang email verifikasi: $e');
      }
    }
  }

  @override
  Future<void> logout() async {
    _statusCheckTimer?.cancel();
    _statusCheckTimer = null;
    try {
      await _userStatusChannel?.unsubscribe();
    } catch (_) {}
    _userStatusChannel = null;

    _currentUser = null;
    await _saveSessionToPrefs(null);
    if (_client != null) {
      try {
        await _client!.auth.signOut();
      } catch (e) {
        debugPrint('Supabase signOut error: $e');
      }
    }
  }

  // ==========================================
  // HOUSING CRUD (IHousingService)
  // ==========================================

  @override
  Future<List<HousingModel>> getAllHousing() async {
    if (_client != null) {
      try {
        final response = await _client!.from('Housing').select();
        return (response as List)
            .map((item) => HousingModel.fromMap(item))
            .toList();
      } catch (e) {
        debugPrint('Supabase getAllHousing fallback: $e');
      }
    }
    return List.from(_fallbackHousing);
  }

  @override
  Future<HousingModel?> getHousingById(int idHouse) async {
    if (_client != null) {
      try {
        final response = await _client!
            .from('Housing')
            .select()
            .eq('id_house', idHouse)
            .maybeSingle();
        if (response != null) return HousingModel.fromMap(response);
      } catch (e) {
        debugPrint('Supabase getHousingById fallback: $e');
      }
    }
    try {
      return _fallbackHousing.firstWhere((h) => h.idHouse == idHouse);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<HousingModel> addHousing(HousingModel housing) async {
    final created = await createHousing(housing);
    // Kaitkan langsung perumahan ini ke profil admin yang sedang login
    if (_currentUser != null) {
      _currentUser = _currentUser!.copyWith(
        idHouse: created.idHouse,
        housing: created,
      );
      await _saveSessionToPrefs(_currentUser);
      final idx = _fallbackUsers.indexWhere(
        (u) =>
            u.idUsers == _currentUser!.idUsers ||
            u.email?.toLowerCase() == _currentUser!.email?.toLowerCase(),
      );
      if (idx != -1) {
        _fallbackUsers[idx] = _currentUser!;
      }
      if (_client != null) {
        try {
          if (_currentUser!.idUsers != null) {
            await _client!
                .from('User')
                .update({'id_house': created.idHouse})
                .eq('id_users', _currentUser!.idUsers!);
          } else if (_currentUser!.email != null) {
            await _client!
                .from('User')
                .update({'id_house': created.idHouse})
                .ilike('email', _currentUser!.email!);
          }
        } catch (e) {
          debugPrint('Link admin housing error: $e');
        }
      }
    }
    return created;
  }

  Future<HousingModel> createHousing(HousingModel housing) async {
    if (_client != null) {
      try {
        final res = await _client!
            .from('Housing')
            .insert(housing.toMap())
            .select()
            .single();
        final created = HousingModel.fromMap(res);
        _fallbackHousing.add(created);
        return created;
      } catch (e) {
        debugPrint('Supabase createHousing fallback: $e');
      }
    }
    final created = housing.copyWith(idHouse: _fallbackHousing.length + 1);
    _fallbackHousing.add(created);
    return created;
  }

  @override
  Future<HousingModel?> updateHousingAddress(int idHouse, String address) async {
    final cleanAddress = address.trim();
    HousingModel? updated;

    if (_client != null) {
      try {
        final res = await _client!
            .from('Housing')
            .update({'address': cleanAddress})
            .eq('id_house', idHouse)
            .select()
            .maybeSingle();
        if (res != null) {
          updated = HousingModel.fromMap(res);
        }
      } catch (e) {
        debugPrint('Supabase updateHousingAddress error: $e');
      }
    }

    final idx = _fallbackHousing.indexWhere((h) => h.idHouse == idHouse);
    if (idx != -1) {
      updated ??= _fallbackHousing[idx].copyWith(address: cleanAddress);
      _fallbackHousing[idx] = updated;
    } else if (updated != null) {
      _fallbackHousing.add(updated);
    }

    if (_currentUser != null && _currentUser!.idHouse == idHouse) {
      final newHousing =
          updated ?? _currentUser!.housing?.copyWith(address: cleanAddress);
      if (newHousing != null) {
        _currentUser = _currentUser!.copyWith(housing: newHousing);
        await _saveSessionToPrefs(_currentUser);
      }
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('housing_address_$idHouse', cleanAddress);
    } catch (_) {}

    return updated;
  }

  /// Memperbarui alamat perumahan dari profil Admin (membuat/mengaitkan Housing jika belum ada)
  Future<HousingModel?> updateAdminHousingAddress(String address) async {
    final cleanAddress = address.trim();
    if (_currentUser?.idHouse != null) {
      return updateHousingAddress(_currentUser!.idHouse!, cleanAddress);
    }

    final housings = await getAllHousing();
    if (housings.isNotEmpty && housings.first.idHouse != null) {
      final target = housings.first;
      final updated = await updateHousingAddress(target.idHouse!, cleanAddress);
      if (_currentUser != null) {
        _currentUser = _currentUser!.copyWith(
          idHouse: target.idHouse,
          housing: updated ?? target.copyWith(address: cleanAddress),
        );
        await _saveSessionToPrefs(_currentUser);
      }
      return updated ?? target.copyWith(address: cleanAddress);
    }

    return addHousing(
      HousingModel(nameHouse: 'Perumahan RESIK', address: cleanAddress),
    );
  }

  @override
  Future<bool> joinHousingForUser(int userId, dynamic houseCode) async {
    final codeStr = houseCode.toString().trim().toUpperCase();
    if (codeStr.isEmpty) return false;

    HousingModel? matched;

    // 1. Cek di database Supabase jika online
    if (_client != null) {
      try {
        final res = await _client!.from('Housing').select();
        final list = (res as List).map((i) => HousingModel.fromMap(i)).toList();
        for (var h in list) {
          final hc = h.houseCode?.toString().toUpperCase() ?? '';
          if (hc == codeStr || h.nameHouse.toUpperCase() == codeStr) {
            matched = h;
            break;
          }
        }
      } catch (e) {
        debugPrint('Supabase search housing error: $e');
      }
    }

    // 2. Cek di fallback perumahan (hanya cocokkan kode atau nama perumahan yang benar-benar tersimpan)
    if (matched == null) {
      for (var h in _fallbackHousing) {
        final hc = h.houseCode?.toString().toUpperCase() ?? '';
        if (hc == codeStr || h.nameHouse.toUpperCase() == codeStr) {
          matched = h;
          break;
        }
      }
    }

    // Jika kode tidak cocok dengan perumahan manapun yang dibuat admin, tolak!
    if (matched == null) {
      return false;
    }

    // Perbarui data pengguna lokal dan session
    final userIdx = _fallbackUsers.indexWhere((u) => u.idUsers == userId);
    if (userIdx != -1) {
      _fallbackUsers[userIdx] = _fallbackUsers[userIdx].copyWith(
        idHouse: matched.idHouse,
        housing: matched,
      );
    }

    // Pastikan _currentUser selalu diperbarui dengan data perumahan baru
    _currentUser =
        (_currentUser ??
                UserModel(idUsers: userId, nameUsers: 'Warga', role: 'warga'))
            .copyWith(idHouse: matched.idHouse, housing: matched);
    await _saveSessionToPrefs(_currentUser);

    // Simpan relasi ke Supabase User table (berdasarkan id_users atau email)
    if (_client != null) {
      try {
        if (_currentUser?.email != null) {
          await _client!
              .from('User')
              .update({'id_house': matched.idHouse})
              .ilike('email', _currentUser!.email!);
        } else {
          await _client!
              .from('User')
              .update({'id_house': matched.idHouse})
              .eq('id_users', userId);
        }
      } catch (e) {
        debugPrint('Supabase joinHousing fallback: $e');
      }
    }
    return true;
  }

  /// Helper untuk insert user ke tabel 'User' dengan fallback jika kolom opsional (seperti is_active atau id_house) tidak tersedia
  Future<UserModel?> _insertUserToTable(UserModel user) async {
    if (_client == null) return null;

    final fullMap = user.toMap();
    final attempts = <Map<String, dynamic>>[
      fullMap,
      Map<String, dynamic>.from(fullMap)..remove('is_active'),
      Map<String, dynamic>.from(fullMap)
        ..remove('is_active')
        ..remove('id_house'),
    ];

    for (final payload in attempts) {
      try {
        final res = await _client!
            .from('User')
            .insert(payload)
            .select()
            .single();
        return UserModel.fromMap(res);
      } catch (e) {
        debugPrint('Supabase _insertUserToTable attempt failed: $e');
      }
    }
    if (user.email != null && user.email!.trim().isNotEmpty) {
      return await getUserByEmail(user.email!);
    }
    return null;
  }

  /// Mengambil data user terbaru dari Supabase berdasarkan email
  Future<UserModel?> getUserByEmail(String email) async {
    final cleanEmail = email.trim().toLowerCase();
    if (_client != null) {
      try {
        final res = await _client!
            .from('User')
            .select('*, Housing(*)')
            .ilike('email', cleanEmail)
            .maybeSingle();
        if (res != null) return UserModel.fromMap(res);
      } catch (e) {
        debugPrint('Supabase getUserByEmail with Housing failed: $e');
        try {
          final res = await _client!
              .from('User')
              .select('*')
              .ilike('email', cleanEmail)
              .maybeSingle();
          if (res != null) return UserModel.fromMap(res);
        } catch (e2) {
          debugPrint('Supabase getUserByEmail fallback: $e2');
        }
      }
    }
    try {
      return _fallbackUsers.firstWhere(
        (u) => u.email?.toLowerCase() == cleanEmail,
      );
    } catch (_) {
      return null;
    }
  }

  // ==========================================
  // USER CRUD & PETUGAS (IUserService)
  // ==========================================

  @override
  Future<UserModel?> getUserById(int idUsers) async {
    if (_client != null) {
      try {
        final response = await _client!
            .from('User')
            .select('*, Housing(*)')
            .eq('id_users', idUsers)
            .maybeSingle();
        if (response != null) return UserModel.fromMap(response);
      } catch (e) {
        debugPrint('Supabase getUserById fallback: $e');
      }
    }
    try {
      return _fallbackUsers.firstWhere((u) => u.idUsers == idUsers);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<UserModel>> getUsersByRole(String role) async {
    final cleanRole = role.trim().toLowerCase();

    if (_client != null) {
      try {
        final response = await _client!
            .from('User')
            .select('*, Housing(*)')
            .ilike('role', cleanRole);
        final list = (response as List)
            .map((item) => UserModel.fromMap(item))
            .toList();
        return list; // Mengembalikan langsung data murni dari database Supabase
      } catch (e) {
        debugPrint(
          'Supabase getUsersByRole with Housing failed: $e, retrying without join...',
        );
        try {
          final response = await _client!
              .from('User')
              .select('*')
              .ilike('role', cleanRole);
          final list = (response as List)
              .map((item) => UserModel.fromMap(item))
              .toList();
          return list; // Mengembalikan langsung data murni dari database Supabase
        } catch (e2) {
          debugPrint('Supabase getUsersByRole fallback: $e2');
        }
      }
    }

    // Jika offline / client null, gunakan fallback lokal
    return _fallbackUsers
        .where((u) => u.role?.toLowerCase() == cleanRole)
        .toList();
  }

  @override
  Future<UserModel> addPetugas({
    required String name,
    required String phone,
    String? email,
    String? password,
    String? role = 'petugas',
    int? idHouse,
  }) async {
    final cleanPhone =
        num.tryParse(phone.replaceAll(RegExp(r'[^0-9]'), '')) ?? 081234567890;
    final generatedEmail = (email != null && email.trim().isNotEmpty)
        ? email.trim().toLowerCase()
        : '${name.toLowerCase().replaceAll(RegExp(r'\s+'), '.')}@resik.id';
    final userPassword = (password != null && password.trim().isNotEmpty)
        ? password.trim()
        : 'petugas123';
    final hashedPassword = hashPassword(userPassword);

    if (_fallbackUsers.any((u) => u.email?.toLowerCase() == generatedEmail)) {
      throw Exception(
        'Email "$generatedEmail" sudah digunakan oleh pengguna lain.',
      );
    }

    // Ambil perumahan spesifik admin atau idHouse yang dikirim
    HousingModel? targetHousing;
    if (idHouse != null) {
      targetHousing = await getHousingById(idHouse);
    }
    if (targetHousing == null && _currentUser?.housing != null) {
      targetHousing = _currentUser!.housing;
      idHouse = _currentUser!.housing!.idHouse;
    }

    final newPetugas = UserModel(
      nameUsers: name,
      phoneNum: cleanPhone,
      email: generatedEmail,
      role: role ?? 'petugas',
      password: hashedPassword,
      idHouse: idHouse,
      housing: targetHousing,
    );

    if (_client != null) {
      // 1. Simpan terlebih dahulu ke tabel User agar pasti muncul di daftar Admin
      final createdInDb = await _insertUserToTable(newPetugas);

      // 2. Daftarkan juga ke Supabase Auth (simpan sesi admin saat ini agar tidak tertimpa)
      final previousSession = _client!.auth.currentSession;
      try {
        await _client!.auth.signUp(
          email: generatedEmail,
          password: userPassword,
          data: {'name': name, 'phone': phone, 'role': role ?? 'petugas'},
        );
      } catch (authErr) {
        debugPrint('Supabase Auth signUp for petugas: $authErr');
      } finally {
        if (previousSession?.refreshToken != null) {
          try {
            await _client!.auth.setSession(previousSession!.refreshToken!);
          } catch (_) {}
        }
      }

      if (createdInDb != null) {
        final enriched = (createdInDb.housing == null && targetHousing != null)
            ? createdInDb.copyWith(housing: targetHousing)
            : createdInDb;
        _fallbackUsers.removeWhere(
          (u) => u.email?.toLowerCase() == generatedEmail,
        );
        _fallbackUsers.add(enriched);
        return enriched;
      }
    }

    final created = newPetugas.copyWith(idUsers: _fallbackUsers.length + 1);
    _fallbackUsers.add(created);
    return created;
  }

  @override
  Future<void> updateUserProfile(
    int idUsers, {
    String? name,
    String? phone,
    String? email,
    String? password,
    String? currentEmail,
  }) async {
    final updates = <String, dynamic>{};
    if (name != null) updates['name_users'] = name;
    if (phone != null) {
      updates['phone_num'] = num.tryParse(
        phone.replaceAll(RegExp(r'[^0-9]'), ''),
      );
    }
    if (email != null) updates['email'] = email;
    if (password != null && password.trim().isNotEmpty) {
      updates['password'] = hashPassword(password);
    }

    final lookupEmail =
        (currentEmail ?? _currentUser?.email)?.trim().toLowerCase();
    final oldName = _currentUser?.nameUsers.trim();
    final isPetugas = (_currentUser?.role ?? '').toLowerCase() == 'petugas';

    if (_client != null) {
      if (updates.isNotEmpty) {
        try {
          if (idUsers > 0) {
            await _client!.from('User').update(updates).eq('id_users', idUsers);
          } else if (lookupEmail != null && lookupEmail.isNotEmpty) {
            await _client!
                .from('User')
                .update(updates)
                .ilike('email', lookupEmail);
          }
        } catch (e) {
          debugPrint('Supabase updateUserProfile (User table): $e');
          if (lookupEmail != null && lookupEmail.isNotEmpty) {
            try {
              await _client!
                  .from('User')
                  .update(updates)
                  .ilike('email', lookupEmail);
            } catch (_) {}
          }
        }
      }

      if (isPetugas &&
          name != null &&
          name.trim().isNotEmpty &&
          oldName != null &&
          oldName.isNotEmpty &&
          oldName != name.trim()) {
        try {
          await _client!
              .from('Schedule')
              .update({'officer': name.trim()})
              .eq('officer', oldName);
          scheduleVersion.value++;
        } catch (e) {
          debugPrint('Sync Schedule officer rename skipped: $e');
        }
      }

      // Jika ada perubahan password dan ada sesi aktif Supabase Auth, sinkronkan juga ke auth.updateUser
      if (password != null && password.trim().isNotEmpty) {
        try {
          if (_client!.auth.currentUser != null) {
            await _client!.auth.updateUser(
              UserAttributes(password: password.trim()),
            );
          }
        } catch (authErr) {
          debugPrint('Supabase updateUser (auth.updateUser): $authErr');
        }
      }
    }

    // Simpan juga password ke SharedPreferences agar tetap tersimpan setelah logout & restart
    if (password != null && password.trim().isNotEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final targetEmail = email?.trim().toLowerCase() ??
            _currentUser?.email?.trim().toLowerCase() ??
            (_fallbackUsers.any((u) => u.idUsers == idUsers)
                ? _fallbackUsers.firstWhere((u) => u.idUsers == idUsers).email?.trim().toLowerCase()
                : null);
        if (targetEmail != null) {
          await prefs.setString('user_password_$targetEmail', hashPassword(password));
        }
      } catch (prefErr) {
        debugPrint('Save password to prefs error: $prefErr');
      }
    }

    final idx = _fallbackUsers.indexWhere(
      (u) =>
          (idUsers > 0 && u.idUsers == idUsers) ||
          (lookupEmail != null &&
              lookupEmail.isNotEmpty &&
              u.email?.toLowerCase() == lookupEmail),
    );
    if (idx != -1) {
      final old = _fallbackUsers[idx];
      _fallbackUsers[idx] = old.copyWith(
        nameUsers: name ?? old.nameUsers,
        phoneNum: phone != null
            ? num.tryParse(phone.replaceAll(RegExp(r'[^0-9]'), ''))
            : old.phoneNum,
        email: email ?? old.email,
        password: (password != null && password.trim().isNotEmpty)
            ? hashPassword(password)
            : old.password,
      );
      if (_currentUser != null &&
          ((idUsers > 0 && _currentUser!.idUsers == idUsers) ||
              (lookupEmail != null &&
                  lookupEmail.isNotEmpty &&
                  _currentUser!.email?.toLowerCase() == lookupEmail))) {
        _currentUser = _fallbackUsers[idx];
        await _saveSessionToPrefs(_currentUser);
      }
    } else if (_currentUser != null &&
        ((idUsers > 0 && _currentUser!.idUsers == idUsers) ||
            (lookupEmail != null &&
                lookupEmail.isNotEmpty &&
                _currentUser!.email?.toLowerCase() == lookupEmail))) {
      _currentUser = _currentUser!.copyWith(
        nameUsers: name ?? _currentUser!.nameUsers,
        phoneNum: phone != null
            ? num.tryParse(phone.replaceAll(RegExp(r'[^0-9]'), ''))
            : _currentUser!.phoneNum,
        email: email ?? _currentUser!.email,
        password: (password != null && password.trim().isNotEmpty)
            ? hashPassword(password)
            : _currentUser!.password,
      );
      await _saveSessionToPrefs(_currentUser);
    }
  }

  @override
  Future<void> toggleUserActiveStatus(
    int idUsers,
    bool isActive, {
    String? email,
  }) async {
    final cleanEmail = email?.trim().toLowerCase();

    // 1. Update ke Supabase (Primary Source of Truth)
    if (_client != null) {
      try {
        var query = _client!.from('User').update({'is_active': isActive});
        if (idUsers > 0) {
          await query.eq('id_users', idUsers);
        } else if (cleanEmail != null && cleanEmail.isNotEmpty) {
          await query.ilike('email', cleanEmail);
        }
      } catch (e) {
        debugPrint('Supabase toggleUserActiveStatus: $e');
      }
    }

    // 2. Simpan status ke SharedPreferences agar persist secara offline
    try {
      final prefs = await SharedPreferences.getInstance();
      if (idUsers > 0) {
        await prefs.setBool('user_active_$idUsers', isActive);
      }
      if (cleanEmail != null && cleanEmail.isNotEmpty) {
        await prefs.setBool('user_active_$cleanEmail', isActive);
      }
    } catch (e) {
      debugPrint('Save user active status to prefs: $e');
    }

    // 3. Update di memori fallback
    final idx = _fallbackUsers.indexWhere(
      (u) =>
          (idUsers > 0 && u.idUsers == idUsers) ||
          (cleanEmail != null &&
              cleanEmail.isNotEmpty &&
              u.email?.toLowerCase() == cleanEmail),
    );
    if (idx != -1) {
      _fallbackUsers[idx] = _fallbackUsers[idx].copyWith(isActive: isActive);
    } else if (cleanEmail != null && cleanEmail.isNotEmpty) {
      _fallbackUsers.add(
        UserModel(
          idUsers: idUsers > 0 ? idUsers : null,
          email: cleanEmail,
          nameUsers: cleanEmail.split('@').first,
          isActive: isActive,
        ),
      );
    }

    // 4. Update notifier agar dashboard Admin / layar pengguna langsung refresh
    userVersion.value++;

    // 5. Jika akun yang diubah adalah user yang saat ini sedang login, langsung tangani!
    if (_currentUser != null) {
      final isCurrent = (idUsers > 0 && _currentUser!.idUsers == idUsers) ||
          (cleanEmail != null &&
              cleanEmail.isNotEmpty &&
              _currentUser!.email?.toLowerCase() == cleanEmail);
      if (isCurrent) {
        _currentUser = _currentUser!.copyWith(isActive: isActive);
        if (!isActive) {
          await forceLogoutAndRedirect(
            'Akun Anda telah dinonaktifkan oleh Administrator. Akses aplikasi dihentikan.',
          );
        }
      }
    }
  }

  @override
  Future<bool> isUserActive(int? idUsers, {String? email}) async {
    if ((idUsers == null || idUsers <= 0) &&
        (email == null || email.trim().isEmpty)) {
      return true;
    }
    final cleanEmail = email?.trim().toLowerCase();

    // 1. Cek di Supabase (Primary Source of Truth ketika Online)
    if (_client != null) {
      try {
        var query = _client!.from('User').select('is_active');
        if (idUsers != null && idUsers > 0) {
          query = query.eq('id_users', idUsers);
        } else if (cleanEmail != null && cleanEmail.isNotEmpty) {
          query = query.ilike('email', cleanEmail);
        }
        final res = await query.maybeSingle();
        if (res != null && res['is_active'] != null) {
          final activeVal = res['is_active'];
          final active = activeVal == true ||
              activeVal.toString() == 'true' ||
              activeVal == 1;

          // Update cache lokal agar sinkron
          try {
            final prefs = await SharedPreferences.getInstance();
            if (idUsers != null && idUsers > 0) {
              await prefs.setBool('user_active_$idUsers', active);
            }
            if (cleanEmail != null && cleanEmail.isNotEmpty) {
              await prefs.setBool('user_active_$cleanEmail', active);
            }
          } catch (_) {}

          return active;
        }
      } catch (e) {
        debugPrint('Supabase isUserActive check: $e');
      }
    }

    // 2. Cek di SharedPreferences (Cache / Offline)
    try {
      final prefs = await SharedPreferences.getInstance();
      if (idUsers != null &&
          idUsers > 0 &&
          prefs.containsKey('user_active_$idUsers')) {
        return prefs.getBool('user_active_$idUsers') ?? true;
      }
      if (cleanEmail != null &&
          cleanEmail.isNotEmpty &&
          prefs.containsKey('user_active_$cleanEmail')) {
        return prefs.getBool('user_active_$cleanEmail') ?? true;
      }
    } catch (_) {}

    // 3. Cek di fallback users
    final matched = _fallbackUsers.firstWhere(
      (u) =>
          (idUsers != null && idUsers > 0 && u.idUsers == idUsers) ||
          (cleanEmail != null &&
              cleanEmail.isNotEmpty &&
              u.email?.toLowerCase() == cleanEmail),
      orElse: () => UserModel(nameUsers: '', isActive: true),
    );
    return matched.isActive;
  }

  // ==========================================
  // PICKUP REQUEST CRUD (IPickupService)
  // ==========================================

  List<PickupReqModel> _dedupePickupRequests(List<PickupReqModel> list) {
    final seenIds = <int>{};
    final result = <PickupReqModel>[];
    for (final item in list) {
      final id = item.idPickup;
      if (id != null) {
        if (!seenIds.add(id)) continue;
      }
      result.add(item);
    }
    return result;
  }

  Future<List<PickupReqModel>> _enrichPickupUsers(
    List<PickupReqModel> list,
  ) async {
    if (_client == null || list.every((r) => r.user != null)) return list;
    try {
      final userIds = list
          .where((r) => r.user == null && r.idUsers > 0)
          .map((r) => r.idUsers)
          .toSet()
          .toList();
      if (userIds.isEmpty) return list;

      final res = await _client!
          .from('User')
          .select('*')
          .inFilter('id_users', userIds);
      final userMap = <int, UserModel>{};
      for (final row in (res as List)) {
        final u = UserModel.fromMap(row as Map<String, dynamic>);
        if (u.idUsers != null) userMap[u.idUsers!] = u;
      }
      return list
          .map((r) => r.user == null ? r.copyWith(user: userMap[r.idUsers]) : r)
          .toList();
    } catch (_) {
      return list;
    }
  }

  @override
  Future<List<PickupReqModel>> getAllPickupRequests() async {
    if (_client != null) {
      try {
        final response = await _client!
            .from('Pickup_req')
            .select('*, User(*)')
            .order('pickup_date', ascending: false)
            .order('id_pickup', ascending: false);
        final list = _dedupePickupRequests(
          (response as List).map((item) => PickupReqModel.fromMap(item)).toList(),
        );
        _fallbackPickupRequests
          ..clear()
          ..addAll(list);
        return list;
      } catch (e) {
        debugPrint(
          'Supabase getAllPickupRequests with User join failed: $e. Retrying plain select...',
        );
        try {
          final response = await _client!
              .from('Pickup_req')
              .select('*')
              .order('pickup_date', ascending: false)
              .order('id_pickup', ascending: false);
          final rawList = _dedupePickupRequests(
            (response as List)
                .map((item) => PickupReqModel.fromMap(item))
                .toList(),
          );
          final list = await _enrichPickupUsers(rawList);
          _fallbackPickupRequests
            ..clear()
            ..addAll(list);
          return list;
        } catch (e2) {
          debugPrint('Supabase getAllPickupRequests error: $e2');
        }
      }
    }

    return _dedupePickupRequests(List.from(_fallbackPickupRequests));
  }

  @override
  Future<List<PickupReqModel>> getPickupRequestsByUserId(int userId) async {
    if (userId <= 0) return [];

    if (_client != null) {
      try {
        final response = await _client!
            .from('Pickup_req')
            .select('*, User(*)')
            .eq('id_users', userId)
            .order('pickup_date', ascending: false)
            .order('id_pickup', ascending: false);
        final list = _dedupePickupRequests(
          (response as List).map((item) => PickupReqModel.fromMap(item)).toList(),
        );
        return list;
      } catch (e) {
        debugPrint(
          'Supabase getPickupRequestsByUserId with User failed: $e, retrying plain select...',
        );
        try {
          final response = await _client!
              .from('Pickup_req')
              .select('*')
              .eq('id_users', userId)
              .order('pickup_date', ascending: false)
              .order('id_pickup', ascending: false);
          final rawList = _dedupePickupRequests(
            (response as List)
                .map((item) => PickupReqModel.fromMap(item))
                .toList(),
          );
          return await _enrichPickupUsers(rawList);
        } catch (e2) {
          debugPrint('Supabase getPickupRequestsByUserId error: $e2');
        }
      }
    }

    return _dedupePickupRequests(
      _fallbackPickupRequests.where((r) => r.idUsers == userId).toList(),
    );
  }

  @override
  Future<PickupReqModel> createPickupRequest(PickupReqModel request) async {
    await _assertUserIsActive();
    var effectiveUserId = request.idUsers;
    if (effectiveUserId <= 0) {
      final synced = await ensureCurrentUserSynced();
      effectiveUserId = synced?.idUsers ?? 0;
    }
    if (effectiveUserId <= 0) {
      throw Exception(
        'ID pengguna tidak valid. Silakan keluar dan masuk kembali sebelum mengirim laporan.',
      );
    }

    final normalizedRequest = request.copyWith(
      idPickup: null,
      idUsers: effectiveUserId,
      pickupDate: request.pickupDate ?? DateTime.now(),
      status: (request.status == null || request.status!.trim().isEmpty)
          ? 'pending'
          : request.status,
    );
    final insertPayload = normalizedRequest.toInsertMap();

    if (_client != null) {
      Map<String, dynamic>? insertedRow;
      Object? lastError;

      try {
        insertedRow = await _client!
            .from('Pickup_req')
            .insert(insertPayload)
            .select('*, User(*)')
            .single();
      } catch (e) {
        debugPrint('Supabase createPickupRequest with join failed: $e');
        lastError = e;
        try {
          insertedRow = await _client!
              .from('Pickup_req')
              .insert(insertPayload)
              .select('*')
              .single();
        } catch (e2) {
          debugPrint('Supabase createPickupRequest plain insert failed: $e2');
          lastError = e2;
        }
      }

      if (insertedRow == null) {
        throw Exception('Gagal menyimpan laporan ke Supabase: $lastError');
      }

      var created = PickupReqModel.fromMap(insertedRow);
      if (created.user == null) {
        final u = request.user ?? await getUserById(effectiveUserId);
        if (u != null) created = created.copyWith(user: u);
      }

      _fallbackPickupRequests.removeWhere(
        (r) => r.idPickup != null && r.idPickup == created.idPickup,
      );
      _fallbackPickupRequests.insert(0, created);
      pickupVersion.value++;
      return created;
    }

    final user = request.user ?? await getUserById(effectiveUserId);
    final created = normalizedRequest.copyWith(
      idPickup: DateTime.now().millisecondsSinceEpoch,
      user: user,
    );
    _fallbackPickupRequests.insert(0, created);
    pickupVersion.value++;
    return created;
  }

  /// Mengunggah file foto ke Bucket Supabase Storage 'laporan-sampah'
  /// Mengembalikan URL publik gambar yang bisa diakses langsung via internet
  /// Mengunggah file foto ke Bucket Supabase Storage 'laporan-sampah'
  /// Mengembalikan URL publik gambar permanen
  Future<String?> uploadLaporanPhoto({
    String? filePath,
    Uint8List? fileBytes,
    required String fileName,
  }) async {
    if (_client == null) return null;
    try {
      final ext = fileName.contains('.') ? fileName.split('.').last.toLowerCase() : 'jpg';
      final mime = (ext == 'png')
          ? 'image/png'
          : (ext == 'webp'
              ? 'image/webp'
              : (ext == 'gif' ? 'image/gif' : 'image/jpeg'));
      final cleanFileName =
          '${DateTime.now().millisecondsSinceEpoch}_${fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')}';

      if (fileBytes != null && fileBytes.isNotEmpty) {
        await _client!.storage
            .from('laporan-sampah')
            .uploadBinary(cleanFileName, fileBytes, fileOptions: FileOptions(contentType: mime, upsert: true));
      } else if (!kIsWeb && filePath != null && filePath.isNotEmpty && File(filePath).existsSync()) {
        final file = File(filePath);
        await _client!.storage
            .from('laporan-sampah')
            .upload(cleanFileName, file, fileOptions: FileOptions(contentType: mime, upsert: true));
      } else {
        return null;
      }

      final publicUrl = _client!.storage.from('laporan-sampah').getPublicUrl(cleanFileName);
      debugPrint('Foto berhasil diunggah ke Supabase Storage: $publicUrl');
      return publicUrl;
    } catch (e) {
      debugPrint('Gagal upload foto ke Supabase Storage: $e');
      return null;
    }
  }

  /// Mendapatkan URL publik permanen untuk foto laporan di Supabase Storage
  String getLaporanPhotoUrl(String photoRef) {
    if (photoRef.startsWith('http://') || photoRef.startsWith('https://')) {
      return photoRef;
    }
    if (_client != null) {
      try {
        return _client!.storage.from('laporan-sampah').getPublicUrl(photoRef);
      } catch (_) {}
    }
    return 'https://omapyuimorrmurughsok.supabase.co/storage/v1/object/public/laporan-sampah/$photoRef';
  }

  /// Mengambil tugas laporan pengangkutan sampah secara atomic (Open Task ala Driver Ojol)
  /// Memastikan 1 petugas hanya boleh memiliki 1 tugas aktif dalam satu waktu dan mencegah double assignment
  @override
  Future<Map<String, dynamic>> claimPickupTask(int idPickup, int officerId) async {
    await _assertUserIsActive();
    // 1. Verifikasi lokal / memori apakah petugas sedang memiliki tugas aktif
    final activeLocal = _fallbackPickupRequests.where((p) =>
        p.idPetugas == officerId &&
        (p.statusLabel == 'Diproses' || p.status == 'in_progress')).toList();
    if (activeLocal.isNotEmpty) {
      return {
        'success': false,
        'message': 'Anda masih memiliki 1 tugas aktif yang sedang dikerjakan. Harap selesaikan tugas tersebut terlebih dahulu.',
      };
    }

    if (_client != null) {
      try {
        // Cek tugas aktif di database secara langsung
        try {
          final activeDb = await _client!
              .from('Pickup_req')
              .select('id_pickup')
              .eq('id_petugas', officerId)
              .inFilter('status', ['in_progress', 'diproses']);
          if ((activeDb as List).isNotEmpty) {
            return {
              'success': false,
              'message': 'Anda masih memiliki 1 tugas aktif yang sedang dikerjakan. Harap selesaikan tugas tersebut terlebih dahulu.',
            };
          }
        } catch (_) {
          // Abaikan jika kolom id_petugas belum ada di DB
        }

        // Coba panggil RPC PostgreSQL claim_pickup_task jika fungsi database sudah terpasang
        try {
          final rpcRes = await _client!.rpc('claim_pickup_task', params: {
            'p_pickup_id': idPickup,
            'p_officer_id': officerId,
          });
          if (rpcRes != null && rpcRes is Map) {
            final isSuccess = rpcRes['success'] == true;
            if (isSuccess) {
              _updateLocalPickupClaim(idPickup, officerId);
              pickupVersion.value++;
            }
            return Map<String, dynamic>.from(rpcRes);
          }
        } catch (rpcErr) {
          debugPrint('RPC claim_pickup_task: $rpcErr. Falling back to atomic conditional update...');
        }

        // Fallback atomic query: hanya update jika status masih pending/baru (mencegah race condition)
        try {
          final updateRes = await _client!
              .from('Pickup_req')
              .update({
                'status': 'in_progress',
                'id_petugas': officerId,
              })
              .eq('id_pickup', idPickup)
              .inFilter('status', ['pending', 'baru'])
              .select('id_pickup, status');

          if ((updateRes as List).isEmpty) {
            return {
              'success': false,
              'message': 'Tugas ini sudah diambil oleh petugas lain atau telah selesai.',
            };
          }
        } catch (colErr) {
          if (_isMissingColumnError(colErr)) {
            // Kolom id_petugas belum dibuat di DB, update status saja
            final updateRes = await _client!
                .from('Pickup_req')
                .update({'status': 'in_progress'})
                .eq('id_pickup', idPickup)
                .inFilter('status', ['pending', 'baru'])
                .select('id_pickup, status');
            if ((updateRes as List).isEmpty) {
              return {
                'success': false,
                'message': 'Tugas ini sudah diambil oleh petugas lain atau telah selesai.',
              };
            }
          } else {
            rethrow;
          }
        }
      } catch (e) {
        debugPrint('claimPickupTask error: $e');
        return {
          'success': false,
          'message': 'Gagal mengambil tugas dari server: $e',
        };
      }
    }

    _updateLocalPickupClaim(idPickup, officerId);
    pickupVersion.value++;
    return {
      'success': true,
      'message': 'Tugas berhasil diambil! Silakan selesaikan pengangkutan sampah.',
    };
  }

  void _updateLocalPickupClaim(int idPickup, int officerId) {
    final idx = _fallbackPickupRequests.indexWhere((p) => p.idPickup == idPickup);
    if (idx != -1) {
      _fallbackPickupRequests[idx] = _fallbackPickupRequests[idx].copyWith(
        status: 'in_progress',
        idPetugas: officerId,
      );
    }
  }

  /// Mendapatkan daftar tugas yang tersedia (Open Task) dengan pengurutan FIFO
  /// (First In, First Out: laporan paling lama dibuat memiliki prioritas paling tinggi)
  @override
  Future<List<PickupReqModel>> getOpenPickupRequests() async {
    if (_client != null) {
      try {
        final res = await _client!
            .from('Pickup_req')
            .select('*, User(*)')
            .inFilter('status', ['pending', 'baru'])
            .order('pickup_date', ascending: true)
            .order('id_pickup', ascending: true);
        final list = (res as List)
            .map((item) => PickupReqModel.fromMap(item))
            .where((p) => p.idPetugas == null || p.idPetugas == 0)
            .toList();
        return _dedupePickupRequests(list);
      } catch (e) {
        debugPrint('getOpenPickupRequests joined query failed: $e, retrying plain select...');
        try {
          final res = await _client!
              .from('Pickup_req')
              .select('*')
              .inFilter('status', ['pending', 'baru'])
              .order('pickup_date', ascending: true)
              .order('id_pickup', ascending: true);
          final raw = (res as List)
              .map((item) => PickupReqModel.fromMap(item))
              .where((p) => p.idPetugas == null || p.idPetugas == 0)
              .toList();
          final list = await _enrichPickupUsers(raw);
          return _dedupePickupRequests(list);
        } catch (e2) {
          debugPrint('getOpenPickupRequests error: $e2');
        }
      }
    }

    final local = _fallbackPickupRequests
        .where((p) =>
            (p.statusLabel == 'Baru' || p.status == 'pending') &&
            (p.idPetugas == null || p.idPetugas == 0))
        .toList();
    local.sort((a, b) {
      final da = a.pickupDate ?? DateTime.fromMillisecondsSinceEpoch(0);
      final db = b.pickupDate ?? DateTime.fromMillisecondsSinceEpoch(0);
      final cmp = da.compareTo(db);
      if (cmp != 0) return cmp;
      return (a.idPickup ?? 0).compareTo(b.idPickup ?? 0);
    });
    return _dedupePickupRequests(local);
  }

  /// Mendapatkan tugas aktif milik petugas tertentu (status in_progress/diproses)
  @override
  Future<PickupReqModel?> getActivePickupForOfficer(int officerId) async {
    if (officerId <= 0) return null;
    if (_client != null) {
      try {
        final res = await _client!
            .from('Pickup_req')
            .select('*, User(*)')
            .eq('id_petugas', officerId)
            .inFilter('status', ['in_progress', 'diproses'])
            .order('pickup_date', ascending: false)
            .limit(1);
        if ((res as List).isNotEmpty) {
          return PickupReqModel.fromMap(res.first);
        }
      } catch (_) {
        // Fallback jika id_petugas tidak ada di DB
      }
    }

    final local = _fallbackPickupRequests.where((p) =>
        p.idPetugas == officerId &&
        (p.statusLabel == 'Diproses' || p.status == 'in_progress')).toList();
    return local.isNotEmpty ? local.first : null;
  }

  @override
  Future<void> updatePickupStatus(
    int idPickup,
    String newStatus, {
    int? idPetugas,
    String? proofPhoto,
  }) async {
    await _assertUserIsActive();

    // Validasi Foto Petugas: Petugas WAJIB menyertakan foto bukti saat menyelesaikan laporan
    final isCompleting = newStatus.trim().toLowerCase() == 'completed' ||
        newStatus.trim().toLowerCase() == 'selesai';
    final isPetugas = (_currentUser?.role ?? '').toLowerCase() == 'petugas' || idPetugas != null;

    if (isCompleting && isPetugas) {
      final hasProof = proofPhoto != null && proofPhoto.trim().isNotEmpty;
      if (!hasProof) {
        bool alreadyHasProof = false;
        final existingReport = _fallbackPickupRequests.firstWhere(
          (r) => r.idPickup == idPickup,
          orElse: () => PickupReqModel(idUsers: 0, description: ''),
        );
        if (existingReport.proofPhoto != null && existingReport.proofPhoto!.isNotEmpty) {
          alreadyHasProof = true;
        }
        if (!alreadyHasProof) {
          throw Exception(
            'Validasi Gagal: Petugas wajib mengunggah foto bukti pengangkutan sebelum menyelesaikan laporan.',
          );
        }
      }
    }
    if (_client != null) {
      try {
        final updateMap = <String, dynamic>{'status': newStatus};
        if (idPetugas != null && idPetugas > 0) {
          updateMap['id_petugas'] = idPetugas;
        }

        if (proofPhoto != null && proofPhoto.isNotEmpty) {
          String existingPhoto = '';
          try {
            final res = await _client!
                .from('Pickup_req')
                .select('photo')
                .eq('id_pickup', idPickup)
                .maybeSingle();
            if (res != null && res['photo'] != null) {
              existingPhoto = res['photo'].toString();
            }
          } catch (_) {}

          final wargaPart = existingPhoto.contains('|||')
              ? existingPhoto.split('|||')[0].trim()
              : existingPhoto.trim();
          final combined = '$wargaPart|||$proofPhoto';
          updateMap['photo'] = combined.length > 500 ? proofPhoto : combined;
        }

        try {
          final res = await _client!
              .from('Pickup_req')
              .update(updateMap)
              .eq('id_pickup', idPickup)
              .select('id_pickup, status')
              .maybeSingle();
          if (res == null) {
            throw Exception(
              'Laporan #$idPickup tidak ditemukan atau ditolak oleh izin database (RLS).',
            );
          }
        } catch (e) {
          if (_isMissingColumnError(e) && updateMap.containsKey('id_petugas')) {
            updateMap.remove('id_petugas');
            final res = await _client!
                .from('Pickup_req')
                .update(updateMap)
                .eq('id_pickup', idPickup)
                .select('id_pickup, status')
                .maybeSingle();
            if (res == null) {
              throw Exception(
                'Laporan #$idPickup tidak ditemukan atau ditolak oleh izin database (RLS).',
              );
            }
          } else {
            rethrow;
          }
        }
      } catch (e) {
        debugPrint('Supabase updatePickupStatus error: $e');
        throw Exception('Gagal memperbarui status laporan di Supabase: $e');
      }
    }

    final index = _fallbackPickupRequests.indexWhere(
      (p) => p.idPickup == idPickup,
    );
    if (index != -1) {
      final current = _fallbackPickupRequests[index];
      String? newPhoto = current.photo;
      if (proofPhoto != null && proofPhoto.isNotEmpty) {
        final currentPhoto = current.photo ?? '';
        final wargaPart = currentPhoto.contains('|||')
            ? currentPhoto.split('|||')[0].trim()
            : currentPhoto.trim();
        newPhoto = '$wargaPart|||$proofPhoto';
      }
      _fallbackPickupRequests[index] = current.copyWith(
        status: newStatus,
        idPetugas: idPetugas ?? current.idPetugas,
        photo: newPhoto,
      );
    }
    pickupVersion.value++;
  }

  @override
  Future<void> deletePickupRequest(int idPickup) async {
    if (_client != null) {
      try {
        await _client!.from('Pickup_req').delete().eq('id_pickup', idPickup);
      } catch (e) {
        debugPrint('Supabase deletePickupRequest error: $e');
        throw Exception('Gagal menghapus laporan di Supabase: $e');
      }
    }
    _fallbackPickupRequests.removeWhere((p) => p.idPickup == idPickup);
    pickupVersion.value++;
  }

  // ==========================================
  // PAYMENTS CRUD (IPaymentService)
  // ==========================================

  @override
  Future<List<PaymentModel>> getAllPayments() async {
    if (_client != null) {
      try {
        final response = await _client!
            .from('Payments')
            .select('*, User(*)')
            .order('paid_at', ascending: false);
        return (response as List)
            .map((item) => PaymentModel.fromMap(item))
            .toList();
      } catch (e) {
        debugPrint('Supabase getAllPayments fallback: $e');
      }
    }
    return List.from(_fallbackPayments);
  }

  @override
  Future<List<PaymentModel>> getPaymentsByUserId(int userId) async {
    if (_client != null) {
      try {
        final response = await _client!
            .from('Payments')
            .select('*, User(*)')
            .eq('id_users', userId)
            .order('paid_at', ascending: false);
        return (response as List)
            .map((item) => PaymentModel.fromMap(item))
            .toList();
      } catch (e) {
        debugPrint('Supabase getPaymentsByUserId fallback: $e');
      }
    }
    return _fallbackPayments.where((p) => p.idUsers == userId).toList();
  }

  // ==========================================
  // TARIF IURAN (SETTABLE DENGAN DEFAULT 50.000)
  // Tersinkronisasi dinamis via Supabase Database (tabel Housing)
  // ==========================================

  Future<int> getIuranTarif() async {
    // 1. Coba ambil tarif iuran aktif dari database Supabase (tabel Housing)
    if (_client != null) {
      try {
        final res = await _client!
            .from('Housing')
            .select('house_num')
            .not('house_num', 'is', null)
            .limit(1)
            .maybeSingle();
        if (res != null && res['house_num'] != null) {
          final val = int.tryParse(res['house_num'].toString());
          if (val != null && val > 0) {
            try {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setInt('resik_iuran_tarif', val);
            } catch (_) {}
            return val;
          }
        }
      } catch (e) {
        debugPrint('Supabase getIuranTarif fallback: $e');
      }
    }
    // 2. Fallback ke SharedPreferences lokal
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getInt('resik_iuran_tarif') ?? 50000;
    } catch (_) {
      return 50000;
    }
  }

  Future<void> setIuranTarif(int amount) async {
    // 1. Simpan di cache lokal SharedPreferences
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('resik_iuran_tarif', amount);
    } catch (e) {
      debugPrint('Set iuran tarif local error: $e');
    }

    // 2. Sinkronisasikan secara dinamis ke Supabase database (tabel Housing)
    if (_client != null) {
      try {
        await _client!
            .from('Housing')
            .update({'house_num': amount})
            .gt('id_house', 0);
      } catch (e) {
        debugPrint('Set iuran tarif Supabase error: $e');
      }
    }

    // 3. Notifikasi semua layar role warga dan admin secara reaktif
    paymentVersion.value++;
  }

  @override
  Future<PaymentModel> createPayment(PaymentModel payment) async {
    await _assertUserIsActive();
    final insertPayload = payment.toMap()..remove('id_payments');
    if (_client != null) {
      Map<String, dynamic>? res;
      Object? lastErr;
      try {
        res = await _client!
            .from('Payments')
            .insert(insertPayload)
            .select('*, User(*)')
            .single();
      } catch (e) {
        lastErr = e;
        try {
          res = await _client!
              .from('Payments')
              .insert(insertPayload)
              .select('*')
              .single();
        } catch (e2) {
          lastErr = e2;
        }
      }
      if (res == null) {
        throw Exception('Gagal menyimpan pembayaran ke Supabase: $lastErr');
      }
      final created = PaymentModel.fromMap(res);
      _fallbackPayments.insert(0, created);
      paymentVersion.value++;
      return created;
    }

    final user = payment.user ?? await getUserById(payment.idUsers);
    final created = payment.copyWith(
      idPayments: _fallbackPayments.length + 1,
      user: user,
      paidAt: payment.paidAt ?? DateTime.now(),
    );
    _fallbackPayments.insert(0, created);
    paymentVersion.value++;
    return created;
  }

  @override
  Future<Map<String, dynamic>> getPaymentStats({
    String? month,
    int? year,
  }) async {
    const monthNames = [
      'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
      'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'
    ];
    final now = DateTime.now();
    final effectiveMonth = month ?? monthNames[now.month - 1];
    final effectiveYear = year ?? now.year;

    final allPayments = await getAllPayments();
    final allWarga = await getUsersByRole('warga');

    final paidForMonth = allPayments
        .where((p) =>
            (p.month ?? '').trim().toLowerCase() == effectiveMonth.trim().toLowerCase() &&
            (p.year ?? p.paidAt?.year) == effectiveYear)
        .toList();
    final paidUserIds = paidForMonth.map((p) => p.idUsers).toSet();

    final totalCollected = paidForMonth.fold<int>(
      0,
      (sum, p) => sum + (p.amount ?? 0),
    );
    final lunasCount = paidUserIds.length;
    final belumLunasCount = allWarga
        .where((w) => !paidUserIds.contains(w.idUsers))
        .length;

    return {
      'month': effectiveMonth,
      'year': effectiveYear,
      'totalCollected': totalCollected,
      'lunasCount': lunasCount,
      'belumLunasCount': belumLunasCount,
      'targetCount': allWarga.length,
    };
  }

  @override
  Future<List<Map<String, dynamic>>> getUnpaidResidentsRecap({
    required String month,
    required int year,
  }) async {
    final allPayments = await getAllPayments();
    final allWarga = await getUsersByRole('warga');
    final tarif = await getIuranTarif();

    final paidForMonth = allPayments
        .where((p) =>
            (p.month ?? '').trim().toLowerCase() == month.trim().toLowerCase() &&
            (p.year ?? p.paidAt?.year) == year)
        .toList();
    final paidUserMap = {for (var p in paidForMonth) p.idUsers: p};

    final result = <Map<String, dynamic>>[];
    for (final w in allWarga) {
      final isPaid = paidUserMap.containsKey(w.idUsers);
      final payment = paidUserMap[w.idUsers];

      String housingText = w.housing?.nameHouse ?? 'Wilayah Perumahan';
      if (w.housing?.address != null && w.housing!.address!.isNotEmpty) {
        housingText = '$housingText (${w.housing!.address})';
      }

      result.add({
        'id_users': w.idUsers,
        'name': w.nameUsers,
        'initials': w.initials,
        'phone': w.displayPhone,
        'housing': housingText,
        'address': w.housing?.address ?? '-',
        'block': w.housing?.block ?? '-',
        'houseNum': w.housing?.houseNum?.toString() ?? '-',
        'period': '$month $year',
        'month': month,
        'year': year,
        'amount': isPaid
            ? payment?.formattedAmount ?? 'Rp${tarif.toString()}'
            : 'Rp${tarif.toString().replaceAllMapped(RegExp(r"(\d{1,3})(?=(\d{3})+(?!\d))"), (m) => "${m[1]}.")}',
        'rawAmount': isPaid ? (payment?.amount ?? tarif) : tarif,
        'status': isPaid ? 'Lunas' : 'Belum Lunas',
        'isPaid': isPaid,
        'paidAt': payment?.formattedPaidDate,
      });
    }

    return result;
  }

  // ==========================================
  // SCHEDULE SERVICE
  // ==========================================

  List<ScheduleModel> _dedupeSchedules(List<ScheduleModel> list) {
    final seenIds = <int>{};
    final result = <ScheduleModel>[];
    for (final item in list) {
      final id = item.idSchedule;
      if (id != null) {
        if (!seenIds.add(id)) continue;
      }
      result.add(item);
    }
    return result;
  }

  Future<List<ScheduleModel>> getAllSchedules() async {
    // 1. Coba ambil dari Supabase tabel "Schedule"
    if (_client != null) {
      try {
        final res = await _client!
            .from('Schedule')
            .select()
            .order('id_schedule', ascending: false);
        final list = _dedupeSchedules(
          (res as List).map((i) => ScheduleModel.fromMap(i)).toList(),
        );
        _fallbackSchedules
          ..clear()
          ..addAll(list);
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(
            'local_resik_schedules',
            jsonEncode(list.map((s) => s.toMap()).toList()),
          );
        } catch (_) {}
        return list;
      } catch (e) {
        debugPrint('Supabase getAllSchedules: $e');
      }
    }

    // 2. Jika offline / query gagal, ambil dari penyimpanan lokal perangkat (SharedPreferences)
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedStr = prefs.getString('local_resik_schedules');
      if (savedStr != null && savedStr.isNotEmpty) {
        final List decoded = jsonDecode(savedStr);
        final list = _dedupeSchedules(
          decoded.map((i) => ScheduleModel.fromMap(i)).toList(),
        );
        return list;
      }
    } catch (e) {
      debugPrint('Local schedules load error: $e');
    }

    // 3. Fallback memori
    return _dedupeSchedules(List.from(_fallbackSchedules));
  }

  Future<ScheduleModel> createSchedule(ScheduleModel schedule) async {
    await _assertUserIsActive();
    ScheduleModel? created;

    if (_client != null) {
      final withOfficerId = schedule.toMap()..remove('id_schedule');
      final withoutOfficerId = Map<String, dynamic>.from(withOfficerId)
        ..remove('id_users');
      final minimalMap = <String, dynamic>{
        'time': schedule.time,
        'area': schedule.area,
        'type': schedule.type,
        'status': schedule.status,
      };

      final attempts = <Map<String, dynamic>>[
        withOfficerId,
        if (withOfficerId.containsKey('id_users')) withoutOfficerId,
        minimalMap,
      ];

      Object? lastError;
      for (final payload in attempts) {
        try {
          final res = await _client!
              .from('Schedule')
              .insert(payload)
              .select()
              .single();
          created = ScheduleModel.fromMap(res);
          break;
        } catch (e) {
          debugPrint('Supabase createSchedule attempt failed: $e');
          lastError = e;
          if (!_isMissingColumnError(e)) {
            break;
          }
        }
      }

      if (created == null) {
        throw Exception('Gagal menyimpan jadwal ke Supabase: $lastError');
      }
    }

    created ??= schedule.copyWith(
      idSchedule: DateTime.now().millisecondsSinceEpoch,
    );

    _fallbackSchedules.removeWhere((s) => s.idSchedule == created!.idSchedule);
    _fallbackSchedules.insert(0, created);

    // Sinkronkan cache lokal SharedPreferences
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'local_resik_schedules',
        jsonEncode(_fallbackSchedules.map((s) => s.toMap()).toList()),
      );
    } catch (e) {
      debugPrint('Save local schedules error: $e');
    }

    scheduleVersion.value++;
    return created;
  }

  Future<void> updateScheduleStatus(
    int idSchedule,
    String newStatus, {
    String? proofPhoto,
  }) async {
    await _assertUserIsActive();

    // Validasi Foto Petugas: Petugas WAJIB mengunggah foto bukti saat menyelesaikan jadwal
    final isCompleting = ScheduleModel.isCompletedStatus(newStatus);
    final isPetugas = (_currentUser?.role ?? '').toLowerCase() == 'petugas';

    if (isCompleting && isPetugas) {
      final hasProof = proofPhoto != null && proofPhoto.trim().isNotEmpty;
      if (!hasProof) {
        throw Exception(
          'Validasi Gagal: Petugas wajib mengunggah foto bukti pengangkutan sebelum menyelesaikan jadwal.',
        );
      }
    }
    ScheduleModel? updatedFromDb;
    if (_client != null) {
      try {
        final res = await _client!
            .from('Schedule')
            .update({'status': newStatus})
            .eq('id_schedule', idSchedule)
            .select()
            .maybeSingle();
        if (res == null) {
          throw Exception(
            'Jadwal #$idSchedule tidak ditemukan atau pembaruan ditolak oleh izin database (RLS).',
          );
        }
        updatedFromDb = ScheduleModel.fromMap(res);
      } catch (e) {
        debugPrint('Supabase updateScheduleStatus error: $e');
        throw Exception('Gagal memperbarui status jadwal di Supabase: $e');
      }
    }

    final idx = _fallbackSchedules.indexWhere((s) => s.idSchedule == idSchedule);
    if (idx != -1) {
      _fallbackSchedules[idx] =
          updatedFromDb ?? _fallbackSchedules[idx].copyWith(status: newStatus);
    } else if (updatedFromDb != null) {
      _fallbackSchedules.insert(0, updatedFromDb);
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final savedStr = prefs.getString('local_resik_schedules');
      if (savedStr != null && savedStr.isNotEmpty) {
        final List decoded = jsonDecode(savedStr);
        final updatedList = decoded.map((item) {
          final s = ScheduleModel.fromMap(item as Map<String, dynamic>);
          if (s.idSchedule == idSchedule) {
            return updatedFromDb ?? s.copyWith(status: newStatus);
          }
          return s;
        }).toList();
        await prefs.setString(
          'local_resik_schedules',
          jsonEncode(updatedList.map((s) => s.toMap()).toList()),
        );
      }
    } catch (e) {
      debugPrint('Update local schedules error: $e');
    }

    scheduleVersion.value++;
  }

  Future<void> deleteSchedule(dynamic idSchedule) async {
    if (idSchedule == null) return;

    // 1. Hapus dari Supabase
    if (_client != null) {
      try {
        await _client!
            .from('Schedule')
            .delete()
            .eq('id_schedule', idSchedule);
      } catch (e) {
        debugPrint('Supabase deleteSchedule error: $e');
        throw Exception('Gagal menghapus jadwal di Supabase: $e');
      }
    }

    // 2. Hapus dari memori fallback
    _fallbackSchedules.removeWhere(
      (s) => s.idSchedule.toString() == idSchedule.toString(),
    );

    // 3. Hapus dari penyimpanan lokal SharedPreferences
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedStr = prefs.getString('local_resik_schedules');
      if (savedStr != null && savedStr.isNotEmpty) {
        final List decoded = jsonDecode(savedStr);
        final updatedList = decoded
            .map((i) => ScheduleModel.fromMap(i as Map<String, dynamic>))
            .where((s) => s.idSchedule.toString() != idSchedule.toString())
            .toList();
        await prefs.setString(
          'local_resik_schedules',
          jsonEncode(updatedList.map((s) => s.toMap()).toList()),
        );
      }
    } catch (e) {
      debugPrint('Delete local schedule error: $e');
    }

    scheduleVersion.value++;
  }

  // ==========================================
  // WASTE LOGS (PENGUMPULAN & TIMBANGAN SAMPAH)
  // ==========================================

  Future<void> recordWasteReport({
    required String area,
    required double organikKg,
    required double nonOrganikKg,
    int? idSchedule,
    String? officerName,
    String? notes,
    String? proofPhoto,
  }) async {
    await _assertUserIsActive();

    // Validasi Foto Petugas: Petugas wajib mengunggah foto bukti pengangkutan sampah
    final isPetugas = (_currentUser?.role ?? '').toLowerCase() == 'petugas';
    if (isPetugas && (proofPhoto == null || proofPhoto.trim().isEmpty)) {
      throw Exception(
        'Validasi Gagal: Petugas wajib mengunggah foto bukti pengangkutan sampah.',
      );
    }
    final now = DateTime.now();
    final logData = <String, dynamic>{
      'area': area,
      'organik_kg': organikKg,
      'non_organik_kg': nonOrganikKg,
      'total_kg': organikKg + nonOrganikKg,
      'created_at': now.toIso8601String(),
      'officer_name': officerName ?? _currentUser?.nameUsers ?? 'Petugas',
      ...?idSchedule != null ? {'id_schedule': idSchedule} : null,
      ...?notes != null && notes.trim().isNotEmpty
          ? {'notes': notes.trim()}
          : null,
    };

    if (_client != null) {
      final minimalLog = <String, dynamic>{
        'area': area,
        'organik_kg': organikKg,
        'non_organik_kg': nonOrganikKg,
        'total_kg': organikKg + nonOrganikKg,
        'created_at': now.toIso8601String(),
      };
      bool inserted = false;
      Object? lastError;
      for (final payload in [logData, minimalLog]) {
        try {
          await _client!.from('Waste_log').insert(payload).select().single();
          inserted = true;
          break;
        } catch (e) {
          debugPrint('Supabase recordWasteReport attempt failed: $e');
          lastError = e;
          if (!_isMissingColumnError(e)) {
            break;
          }
        }
      }
      if (!inserted) {
        throw Exception(
          'Gagal menyimpan hasil timbangan ke Supabase: $lastError',
        );
      }
    }

    _fallbackWasteLogs.insert(0, logData);

    // Simpan ke SharedPreferences sebagai cache offline
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedStr = prefs.getString('local_resik_waste_logs');
      final existing = (savedStr != null && savedStr.isNotEmpty)
          ? List<Map<String, dynamic>>.from(jsonDecode(savedStr) as List)
          : <Map<String, dynamic>>[];
      final updatedLogs = [logData, ...existing];
      await prefs.setString(
        'local_resik_waste_logs',
        jsonEncode(updatedLogs),
      );
    } catch (e) {
      debugPrint('Save local waste logs error: $e');
    }

    wasteLogVersion.value++;

    if (idSchedule != null && idSchedule > 0) {
      await updateScheduleStatus(idSchedule, 'Selesai', proofPhoto: proofPhoto);
    } else if (idSchedule != null) {
      throw Exception('ID jadwal tidak valid sehingga status tidak dapat disimpan.');
    }
  }

  Future<List<Map<String, dynamic>>> getAllWasteLogs() async {
    // 1. Coba ambil dari Supabase tabel "Waste_log"
    if (_client != null) {
      try {
        final res = await _client!
            .from('Waste_log')
            .select()
            .order('created_at', ascending: false);
        final list = List<Map<String, dynamic>>.from(res as List);
        _fallbackWasteLogs
          ..clear()
          ..addAll(list);
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('local_resik_waste_logs', jsonEncode(list));
        } catch (_) {}
        return list;
      } catch (e) {
        debugPrint('Supabase getAllWasteLogs: $e');
      }
    }

    // 2. Jika offline / query gagal, ambil dari SharedPreferences
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedStr = prefs.getString('local_resik_waste_logs');
      if (savedStr != null && savedStr.isNotEmpty) {
        final List decoded = jsonDecode(savedStr);
        return List<Map<String, dynamic>>.from(decoded);
      }
    } catch (e) {
      debugPrint('Local waste logs load error: $e');
    }

    return List.from(_fallbackWasteLogs);
  }
}
