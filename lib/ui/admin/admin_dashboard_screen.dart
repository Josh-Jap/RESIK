import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_colors.dart';
import '../../backend/backend.dart';
import '../widgets/resik_avatar_badge.dart';
import 'admin_housing_regis_dialog.dart';
import '../widgets/resik_detail_laporan_screen.dart';

class AdminDashboardScreen extends StatefulWidget {
  final Function(int, {String? filter})? onNavigateTab;

  const AdminDashboardScreen({super.key, this.onNavigateTab});

  @override
  State<AdminDashboardScreen> createState() => AdminDashboardScreenState();
}

class AdminDashboardScreenState extends State<AdminDashboardScreen> {
  final SupabaseService _supabaseService = SupabaseService.instance;
  List<PickupReqModel> _queueReports = [];
  List<PickupReqModel> _recentActivities = [];
  int _totalReportsCount = 0;
  int _completedCount = 0;
  int _inProgressCount = 0;
  int _pendingCount = 0;
  int _unpaidCount = 0;
  int _paidCount = 0;
  int _monthIncome = 0;
  String _currentMonthName = '';
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _supabaseService.pickupVersion.addListener(_onPickupChanged);
    _supabaseService.paymentVersion.addListener(_onPickupChanged);
    _loadDashboardData();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _promptHousingIfFirstTime();
    });
  }

  void _onPickupChanged() {
    if (mounted) _loadDashboardData();
  }

  @override
  void dispose() {
    _supabaseService.pickupVersion.removeListener(_onPickupChanged);
    _supabaseService.paymentVersion.removeListener(_onPickupChanged);
    super.dispose();
  }

  Future<void> refreshData() => _loadDashboardData();

  void _promptHousingIfFirstTime() async {
    // 1. Cek penyimpanan lokal permanen (SharedPreferences)
    final prefs = await SharedPreferences.getInstance();
    var user = _supabaseService.currentUser;

    // 1. Cek jika perumahan belum tersinkron di session tetapi sudah ada di Supabase
    if (user != null && (user.housing == null || user.idHouse == null)) {
      if (user.idUsers != null) {
        final fresh = await _supabaseService.getUserById(user.idUsers!);
        if (fresh != null) user = fresh;
      } else if (user.email != null) {
        final fresh = await _supabaseService.getUserByEmail(user.email!);
        if (fresh != null) user = fresh;
      }
      if (user.housing == null && user.idHouse != null) {
        final h = await _supabaseService.getHousingById(user.idHouse!);
        if (h != null) user = user.copyWith(housing: h);
      }
      _supabaseService.setCurrentUser(user);
    }

    // Jika di database Supabase belum ada perumahan sama sekali, bersihkan cache lokal lama
    if (user != null && user.housing == null && user.idHouse == null) {
      final allHousings = await _supabaseService.getAllHousing();
      if (allHousings.isEmpty) {
        await prefs.remove('has_registered_housing');
        await prefs.remove('saved_housing_name');
        await prefs.remove('saved_housing_code');
      }
    }

    final hasRegisteredLocally =
        prefs.getBool('has_registered_housing') ?? false;
    final savedName = prefs.getString('saved_housing_name');
    final savedCode = prefs.getString('saved_housing_code');

    // Jika di lokal sudah pernah diisi (misal mode offline), pasang ke user session jika belum ada
    if (hasRegisteredLocally &&
        savedName != null &&
        user != null &&
        user.housing == null) {
      user = user.copyWith(
        housing: HousingModel(
          idHouse: user.idHouse ?? 1,
          nameHouse: savedName,
          houseCode: int.tryParse(savedCode ?? '123456'),
          address: 'Wilayah Perumahan',
        ),
      );
      _supabaseService.setCurrentUser(user);
      if (mounted) setState(() {});
    }

    // 3. Jika sudah pernah diisi (baik di DB Supabase maupun di lokal HP/Laptop), JANGAN munculkan dialog lagi!
    if (hasRegisteredLocally ||
        (user?.housing != null || user?.idHouse != null)) {
      return;
    }

    // Pop-up HANYA muncul jika benar-benar pertama kali install dan belum pernah diisi
    if (mounted) {
      final res = await AdminHousingRegisDialog.show(
        context,
        isMandatory: true, // Wajib diisi saat pertama kali install/setup
      );
      if (res != null && mounted) {
        await prefs.setBool('has_registered_housing', true);
        await prefs.setString('saved_housing_name', res.nameHouse);
        if (res.houseCode != null) {
          await prefs.setString('saved_housing_code', res.houseCode.toString());
        }
        await _loadDashboardData();
        setState(() {});
      }
    }
  }

  Future<void> _loadDashboardData() async {
    setState(() => _isLoading = true);
    try {
      final reports = await _supabaseService.getAllPickupRequests();
      final paymentStats = await _supabaseService.getPaymentStats();

      final completed = reports.where((r) => r.statusLabel == 'Selesai').length;
      final inProgress = reports.where((r) => r.statusLabel == 'Diproses').length;
      final pending = reports.where((r) => r.statusLabel == 'Baru').length;

      // Antrean Laporan FIFO: Prioritaskan laporan yang paling lama belum diambil
      final queue = reports.where((r) => r.statusLabel == 'Baru').toList();
      queue.sort((a, b) {
        final da = a.pickupDate ?? DateTime.fromMillisecondsSinceEpoch(0);
        final db = b.pickupDate ?? DateTime.fromMillisecondsSinceEpoch(0);
        final c = da.compareTo(db);
        if (c != 0) return c;
        return (a.idPickup ?? 0).compareTo(b.idPickup ?? 0);
      });

      // Aktivitas Terbaru: Laporan terbaru masuk atau diperbarui di sistem
      final activities = List<PickupReqModel>.from(reports);
      activities.sort((a, b) {
        final da = a.pickupDate ?? DateTime.fromMillisecondsSinceEpoch(0);
        final db = b.pickupDate ?? DateTime.fromMillisecondsSinceEpoch(0);
        return db.compareTo(da);
      });

      if (mounted) {
        setState(() {
          _totalReportsCount = reports.length;
          _completedCount = completed;
          _inProgressCount = inProgress;
          _pendingCount = pending;
          _unpaidCount = paymentStats['belumLunasCount'] as int? ?? 0;
          _paidCount = paymentStats['lunasCount'] as int? ?? 0;
          _monthIncome = paymentStats['totalCollected'] as int? ?? 0;
          _currentMonthName = paymentStats['month'] as String? ?? '';
          _queueReports = queue.take(3).toList();
          _recentActivities = activities.take(4).toList();
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final adminUser = _supabaseService.currentUser;
    final adminName = adminUser?.nameUsers ?? 'Admin';
    final housingName = adminUser?.housing?.nameHouse.isNotEmpty == true
        ? adminUser!.housing!.nameHouse
        : 'perumahan Anda';

    return Scaffold(
      backgroundColor: AppColors.scaffoldBg, // #F5F3EA
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadDashboardData,
          color: AppColors.primaryGreen,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(
              horizontal: 20.0,
              vertical: 16.0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Selamat pagi, $adminName',
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary, // #252A27
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Pantau kebersihan $housingName hari ini.',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary, // #7FA68C
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Avatar Profile Badge
                    ResikAvatarBadge(
                      onTap: () => widget.onNavigateTab?.call(5),
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                // Summary Card (#245C4A)
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.primaryGreen, // #245C4A
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primaryGreen.withValues(alpha: 0.25),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    children: [
                      // Top row: status indicator & date
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: AppColors.accentMint, // #83EBAB
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Text(
                                'Lingkungan terkendali',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const Text(
                            'Status Terkini',
                            style: TextStyle(
                              color: Color(0xFFC7EBD6),
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 16),

                      // 4 Stats Columns Ringkasan Statistik
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: _buildStatCol(
                              '$_totalReportsCount',
                              'Total',
                              onTap: () => widget.onNavigateTab?.call(1, filter: 'Semua'),
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 28,
                            color: Colors.white.withValues(alpha: 0.2),
                          ),
                          Expanded(
                            child: _buildStatCol(
                              '$_pendingCount',
                              'Menunggu',
                              onTap: () => widget.onNavigateTab?.call(1, filter: 'Baru'),
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 28,
                            color: Colors.white.withValues(alpha: 0.2),
                          ),
                          Expanded(
                            child: _buildStatCol(
                              '$_inProgressCount',
                              'Diproses',
                              onTap: () => widget.onNavigateTab?.call(1, filter: 'Diproses'),
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 28,
                            color: Colors.white.withValues(alpha: 0.2),
                          ),
                          Expanded(
                            child: _buildStatCol(
                              '$_completedCount',
                              'Selesai',
                              onTap: () => widget.onNavigateTab?.call(1, filter: 'Selesai'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 22),

                // Section: Aksi cepat
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Aksi cepat',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary, // #252A27
                      ),
                    ),
                    InkWell(
                      onTap: () async {
                        await AdminHousingRegisDialog.show(context);
                        _loadDashboardData();
                      },
                      child: Row(
                        children: const [
                          Icon(
                            Icons.add_home_outlined,
                            size: 15,
                            color: AppColors.primaryGreen,
                          ),
                          SizedBox(width: 4),
                          Text(
                            '+ Perumahan',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primaryGreen,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                // 4 Quick Actions Row
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _buildQuickAction(
                      icon: Icons.assignment_outlined,
                      label: 'Kelola laporan',
                      onTap: () => widget.onNavigateTab?.call(1),
                    ),
                    _buildQuickAction(
                      icon: Icons.calendar_month_outlined,
                      label: 'Atur jadwal',
                      onTap: () => widget.onNavigateTab?.call(3),
                    ),
                    _buildQuickAction(
                      icon: Icons.group_outlined,
                      label: 'Data user',
                      onTap: () => widget.onNavigateTab?.call(4),
                    ),
                    _buildQuickAction(
                      icon: Icons.campaign_outlined,
                      label: 'Iuran tahunan',
                      onTap: () => widget.onNavigateTab?.call(6),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                // ==========================================
                // CARD MONITORING PEMBAYARAN & TUNGGAKAN
                // ==========================================
                Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    onTap: () => widget.onNavigateTab?.call(6, filter: 'Belum Lunas'),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _unpaidCount > 0
                              ? Colors.red.shade200
                              : AppColors.primaryGreen.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: _unpaidCount > 0
                                  ? Colors.red.shade50
                                  : AppColors.primaryGreen.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              Icons.account_balance_wallet_outlined,
                              color: _unpaidCount > 0
                                  ? AppColors.danger
                                  : AppColors.primaryGreen,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Monitoring Iuran $_currentMonthName',
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '$_paidCount Lunas · Masuk Rp${_monthIncome.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.')}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: _unpaidCount > 0
                                  ? AppColors.danger
                                  : AppColors.primaryGreen,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _unpaidCount > 0
                                      ? '$_unpaidCount Belum Lunas'
                                      : 'Semua Lunas',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 3),
                                const Icon(
                                  Icons.arrow_forward_ios_rounded,
                                  size: 10,
                                  color: Colors.white,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 22),

                // ==========================================
                // SECTION 1: ANTREAN LAPORAN (FIFO TERTUA DULU)
                // ==========================================
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'Antrean Laporan',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    InkWell(
                      onTap: () => widget.onNavigateTab?.call(1, filter: 'Baru'),
                      child: const Text(
                        'Lihat semua antrean',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryGreen,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                if (_isLoading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16.0),
                      child: CircularProgressIndicator(color: AppColors.primaryGreen),
                    ),
                  )
                else if (_queueReports.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Center(
                      child: Text(
                        'Tidak ada antrean laporan baru yang menunggu penanganan.',
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                      ),
                    ),
                  )
                else
                  ..._queueReports.asMap().entries.map((entry) {
                    final idx = entry.key + 1;
                    final report = entry.value;
                    final reporterName = report.user?.nameUsers ?? 'Warga';

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8.0),
                      child: _buildReportCard(
                        icon: Icons.hourglass_top_rounded,
                        title: '#$idx $reporterName · ${report.category ?? 'Pengaduan Sampah'}',
                        subtitle: '$reporterName (${report.tanggalPickup ?? 'Baru saja'}) · ${report.description}',
                        badgeText: 'Menunggu',
                        badgeBg: AppColors.badgeBaruBg,
                        badgeTextColor: AppColors.badgeBaruText,
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) => ResikDetailLaporanScreen(
                                reportData: {
                                  'id': report.idPickup,
                                  'title': report.category ?? 'Pengaduan Sampah',
                                  'location': report.shortLocation,
                                  'reporter': reporterName,
                                  'time': report.tanggalPickup ?? 'Baru saja',
                                  'desc': report.description,
                                  'status': report.status,
                                  'photo': report.photo,
                                },
                                role: 'admin',
                              ),
                            ),
                          ).then((_) => _loadDashboardData());
                        },
                      ),
                    );
                  }),

                const SizedBox(height: 22),

                // ==========================================
                // SECTION 2: AKTIVITAS TERBARU DARI SELURUH SISTEM
                // ==========================================
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Aktivitas Terbaru Sistem',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    InkWell(
                      onTap: () => widget.onNavigateTab?.call(1, filter: 'Semua'),
                      child: const Text(
                        'Seluruh laporan',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryGreen,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                if (_isLoading)
                  const SizedBox()
                else if (_recentActivities.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Center(
                      child: Text(
                        'Belum ada aktivitas laporan terkini.',
                        style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                      ),
                    ),
                  )
                else
                  ..._recentActivities.map((report) {
                    final isSelesai = report.statusLabel == 'Selesai';
                    final isDiproses = report.statusLabel == 'Diproses';

                    final badgeBg = isSelesai
                        ? AppColors.badgeSelesaiBg
                        : (isDiproses ? AppColors.badgeDiprosesBg : AppColors.badgeBaruBg);
                    final badgeTextColor = isSelesai
                        ? AppColors.badgeSelesaiText
                        : (isDiproses ? AppColors.badgeDiprosesText : AppColors.badgeBaruText);

                    final reporterName = report.user?.nameUsers ?? 'Warga';

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8.0),
                      child: _buildReportCard(
                        icon: isSelesai
                            ? Icons.eco_outlined
                            : (isDiproses ? Icons.local_shipping_outlined : Icons.delete_outline_rounded),
                        title: '$reporterName: ${report.category ?? 'Pengaduan Sampah'}',
                        subtitle: '${report.tanggalPickup ?? 'Baru saja'} · ${report.description}',
                        badgeText: report.statusLabel,
                        badgeBg: badgeBg,
                        badgeTextColor: badgeTextColor,
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) => ResikDetailLaporanScreen(
                                reportData: {
                                  'id': report.idPickup,
                                  'title': report.category ?? 'Pengaduan Sampah',
                                  'location': report.shortLocation,
                                  'reporter': reporterName,
                                  'time': report.tanggalPickup ?? 'Baru saja',
                                  'desc': report.description,
                                  'status': report.status,
                                  'photo': report.photo,
                                },
                                role: 'admin',
                              ),
                            ),
                          ).then((_) => _loadDashboardData());
                        },
                      ),
                    );
                  }),

                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatCol(String count, String label, {VoidCallback? onTap}) {
    final col = Column(
      children: [
        Text(
          count,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFFC7EBD6),
            fontSize: 10.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );

    if (onTap != null) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: col,
        ),
      );
    }
    return col;
  }

  Widget _buildQuickAction({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 74,
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: AppColors.cardBg, // #FFFFFF
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border), // #D9DDD7
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.02),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(
                icon,
                color: AppColors.primaryGreen, // #245C4A
                size: 22,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary, // #252A27
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReportCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required String badgeText,
    required Color badgeBg,
    required Color badgeTextColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.cardBg, // #FFFFFF
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border), // #D9DDD7
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppColors.cardSubtle,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: AppColors.primaryGreen, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary, // #252A27
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary, // #7FA68C
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                badgeText,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: badgeTextColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
