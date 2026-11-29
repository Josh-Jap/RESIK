import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../widgets/resik_avatar_badge.dart';
import '../widgets/resik_detail_laporan_screen.dart';
import '../widgets/resik_pagination_bar.dart';
import '../../backend/backend.dart';
import 'warga_buat_laporan_screen.dart';

class WargaLaporanScreen extends StatefulWidget {
  final Function(int)? onNavigateTab;
  final String? initialFilter;

  const WargaLaporanScreen({
    super.key,
    this.onNavigateTab,
    this.initialFilter,
  });

  @override
  State<WargaLaporanScreen> createState() => WargaLaporanScreenState();
}

class WargaLaporanScreenState extends State<WargaLaporanScreen> {
  String _selectedFilter = 'Semua';

  void setFilter(String filter) {
    setState(() {
      _selectedFilter = filter;
      _currentPage = 1;
    });
  }

  List<Map<String, dynamic>> _reports = [];
  bool _isLoading = true;
  int _pageSize = 10;
  int _currentPage = 1;

  @override
  void initState() {
    super.initState();
    if (widget.initialFilter != null) {
      _selectedFilter = widget.initialFilter!;
    }
    SupabaseService.instance.pickupVersion.addListener(_onPickupChanged);
    _loadReports();
  }

  void _onPickupChanged() {
    if (mounted) _loadReports();
  }

  @override
  void dispose() {
    SupabaseService.instance.pickupVersion.removeListener(_onPickupChanged);
    super.dispose();
  }

  Future<void> refreshReports() => _loadReports();

  @override
  void didUpdateWidget(covariant WargaLaporanScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialFilter != null && widget.initialFilter != oldWidget.initialFilter) {
      setState(() {
        _selectedFilter = widget.initialFilter!;
      });
    }
  }

  Future<void> _loadReports() async {
    setState(() => _isLoading = true);
    try {
      final user = await SupabaseService.instance.ensureCurrentUserSynced();
      final userId = user?.idUsers;

      List<PickupReqModel> reqs = [];
      if (userId != null && userId > 0) {
        reqs = await SupabaseService.instance.getPickupRequestsByUserId(userId);
      }

      if (mounted) {
        setState(() {
          _reports = reqs.map((r) {
            final isSelesai = r.statusLabel == 'Selesai';
            return {
              'id': r.idPickup,
              'title': r.tipePickup ?? 'Laporan',
              'location': r.shortLocation,
              'desc': r.description,
              'time': r.tanggalPickup ?? '-',
              'status': r.status ?? 'pending',
              'statusLabel': r.statusLabel,
              'photo': r.photo,
              'icon': isSelesai
                  ? Icons.eco_outlined
                  : Icons.delete_outline_rounded,
            };
          }).toList();
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  List<Map<String, dynamic>> get _filtered {
    if (_selectedFilter == 'Semua') return _reports;
    return _reports.where((r) => r['statusLabel'] == _selectedFilter).toList();
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    final totalItems = list.length;
    final totalPages = totalItems == 0 ? 1 : (totalItems / _pageSize).ceil();
    final safePage = _currentPage.clamp(1, totalPages);
    final start = totalItems == 0 ? 0 : (safePage - 1) * _pageSize;
    final end = totalItems == 0 ? 0 : (start + _pageSize > totalItems ? totalItems : start + _pageSize);
    final pagedItems = list.sublist(start, end);

    return Scaffold(
      backgroundColor: AppColors.scaffoldBg, // #F5F3EA
      floatingActionButton: FloatingActionButton(
        heroTag: 'fab_laporan_warga',
        onPressed: () async {
          final created = await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (context) => const WargaBuatLaporanScreen(),
            ),
          );
          if (created == true || mounted) {
            await _loadReports();
          }
        },
        backgroundColor: AppColors.primaryGreen,
        elevation: 3,
        shape: const CircleBorder(),
        child: const Icon(Icons.add, color: Colors.white, size: 28),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          'Laporan Saya',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary, // #252A27
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Pantau tindak lanjut pengaduan yang Anda sampaikan.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary, // #7FA68C
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  ResikAvatarBadge(onTap: () => widget.onNavigateTab?.call(4)),
                ],
              ),
            ),

            // Filter Tabs (Semua, Baru, Diproses, Selesai)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(
                children: [
                  _buildFilterTab('Semua'),
                  const SizedBox(width: 8),
                  _buildFilterTab('Baru'),
                  const SizedBox(width: 8),
                  _buildFilterTab('Diproses'),
                  const SizedBox(width: 8),
                  _buildFilterTab('Selesai'),
                ],
              ),
            ),

            const SizedBox(height: 6),

            // List of Reports
            Expanded(
              child: RefreshIndicator(
                onRefresh: _loadReports,
                color: AppColors.primaryGreen,
                child: _isLoading
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: AppColors.primaryGreen,
                        ),
                      )
                    : list.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          SizedBox(
                            height: MediaQuery.of(context).size.height * 0.2,
                          ),
                          Center(
                            child: Text(
                              'Tidak ada laporan status "$_selectedFilter"',
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 80),
                        itemCount: pagedItems.length + (totalItems > 0 ? 1 : 0),
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          if (index == pagedItems.length) {
                            return Padding(
                              padding: const EdgeInsets.only(top: 8, bottom: 20),
                              child: ResikPaginationBar(
                                currentPage: safePage,
                                totalItems: totalItems,
                                pageSize: _pageSize,
                                pageSizeOptions: const [10, 25, 50],
                                onPageChanged: (page) => setState(() => _currentPage = page),
                                onPageSizeChanged: (size) {
                                  setState(() {
                                    _pageSize = size;
                                    _currentPage = 1;
                                  });
                                },
                              ),
                            );
                          }
                          final item = pagedItems[index];
                          return InkWell(
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (context) => ResikDetailLaporanScreen(
                                    reportData: item,
                                    role: 'warga',
                                  ),
                                ),
                              ).then((_) => _loadReports());
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.cardBg, // #FFFFFF
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: AppColors.border,
                                ), // #D9DDD7
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: AppColors.cardSubtle,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(
                                      item['icon'] as IconData,
                                      color: AppColors.primaryGreen,
                                      size: 22,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item['title'],
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color:
                                                AppColors.textPrimary, // #252A27
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${item['location']} · ${item['time']}',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  _buildStatusBadge(item['statusLabel'] ?? item['status']),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterTab(String label) {
    final isSelected = _selectedFilter == label;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _selectedFilter = label),
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primaryGreen : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected ? AppColors.primaryGreen : AppColors.border,
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              color: isSelected ? Colors.white : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusBadge(String status) {
    Color bg;
    Color text;

    switch (status) {
      case 'Baru':
        bg = AppColors.badgeBaruBg;
        text = AppColors.badgeBaruText;
        break;
      case 'Diproses':
        bg = AppColors.badgeDiprosesBg;
        text = AppColors.badgeDiprosesText;
        break;
      case 'Selesai':
        bg = AppColors.badgeSelesaiBg;
        text = AppColors.badgeSelesaiText;
        break;
      default:
        bg = AppColors.cardSubtle;
        text = AppColors.textSecondary;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        status,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: text,
        ),
      ),
    );
  }
}
