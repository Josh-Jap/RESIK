import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../widgets/resik_avatar_badge.dart';
import '../widgets/resik_image_picker_dialog.dart';
import '../../backend/backend.dart';

class WargaBuatLaporanScreen extends StatefulWidget {
  const WargaBuatLaporanScreen({super.key});

  @override
  State<WargaBuatLaporanScreen> createState() => _WargaBuatLaporanScreenState();
}

class _WargaBuatLaporanScreenState extends State<WargaBuatLaporanScreen> {
  final _locationController = TextEditingController();
  final _descController = TextEditingController();
  bool _hasPhoto = false;
  String? _photoName;
  String? _photoSource; // 'Kamera' atau 'Galeri'
  String? _photoSize;
  String? _photoPath;
  Uint8List? _photoBytes;
  bool _isUploading = false;

  @override
  void dispose() {
    _locationController.dispose();
    _descController.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    final location = _locationController.text.trim();
    final desc = _descController.text.trim();

    if (location.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lokasi / Tempat tidak boleh kosong')),
      );
      return;
    }

    if (desc.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Deskripsi masalah tidak boleh kosong')),
      );
      return;
    }

    setState(() => _isUploading = true);

    try {
      final user = await SupabaseService.instance.ensureCurrentUserSynced();
      final idUsers = user?.idUsers;
      if (idUsers == null || idUsers <= 0) {
        if (mounted) {
          setState(() => _isUploading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Sesi akun tidak valid. Silakan keluar dan masuk kembali sebelum mengirim laporan.',
              ),
              backgroundColor: AppColors.danger,
            ),
          );
        }
        return;
      }

      String? photoUrl;
      if (_hasPhoto && _photoName != null) {
        photoUrl = await SupabaseService.instance.uploadLaporanPhoto(
          filePath: _photoPath,
          fileBytes: _photoBytes,
          fileName: _photoName!,
        );
        // Jika upload storage belum aktif/offline, simpan nama file sebagai fallback aman (bukan URL blob lokal browser)
        if (photoUrl == null) {
          final isBlob = _photoPath != null && _photoPath!.startsWith('blob:');
          final localFallback = (!isBlob && _photoPath != null && _photoPath!.length <= 500)
              ? _photoPath
              : _photoName;
          photoUrl = localFallback;
        }
      }

      await SupabaseService.instance.createPickupRequest(
        PickupReqModel(
          description: '$location - $desc',
          idUsers: idUsers,
          category: 'Laporan Warga',
          status: 'pending',
          photo: photoUrl,
          pickupDate: DateTime.now(),
          user: user,
        ),
      );

      if (mounted) {
        setState(() => _isUploading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Laporan Anda berhasil dikirim ke Petugas Pengangkut!'),
            backgroundColor: AppColors.primaryGreen,
          ),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isUploading = false);
        final msg = e.toString().replaceFirst('Exception: ', '');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal mengirim laporan: $msg'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg, // #F5F3EA
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      InkWell(
                        onTap: () => Navigator.of(context).pop(),
                        borderRadius: BorderRadius.circular(20),
                        child: const Padding(
                          padding: EdgeInsets.all(4.0),
                          child: Icon(
                            Icons.arrow_back_rounded,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [
                          Text(
                            'Buat Laporan',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary, // #252A27
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Sampaikan masalah kebersihan di lingkungan Anda.',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textSecondary, // #7FA68C
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const ResikAvatarBadge(size: 36),
                ],
              ),

              const SizedBox(height: 18),

              // Green Alert Banner
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFE2EFE9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFC7E2D6)),
                ),
                child: Row(
                  children: const [
                    Icon(
                      Icons.assignment_turned_in_outlined,
                      color: AppColors.primaryGreen,
                      size: 20,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Detail yang jelas membantu petugas menangani laporan lebih cepat.',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.primaryGreen,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // Field: Lokasi / Tempat Kejadian
              const Text(
                'Tempat / Lokasi',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _locationController,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: AppColors.cardBg,
                  hintText: 'Contoh: Depan Blok C No. 12 / Taman Utama',
                  hintStyle: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textMuted,
                  ),
                  prefixIcon: const Icon(
                    Icons.location_on_outlined,
                    color: AppColors.textSecondary,
                    size: 20,
                  ),
                  suffixIcon: IconButton(
                    icon: const Icon(
                      Icons.cancel_outlined,
                      size: 18,
                      color: AppColors.textMuted,
                    ),
                    onPressed: () => _locationController.clear(),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: AppColors.primaryGreen,
                      width: 1.5,
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // Field: Deskripsi
              const Text(
                'Deskripsi',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _descController,
                maxLines: 3,
                decoration: InputDecoration(
                  filled: true,
                  fillColor: AppColors.cardBg,
                  hintText: 'Tuliskan deskripsi lengkap masalah...',
                  hintStyle: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textMuted,
                  ),
                  contentPadding: const EdgeInsets.all(14),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: AppColors.primaryGreen,
                      width: 1.5,
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // Field: Unggah foto
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: const [
                  Text(
                    'Unggah foto',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    'Maks. 5 MB',
                    style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              GestureDetector(
                onTap: () async {
                  final result = await ResikImagePickerDialog.show(
                    context,
                    hasExistingPhoto: _hasPhoto,
                  );
                  if (result == null) return;
                  if (result.source == 'HAPUS' || result.isDeleted) {
                    setState(() {
                      _hasPhoto = false;
                      _photoName = null;
                      _photoSource = null;
                      _photoSize = null;
                      _photoPath = null;
                      _photoBytes = null;
                    });
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Foto berhasil dihapus')),
                    );
                  } else {
                    setState(() {
                      _hasPhoto = true;
                      _photoName = result.fileName;
                      _photoSource = result.source;
                      _photoSize = result.fileSize;
                      _photoPath = result.filePath;
                      _photoBytes = result.fileBytes;
                    });
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: AppColors.primaryGreen,
                        content: Text(
                          'Foto berhasil dipilih dari ${result.source}: ${result.fileName}',
                        ),
                      ),
                    );
                  }
                },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.cardBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _hasPhoto
                          ? AppColors.primaryGreen
                          : AppColors.border,
                      width: _hasPhoto ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: _hasPhoto
                              ? AppColors.primaryGreen.withValues(alpha: 0.1)
                              : AppColors.cardSubtle,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          _hasPhoto
                              ? (_photoSource == 'Kamera'
                                    ? Icons.camera_alt_rounded
                                    : Icons.photo_library_rounded)
                              : Icons.add_a_photo_outlined,
                          color: _hasPhoto
                              ? AppColors.primaryGreen
                              : AppColors.textSecondary,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _hasPhoto
                                  ? '[$_photoSource] $_photoName'
                                  : 'Ambil foto kamera atau pilih galeri',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: _hasPhoto
                                    ? AppColors.primaryGreen
                                    : AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _hasPhoto
                                  ? 'Ukuran: $_photoSize · Siap dilampirkan (Ketuk untuk ganti)'
                                  : 'JPG atau PNG (Maks. 5 MB)',
                              style: TextStyle(
                                fontSize: 11,
                                color: _hasPhoto
                                    ? AppColors.textSecondary
                                    : AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_hasPhoto)
                        const Icon(
                          Icons.check_circle_rounded,
                          color: AppColors.primaryGreen,
                          size: 22,
                        )
                      else
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: AppColors.textMuted,
                          size: 20,
                        ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 24),

              // Button: Kirim Laporan
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: _isUploading ? null : _handleSubmit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryGreen, // #245C4A
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _isUploading
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: const [
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Mengunggah Foto & Laporan...',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                            ),
                          ],
                        )
                      : const Text(
                          'Kirim Laporan',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),

              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}
