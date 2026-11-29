import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../../backend/backend.dart';
import '../widgets/resik_avatar_badge.dart';
import '../widgets/resik_detail_laporan_screen.dart';

class PetugasDashboardScreen extends StatefulWidget {
  final Function(int, {String? filter})? onNavigateTab;

  const PetugasDashboardScreen({super.key, this.onNavigateTab});

  @override
  State<PetugasDashboardScreen> createState() => PetugasDashboardScreenState();
}

class PetugasDashboardScreenState extends State<PetugasDashboardScreen> {
  List<PickupReqModel> _reports = [];
  List<PickupReqModel> _openTasks = [];
  PickupReqModel? _activeTask;
  bool _isLoading = true;
  int? _claimingPickupId;

  @override
  void initState() {
    super.initState();
    SupabaseService.instance.pickupVersion.addListener(_onPickupChanged);
    _loadData();
  }

  void _onPickupChanged() {
    if (mounted) _loadData();
  }

  @override
  void dispose() {
    SupabaseService.instance.pickupVersion.removeListener(_onPickupChanged);
    super.dispose();
  }

  Future<void> refreshData() => _loadData();

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      var user = SupabaseService.instance.currentUser;
      if (user != null) {
        final id = user.idUsers;
        if (id != null) {
          final fresh = await SupabaseService.instance.getUserById(id);
          if (fresh != null) user = fresh;
        }
        if (user.housing == null && user.idHouse != null) {
          final h = await SupabaseService.instance.getHousingById(
            user.idHouse!,
          );
          if (h != null) user = user.copyWith(housing: h);
        }
        SupabaseService.instance.setCurrentUser(user);
      }

      final officerId = user?.idUsers ?? 0;

      // 1. Ambil seluruh laporan untuk ringkasan statistik
      final list = await SupabaseService.instance.getAllPickupRequests();

      // 2. Ambil Open Task (FIFO: tugas pending paling lama dulu)
      final openList = await SupabaseService.instance.getOpenPickupRequests();

      // 3. Ambil Tugas Aktif milik Petugas ini
      PickupReqModel? active;
      if (officerId > 0) {
        active = await SupabaseService.instance.getActivePickupForOfficer(officerId);
      }
      active ??= list.cast<PickupReqModel?>().firstWhere(
        (r) =>
            r != null &&
            (r.statusLabel == 'Diproses' || r.status == 'in_progress') &&
            (r.idPetugas == officerId || (officerId > 0 && r.idPetugas == null && r.idUsers != officerId)),
        orElse: () => null,
      );

      if (mounted) {
        setState(() {
          _reports = list;
          _openTasks = openList;
          _activeTask = active;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _claimTask(PickupReqModel task) async {
    final user = SupabaseService.instance.currentUser;
    if (user == null || user.idUsers == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sesi login petugas tidak valid.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    if (_activeTask != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Anda masih memiliki 1 tugas aktif. Selesaikan tugas tersebut terlebih dahulu.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    setState(() => _claimingPickupId = task.idPickup);

    try {
      final res = await SupabaseService.instance.claimPickupTask(
        task.idPickup!,
        user.idUsers!,
      );

      final success = res['success'] == true;
      final msg = res['message']?.toString() ??
          (success ? 'Tugas berhasil diambil!' : 'Gagal mengambil tugas.');

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            backgroundColor: success ? AppColors.primaryGreen : AppColors.danger,
          ),
        );
      }
      await _loadData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Terjadi kesalahan: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _claimingPickupId = null);
    }
  }

  Future<void> _completeActiveTask() async {
    if (_activeTask == null || _activeTask!.idPickup == null) return;
    final user = SupabaseService.instance.currentUser;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Konfirmasi Selesai', style: TextStyle(fontWeight: FontWeight.bold)),
        content: Text(
          'Apakah pengangkutan sampah untuk "${_activeTask!.category ?? 'Laporan'}" di ${_activeTask!.shortLocation} sudah selesai?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryGreen,
              foregroundColor: Colors.white,
            ),
            child: const Text('Ya, Selesai'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      await SupabaseService.instance.updatePickupStatus(
        _activeTask!.idPickup!,
        'completed',
        idPetugas: user?.idUsers,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Tugas berhasil diselesaikan! Data telah diperbarui.'),
            backgroundColor: AppColors.primaryGreen,
          ),
        );
      }
      await _loadData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menyelesaikan tugas: $e'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = SupabaseService.instance.currentUser;
    final petugasName = user?.nameUsers.isNotEmpty == true
        ? user!.nameUsers
        : 'Petugas';
    final housingName = user?.housing?.nameHouse ?? 'Perumahan';

    final pendingCount = _reports.where((r) => r.statusLabel == 'Baru').length;
    final progressCount = _reports
        .where((r) => r.statusLabel == 'Diproses')
        .length;
    final completedCount = _reports
        .where((r) => r.statusLabel == 'Selesai')
        .length;

    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadData,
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
                // Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Halo, $petugasName',
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Operasional Pengangkutan $housingName',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ResikAvatarBadge(
                      onTap: () => widget.onNavigateTab?.call(4),
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                // Ringkasan Operasional Banner
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.primaryGreen,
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
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: AppColors.accentMint,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Text(
                                'Sistem Penugasan Mandiri (Open Task)',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const Text(
                            'Prioritas FIFO',
                            style: TextStyle(
                              color: Color(0xFFC7EBD6),
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _buildStatCol(
                            '$pendingCount',
                            'Perlu Diambil',
                            onTap: () => widget.onNavigateTab?.call(1, filter: 'Baru'),
                          ),
                          Container(
                            width: 1,
                            height: 32,
                            color: Colors.white.withValues(alpha: 0.2),
                          ),
                          _buildStatCol(
                            '$progressCount',
                            'Sedang Proses',
                            onTap: () => widget.onNavigateTab?.call(1, filter: 'Diproses'),
                          ),
                          Container(
                            width: 1,
                            height: 32,
                            color: Colors.white.withValues(alpha: 0.2),
                          ),
                          _buildStatCol(
                            '$completedCount',
                            'Selesai',
                            onTap: () => widget.onNavigateTab?.call(1, filter: 'Selesai'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 22),

                // Tombol Aksi Cepat
                Row(
                  children: [
                    Expanded(
                      child: _buildQuickActionCard(
                        icon: Icons.assignment_outlined,
                        label: 'Laporan Masuk',
                        onTap: () => widget.onNavigateTab?.call(1),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildQuickActionCard(
                        icon: Icons.calendar_month_outlined,
                        label: 'Jadwal & Riwayat',
                        onTap: () => widget.onNavigateTab?.call(2),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildQuickActionCard(
                        icon: Icons.scale_outlined,
                        label: 'Input Sampah',
                        onTap: () => widget.onNavigateTab?.call(3),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 24),

                // ==========================================
                // SECTION 1: TUGAS SEDANG DIKERJAKAN (AKTIF)
                // ==========================================
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Tugas Aktif Saya',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (_activeTask != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppColors.badgeDiprosesBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          '1 Tugas Berjalan',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.badgeDiprosesText,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),

                if (_isLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: CircularProgressIndicator(color: AppColors.primaryGreen)),
                  )
                else if (_activeTask != null)
                  _buildActiveTaskCard(_activeTask!)
                else
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.cardSubtle,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.check_circle_outline, color: AppColors.primaryGreen, size: 24),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Tidak ada tugas aktif',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Pilih dan ambil salah satu tugas di bawah untuk memulai pekerjaan.',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                const SizedBox(height: 24),

                // ==========================================
                // SECTION 2: TUGAS TERSEDIA (OPEN TASK - FIFO)
                // ==========================================
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'Tugas Tersedia (Open Task)',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE8F5E9),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFA5D6A7)),
                          ),
                          child: const Text(
                            'FIFO: Terlama Dulu',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF2E7D32),
                            ),
                          ),
                        ),
                      ],
                    ),
                    InkWell(
                      onTap: () => widget.onNavigateTab?.call(1, filter: 'Baru'),
                      child: const Text(
                        'Lihat semua',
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
                else if (_openTasks.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Center(
                      child: Text(
                        'Tidak ada tugas baru yang tersedia untuk diambil saat ini.',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  )
                else
                  ..._openTasks.take(4).toList().asMap().entries.map((entry) {
                    final index = entry.key;
                    final task = entry.value;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10.0),
                      child: _buildOpenTaskCard(task, priorityIndex: index + 1),
                    );
                  }),

                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActiveTaskCard(PickupReqModel task) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primaryGreen, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: AppColors.primaryGreen.withValues(alpha: 0.1),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.badgeDiprosesBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.delivery_dining_rounded, color: AppColors.badgeDiprosesText, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        task.category ?? 'Laporan Sampah',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        task.tanggalPickup ?? 'Baru saja',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.badgeDiprosesBg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'Sedang Dikerjakan',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.badgeDiprosesText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.cardSubtle,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                const Icon(Icons.location_on_outlined, size: 16, color: AppColors.textSecondary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    task.description,
                    style: const TextStyle(fontSize: 12, color: AppColors.textPrimary),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => ResikDetailLaporanScreen(
                          reportData: {
                            'id': task.idPickup,
                            'title': task.category ?? 'Laporan Sampah',
                            'location': task.shortLocation,
                            'time': task.tanggalPickup ?? 'Baru saja',
                            'desc': task.description,
                            'status': task.status,
                            'photo': task.photo,
                          },
                          role: 'petugas',
                        ),
                      ),
                    ).then((_) => _loadData());
                  },
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  child: const Text(
                    'Lihat Detail',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _completeActiveTask,
                  icon: const Icon(Icons.check_circle_rounded, size: 16),
                  label: const Text('Selesaikan Tugas', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOpenTaskCard(PickupReqModel task, {required int priorityIndex}) {
    final isClaimingThis = _claimingPickupId == task.idPickup;
    final hasActive = _activeTask != null;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: priorityIndex == 1 ? AppColors.primaryGreen : AppColors.cardSubtle,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Text(
                    '#$priorityIndex',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: priorityIndex == 1 ? Colors.white : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  task.category ?? 'Pengaduan Sampah',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Text(
                task.tanggalPickup ?? 'Baru saja',
                style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            task.description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              InkWell(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => ResikDetailLaporanScreen(
                        reportData: {
                          'id': task.idPickup,
                          'title': task.category ?? 'Laporan Sampah',
                          'location': task.shortLocation,
                          'time': task.tanggalPickup ?? 'Baru saja',
                          'desc': task.description,
                          'status': task.status,
                          'photo': task.photo,
                        },
                        role: 'petugas',
                      ),
                    ),
                  ).then((_) => _loadData());
                },
                child: const Text(
                  'Lihat Detail >',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primaryGreen,
                  ),
                ),
              ),
              ElevatedButton(
                onPressed: (hasActive || isClaimingThis)
                    ? () {
                        if (hasActive) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Anda masih memiliki 1 tugas aktif. Selesaikan terlebih dahulu sebelum mengambil tugas baru.'),
                              backgroundColor: AppColors.warning,
                            ),
                          );
                        }
                      }
                    : () => _claimTask(task),
                style: ElevatedButton.styleFrom(
                  backgroundColor: hasActive ? Colors.grey.shade400 : AppColors.primaryGreen,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  elevation: 0,
                ),
                child: isClaimingThis
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Text(
                        hasActive ? 'Tugas Terkunci' : 'Ambil Tugas',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
              ),
            ],
          ),
        ],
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

  Widget _buildQuickActionCard({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        height: 84,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: AppColors.primaryGreen, size: 24),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
