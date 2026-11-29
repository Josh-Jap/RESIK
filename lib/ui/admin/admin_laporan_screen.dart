import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../../backend/backend.dart';
import '../widgets/resik_avatar_badge.dart';
import '../widgets/resik_detail_laporan_screen.dart';
import '../widgets/resik_pagination_bar.dart';
import 'admin_buat_laporan_screen.dart';

class AdminLaporanScreen extends StatefulWidget {
  final Function(int)? onNavigateTab;
  final String? initialFilter;

  const AdminLaporanScreen({
    super.key,
    this.onNavigateTab,
    this.initialFilter,
  });

  @override
  State<AdminLaporanScreen> createState() => AdminLaporanScreenState();
}

class AdminLaporanScreenState extends State<AdminLaporanScreen> {
  final SupabaseService _supabaseService = SupabaseService();
  final TextEditingController _searchController = TextEditingController();

  String _selectedFilter = 'Semua';
  String _searchQuery = '';
  String _sortOption = 'Terbaru'; // 'Terbaru', 'Terlama', 'Status'
  int _currentPage = 1;
  int _pageSize = 10;

  void setFilter(String filter) {
    setState(() {
      _selectedFilter = filter;
      _currentPage = 1;
    });
  }

  final List<Map<String, dynamic>> _reports = [];

  @override
  void initState() {
    super.initState();
    if (widget.initialFilter != null) {
      _selectedFilter = widget.initialFilter!;
    }
    _supabaseService.pickupVersion.addListener(_onPickupChanged);
    _fetchSupabaseReports();
  }

  void _onPickupChanged() {
    if (mounted) _fetchSupabaseReports();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _supabaseService.pickupVersion.removeListener(_onPickupChanged);
    super.dispose();
  }

  Future<void> refreshReports() => _fetchSupabaseReports();

  @override
  void didUpdateWidget(covariant AdminLaporanScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialFilter != null &&
        widget.initialFilter != oldWidget.initialFilter) {
      setState(() {
        _selectedFilter = widget.initialFilter!;
        _currentPage = 1;
      });
    }
  }

  Future<void> _fetchSupabaseReports() async {
    try {
      final remoteList = await _supabaseService.getAllPickupRequests();
      if (mounted) {
        setState(() {
          _reports.clear();
          for (final item in remoteList) {
            final statusLabel = _mapDbStatusToLabel(item.status);
            final reporter = item.user?.nameUsers ?? 'Warga Griya Asri';
            _reports.add({
              'id': item.idPickup,
              'title': item.category ?? 'Pengaduan Sampah',
              'location': item.shortLocation,
              'reporter': reporter,
              'time': item.tanggalPickup ?? 'Baru saja',
              'pickupDate': item.pickupDate,
              'status': item.status ?? 'pending',
              'statusLabel': statusLabel,
              'photo': item.photo,
              'icon': statusLabel == 'Selesai'
                  ? Icons.eco_outlined
                  : Icons.delete_outline_rounded,
              'desc': item.description,
            });
          }
        });
      }
    } catch (e) {
      debugPrint('Error fetching reports: $e');
    }
  }

  String _mapDbStatusToLabel(String? status) {
    if (status == null) return 'Baru';
    switch (status.toLowerCase()) {
      case 'in_progress':
      case 'diproses':
        return 'Diproses';
      case 'completed':
      case 'selesai':
        return 'Selesai';
      default:
        return 'Baru';
    }
  }

  int _statusOrder(String statusLabel) {
    switch (statusLabel) {
      case 'Baru':
        return 0;
      case 'Diproses':
        return 1;
      case 'Selesai':
        return 2;
      default:
        return 3;
    }
  }

  List<Map<String, dynamic>> get _processedReports {
    final query = _searchQuery.trim().toLowerCase();

    final list = _reports.where((r) {
      if (_selectedFilter != 'Semua' && r['statusLabel'] != _selectedFilter) {
        return false;
      }
      if (query.isEmpty) return true;

      final idStr = (r['id']?.toString() ?? '').toLowerCase();
      final titleStr = (r['title']?.toString() ?? '').toLowerCase();
      final locStr = (r['location']?.toString() ?? '').toLowerCase();
      final descStr = (r['desc']?.toString() ?? '').toLowerCase();
      final statusStr = (r['statusLabel']?.toString() ?? '').toLowerCase();

      return idStr.contains(query) ||
          '#$idStr'.contains(query) ||
          titleStr.contains(query) ||
          locStr.contains(query) ||
          descStr.contains(query) ||
          statusStr.contains(query);
    }).toList();

    list.sort((a, b) {
      final dateA = (a['pickupDate'] as DateTime?) ?? DateTime.fromMillisecondsSinceEpoch(0);
      final dateB = (b['pickupDate'] as DateTime?) ?? DateTime.fromMillisecondsSinceEpoch(0);
      final idA = (a['id'] as int?) ?? 0;
      final idB = (b['id'] as int?) ?? 0;

      if (_sortOption == 'Terlama') {
        final cmp = dateA.compareTo(dateB);
        return cmp != 0 ? cmp : idA.compareTo(idB);
      } else if (_sortOption == 'Status') {
        final cmp = _statusOrder(a['statusLabel'] ?? '')
            .compareTo(_statusOrder(b['statusLabel'] ?? ''));
        return cmp != 0 ? cmp : dateB.compareTo(dateA);
      } else {
        // Default: Terbaru
        final cmp = dateB.compareTo(dateA);
        return cmp != 0 ? cmp : idB.compareTo(idA);
      }
    });

    return list;
  }

  void _showReportDetailModal(Map<String, dynamic> item) {
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (context) =>
                ResikDetailLaporanScreen(reportData: item, role: 'admin'),
          ),
        )
        .then((_) => _fetchSupabaseReports());
  }

  @override
  Widget build(BuildContext context) {
    final processed = _processedReports;
    final totalItems = processed.length;
    final totalPages = totalItems == 0 ? 1 : (totalItems / _pageSize).ceil();
    final safePage = _currentPage.clamp(1, totalPages);
    final start = totalItems == 0 ? 0 : (safePage - 1) * _pageSize;
    final end = totalItems == 0
        ? 0
        : (start + _pageSize > totalItems ? totalItems : start + _pageSize);
    final pagedItems = processed.sublist(start, end);

    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      floatingActionButton: FloatingActionButton(
        heroTag: 'fab_laporan_admin',
        onPressed: () async {
          final res = await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (context) => const AdminBuatLaporanScreen(),
            ),
          );
          if (res == true) {
            _fetchSupabaseReports();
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
            // Top Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [
                      Text(
                        'Laporan Warga',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      SizedBox(height: 3),
                      Text(
                        'Pantau dan kelola pengaduan kebersihan.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  ResikAvatarBadge(onTap: () => widget.onNavigateTab?.call(5)),
                ],
              ),
            ),

            // Search & Sort Controls (SSP)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: TextField(
                        controller: _searchController,
                        onChanged: (val) {
                          setState(() {
                            _searchQuery = val;
                            _currentPage = 1;
                          });
                        },
                        style: const TextStyle(fontSize: 12.5),
                        decoration: InputDecoration(
                          hintText: 'Cari ID, nama warga, lokasi, status...',
                          hintStyle: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 18,
                            color: AppColors.textSecondary,
                          ),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close_rounded, size: 16),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() {
                                      _searchQuery = '';
                                      _currentPage = 1;
                                    });
                                  },
                                )
                              : null,
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _sortOption,
                        icon: const Icon(
                          Icons.sort_rounded,
                          size: 18,
                          color: AppColors.primaryGreen,
                        ),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                        items: const [
                          DropdownMenuItem(value: 'Terbaru', child: Text('Terbaru')),
                          DropdownMenuItem(value: 'Terlama', child: Text('Terlama')),
                          DropdownMenuItem(value: 'Status', child: Text('Status')),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _sortOption = val;
                              _currentPage = 1;
                            });
                          }
                        },
                      ),
                    ),
                  ),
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

            // List of Reports + Pagination Footer
            Expanded(
              child: RefreshIndicator(
                onRefresh: _fetchSupabaseReports,
                color: AppColors.primaryGreen,
                child: pagedItems.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          const SizedBox(height: 80),
                          Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.assignment_turned_in_outlined,
                                  size: 48,
                                  color: AppColors.textMuted,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  _searchQuery.isNotEmpty
                                      ? 'Tidak ada laporan cocok dengan "$_searchQuery"'
                                      : 'Tidak ada laporan status "$_selectedFilter"',
                                  style: const TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(20, 6, 20, 90),
                        itemCount: pagedItems.length + 1,
                        separatorBuilder: (context, index) =>
                            const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          if (index == pagedItems.length) {
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: ResikPaginationBar(
                                currentPage: safePage,
                                totalItems: totalItems,
                                pageSize: _pageSize,
                                onPageChanged: (page) {
                                  setState(() => _currentPage = page);
                                },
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
                            onTap: () => _showReportDetailModal(item),
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: AppColors.border),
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
                                          '#${item['id'] ?? '-'} · ${item['title']}',
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.textPrimary,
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
                                  _buildStatusBadge(
                                    item['statusLabel'] ?? 'Baru',
                                  ),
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
        onTap: () {
          setState(() {
            _selectedFilter = label;
            _currentPage = 1;
          });
        },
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
