import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Modal dialog modern untuk menampilkan Peraturan & Kebijakan Layanan RESIK
/// yang wajib disetujui warga sebelum menyelesaikan pendaftaran akun.
class ResikPolicyDialog extends StatefulWidget {
  final bool initialAgreed;

  const ResikPolicyDialog({super.key, this.initialAgreed = false});

  static Future<bool?> show(BuildContext context, {bool initialAgreed = false}) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ResikPolicyDialog(initialAgreed: initialAgreed),
    );
  }

  @override
  State<ResikPolicyDialog> createState() => _ResikPolicyDialogState();
}

class _ResikPolicyDialogState extends State<ResikPolicyDialog> {
  late bool _isAgreed;

  @override
  void initState() {
    super.initState();
    _isAgreed = widget.initialAgreed;
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 620),
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.primaryGreen.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.gavel_rounded,
                    color: AppColors.primaryGreen,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [
                      Text(
                        'Peraturan & Kebijakan',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Ketentuan Layanan Aplikasi RESIK',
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

            const SizedBox(height: 16),
            const Divider(height: 1, color: AppColors.border),
            const SizedBox(height: 14),

            // Scrollable Policy Content
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildPolicySection(
                      icon: Icons.delete_sweep_outlined,
                      title: '1. Pengelolaan & Pemilahan Sampah',
                      content:
                          'Warga berkewajiban memilah sampah rumah tangga menjadi sampah organik dan anorganik sebelum jadwal pengangkutan tiba. Sampah wajib ditaruh di tempat yang mudah dijangkau petugas.',
                    ),
                    const SizedBox(height: 14),
                    _buildPolicySection(
                      icon: Icons.payments_outlined,
                      title: '2. Kewajiban Iuran Kebersihan',
                      content:
                          'Warga wajib melunasi iuran kebersihan bulanan secara tertib sesuai nominal yang telah ditentukan oleh pengurus RT/RW perumahan demi kelancaran operasional pengangkutan sampah.',
                    ),
                    const SizedBox(height: 14),
                    _buildPolicySection(
                      icon: Icons.add_photo_alternate_outlined,
                      title: '3. Ketentuan Pelaporan Sampah',
                      content:
                          'Laporan permintaan penjemputan sampah khusus harus menyertakan foto asli lokasi tumpukan sampah dan alamat yang akurat. Dilarang keras mengirimkan laporan palsu atau fiktif.',
                    ),
                    const SizedBox(height: 14),
                    _buildPolicySection(
                      icon: Icons.verified_user_outlined,
                      title: '4. Aturan Layanan & Ketertiban',
                      content:
                          'Petugas berhak menolak pengangkutan sampah bahan berbahaya (B3). Administrator berhak menonaktifkan akun warga yang melanggar norma lingkungan atau tata tertib perumahan.',
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 14),
            const Divider(height: 1, color: AppColors.border),
            const SizedBox(height: 12),

            // Checkbox Agreement
            InkWell(
              onTap: () {
                setState(() => _isAgreed = !_isAgreed);
              },
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 24,
                      height: 24,
                      child: Checkbox(
                        value: _isAgreed,
                        onChanged: (val) {
                          setState(() => _isAgreed = val ?? false);
                        },
                        activeColor: AppColors.primaryGreen,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Saya telah membaca dan menyetujui seluruh peraturan yang berlaku.',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // Action Buttons
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      side: const BorderSide(color: AppColors.border),
                    ),
                    child: const Text(
                      'Batal',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: _isAgreed
                        ? () => Navigator.of(context).pop(true)
                        : null,
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      backgroundColor: AppColors.primaryGreen,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppColors.border,
                      disabledForegroundColor: AppColors.textMuted,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      elevation: 0,
                    ),
                    child: const Text(
                      'Setujui & Lanjutkan',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPolicySection({
    required IconData icon,
    required String title,
    required String content,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FBFA),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppColors.primaryGreen),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            content,
            style: const TextStyle(
              fontSize: 11.5,
              height: 1.45,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
