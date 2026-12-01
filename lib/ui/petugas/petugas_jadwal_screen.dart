import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../../backend/backend.dart';
import '../widgets/resik_avatar_badge.dart';
import 'dart:typed_data';
import '../widgets/resik_week_date_selector.dart';
import '../widgets/resik_image_picker_dialog.dart';

class PetugasJadwalScreen extends StatefulWidget {
  final Function(int)? onNavigateTab;

  const PetugasJadwalScreen({super.key, this.onNavigateTab});

  @override
  State<PetugasJadwalScreen> createState() => PetugasJadwalScreenState();
}

class PetugasJadwalScreenState extends State<PetugasJadwalScreen> {
  DateTime _selectedDate = DateTime.now();
  List<ScheduleModel> _schedules = [];
  bool _isLoading = true;

  static const List<String> _dayNamesFull = [
    'Minggu',
    'Senin',
    'Selasa',
    'Rabu',
    'Kamis',
    'Jumat',
    'Sabtu',
  ];

  @override
  void initState() {
    super.initState();
    SupabaseService.instance.scheduleVersion.addListener(_onScheduleChanged);
    _loadSchedules();
  }

  void _onScheduleChanged() {
    if (mounted) _loadSchedules();
  }

  @override
  void dispose() {
    SupabaseService.instance.scheduleVersion.removeListener(_onScheduleChanged);
    super.dispose();
  }

  Future<void> refreshSchedules() => _loadSchedules();

  Future<void> _loadSchedules() async {
    setState(() => _isLoading = true);
    try {
      await SupabaseService.instance.ensureCurrentUserSynced();
      final list = await SupabaseService.instance.getAllSchedules();
      if (mounted) {
        setState(() {
          _schedules = list;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  bool _isCompletedStatus(String status) {
    return ScheduleModel.isCompletedStatus(status);
  }

  bool _matchesLoggedInPetugas(ScheduleModel s) {
    final currentUser = SupabaseService.instance.currentUser;
    if (s.idUsers != null &&
        s.idUsers! > 0 &&
        currentUser?.idUsers != null &&
        currentUser!.idUsers! > 0) {
      return s.idUsers == currentUser.idUsers;
    }

    final officer = s.officer?.trim() ?? '';
    if (officer.isEmpty ||
        officer.toLowerCase() == 'pilih petugas pengangkutan' ||
        officer.toLowerCase() == 'semua petugas') {
      return true;
    }
    final currentName = currentUser?.nameUsers.trim().toLowerCase() ?? '';
    if (currentName.isEmpty) return true;
    return officer.toLowerCase() == currentName ||
        officer.toLowerCase().contains(currentName) ||
        currentName.contains(officer.toLowerCase());
  }

  List<ScheduleModel> get _filteredSchedules {
    return _schedules.where((s) {
      if (!_matchesLoggedInPetugas(s)) return false;
      return ScheduleModel.matchesDate(s, _selectedDate);
    }).toList();
  }

  void _showTimbangSampahDialog(ScheduleModel schedule) {
    final organikController = TextEditingController();
    final nonOrganikController = TextEditingController();
    final notesController = TextEditingController();

    bool isSubmitting = false;
    String? proofPhotoPath;
    Uint8List? proofPhotoBytes;
    String? proofPhotoName;
    bool hasProofPhoto = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: const [
            Icon(Icons.scale_rounded, color: AppColors.primaryGreen, size: 24),
            SizedBox(width: 8),
            Text(
              'Input Timbang Sampah',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.cardSubtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Area: ${schedule.area}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Waktu: ${schedule.time} (${schedule.type})',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Berat Sampah Organik (kg)',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: organikController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  hintText: 'Contoh: 35.5',
                  hintStyle: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                  suffixText: 'kg',
                  suffixStyle: const TextStyle(fontWeight: FontWeight.bold),
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Berat Sampah Anorganik (kg)',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: nonOrganikController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  hintText: 'Contoh: 20.0',
                  hintStyle: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                  suffixText: 'kg',
                  suffixStyle: const TextStyle(fontWeight: FontWeight.bold),
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Catatan Armada / Kendala (Opsional)',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: notesController,
                decoration: InputDecoration(
                  hintText: 'Misal: Armada Truk 1 selesai angkut',
                  hintStyle: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Foto Bukti Pengangkutan * (Wajib)',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              InkWell(
                onTap: () async {
                  final res = await ResikImagePickerDialog.show(
                    modalCtx,
                    hasExistingPhoto: hasProofPhoto,
                  );
                  if (res != null) {
                    setModalState(() {
                      if (res.isDeleted) {
                        hasProofPhoto = false;
                        proofPhotoPath = null;
                        proofPhotoBytes = null;
                        proofPhotoName = null;
                      } else {
                        hasProofPhoto = true;
                        proofPhotoPath = res.filePath;
                        proofPhotoBytes = res.fileBytes;
                        proofPhotoName = res.fileName;
                      }
                    });
                  }
                },
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  decoration: BoxDecoration(
                    color: hasProofPhoto ? const Color(0xFFE4F7EC) : Colors.red.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: hasProofPhoto ? AppColors.primaryGreen : Colors.red.shade200,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        hasProofPhoto ? Icons.check_circle_rounded : Icons.add_a_photo_outlined,
                        color: hasProofPhoto ? AppColors.primaryGreen : Colors.red.shade700,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          hasProofPhoto
                              ? 'Foto terpasang: ${proofPhotoName ?? "Bukti"}'
                              : 'Klik untuk unggah foto bukti pengangkutan',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: hasProofPhoto ? AppColors.primaryGreen : Colors.red.shade800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: isSubmitting ? null : () => Navigator.of(ctx).pop(),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: isSubmitting
                ? null
                : () async {
                    final org = double.tryParse(
                          organikController.text.trim().replaceAll(',', '.'),
                        ) ??
                        0.0;
                    final non = double.tryParse(
                          nonOrganikController.text.trim().replaceAll(',', '.'),
                        ) ??
                        0.0;

                    if (org <= 0 && non <= 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Masukkan minimal berat salah satu jenis sampah!',
                          ),
                          backgroundColor: AppColors.danger,
                        ),
                      );
                      return;
                    }

                    if (!hasProofPhoto || proofPhotoName == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Validasi Gagal: Petugas wajib mengunggah foto bukti setelah melakukan pengangkutan sampah!',
                          ),
                          backgroundColor: AppColors.danger,
                        ),
                      );
                      return;
                    }

                    if (schedule.idSchedule == null ||
                        schedule.idSchedule! <= 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Jadwal belum tersinkron ke database Supabase. Silakan muat ulang halaman.',
                          ),
                          backgroundColor: AppColors.danger,
                        ),
                      );
                      return;
                    }

                    setModalState(() => isSubmitting = true);

                    try {
                      String? uploadedProofUrl = await SupabaseService.instance.uploadLaporanPhoto(
                        filePath: proofPhotoPath,
                        fileBytes: proofPhotoBytes,
                        fileName: proofPhotoName!,
                      );
                      if (uploadedProofUrl == null) {
                        final isBlob = proofPhotoPath != null && proofPhotoPath!.startsWith('blob:');
                        uploadedProofUrl = (!isBlob && proofPhotoPath != null && proofPhotoPath!.length <= 500)
                            ? proofPhotoPath
                            : proofPhotoName;
                      }

                      final currentUser = await SupabaseService.instance
                          .ensureCurrentUserSynced();
                      await SupabaseService.instance.recordWasteReport(
                        area: schedule.area,
                        organikKg: org,
                        nonOrganikKg: non,
                        idSchedule: schedule.idSchedule,
                        officerName: currentUser?.nameUsers,
                        notes: notesController.text.trim(),
                        proofPhoto: uploadedProofUrl,
                      );

                      if (ctx.mounted) Navigator.of(ctx).pop();
                      await _loadSchedules();

                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Tugas "${schedule.area}" selesai dan berhasil disimpan!',
                            ),
                            backgroundColor: AppColors.primaryGreen,
                          ),
                        );
                      }
                    } catch (e) {
                      if (ctx.mounted) {
                        setModalState(() => isSubmitting = false);
                      }
                      if (mounted) {
                        final msg = e.toString().replaceFirst('Exception: ', '');
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Gagal menyelesaikan tugas: $msg'),
                            backgroundColor: AppColors.danger,
                          ),
                        );
                      }
                    }
                  },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryGreen,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: isSubmitting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('Simpan & Selesai'),
          ),
        ],
      ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dayLabel = _dayNamesFull[_selectedDate.weekday % 7];
    final displayList = _filteredSchedules;
    final activeSchedules =
        displayList.where((s) => !_isCompletedStatus(s.status)).toList();
    final completedSchedules =
        displayList.where((s) => _isCompletedStatus(s.status)).toList();

    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadSchedules,
          color: AppColors.primaryGreen,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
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
                        children: const [
                          Text(
                            'Jadwal Pengangkutan',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          SizedBox(height: 3),
                          Text(
                            'Jalankan rute armada komplek lalu laporkan hasil timbangan.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    ResikAvatarBadge(
                      onTap: () => widget.onNavigateTab?.call(3),
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                // Settable Week and Date Selector
                ResikWeekDateSelector(
                  selectedDate: _selectedDate,
                  onDateSelected: (newDate) {
                    setState(() {
                      _selectedDate = newDate;
                    });
                  },
                ),

                const SizedBox(height: 18),

                // CARD: Jadwal Pengangkutan Rutin Aktif
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.border),
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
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
                              Text(
                                'Jadwal $dayLabel (${_selectedDate.day}/${_selectedDate.month})',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.cardSubtle,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${activeSchedules.length} Belum Selesai',
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      if (_isLoading)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: AppColors.primaryGreen,
                            ),
                          ),
                        )
                      else if (activeSchedules.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          child: Center(
                            child: Text(
                              completedSchedules.isNotEmpty
                                  ? 'Semua jadwal pada tanggal ini telah diselesaikan!'
                                  : 'Tidak ada jadwal pengangkutan aktif pada tanggal ini.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.primaryGreen,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        )
                      else
                        ...List.generate(activeSchedules.length, (idx) {
                          final item = activeSchedules[idx];
                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: AppColors.cardSubtle,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        item.time,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.primaryGreen,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.badgeBaruBg,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        item.type,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.badgeBaruText,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  item.area,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                if (item.officer != null) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    'Petugas: ${item.officer}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 12),
                                SizedBox(
                                  width: double.infinity,
                                  height: 38,
                                  child: ElevatedButton.icon(
                                    onPressed: () => _showTimbangSampahDialog(item),
                                    icon: const Icon(Icons.scale_rounded, size: 18),
                                    label: const Text(
                                      'Timbang & Selesaikan Jadwal',
                                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primaryGreen,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                    ],
                  ),
                ),

                const SizedBox(height: 22),

                // Section: Riwayat Selesai
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Jadwal Telah Diselesaikan',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      '${completedSchedules.length} Selesai',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primaryGreen,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                if (completedSchedules.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Center(
                      child: Text(
                        'Belum ada jadwal yang diselesaikan pada tanggal ini.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  )
                else
                  ...List.generate(completedSchedules.length, (idx) {
                    final item = completedSchedules[idx];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.check_circle_rounded,
                            color: AppColors.primaryGreen,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.area,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${item.time} · ${item.type}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.badgeSelesaiBg,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'Selesai',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.badgeSelesaiText,
                              ),
                            ),
                          ),
                        ],
                      ),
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
}
