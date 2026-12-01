import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../../backend/backend.dart';
import '../widgets/resik_avatar_badge.dart';
import '../widgets/resik_pagination_bar.dart';

class AdminPaymentScreen extends StatefulWidget {
  final Function(int)? onNavigateTab;
  final String? initialFilter;

  const AdminPaymentScreen({super.key, this.onNavigateTab, this.initialFilter});

  @override
  State<AdminPaymentScreen> createState() => AdminPaymentScreenState();
}

class AdminPaymentScreenState extends State<AdminPaymentScreen> {
  static const List<String> _months = [
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember',
  ];
  late String _selectedMonth = _months[DateTime.now().month - 1];
  late String _selectedYear = DateTime.now().year.toString();
  late List<String> _availableYears = _buildDynamicYears();
  String _selectedStatusFilter = 'Semua';
  final _searchController = TextEditingController();
  String _sortOption = 'Nama A-Z'; // 'Nama A-Z', 'Nama Z-A', 'Status'
  int _currentPage = 1;
  int _pageSize = 10;

  List<String> _buildDynamicYears([List<PaymentModel> payments = const []]) {
    final currentYear = DateTime.now().year;
    final yearSet = <int>{};

    // Rentang dinamis berbasis tahun berjalan (otomatis bergeser tiap tahun)
    for (int y = currentYear - 2; y <= currentYear + 5; y++) {
      yearSet.add(y);
    }

    // Tambahkan seluruh tahun unik yang ada di data pembayaran database
    for (final p in payments) {
      final py = p.year ?? p.paidAt?.year;
      if (py != null && py > 2000) {
        yearSet.add(py);
      }
    }

    final selectedInt = int.tryParse(_selectedYear);
    if (selectedInt != null) {
      yearSet.add(selectedInt);
    }

    final sorted = yearSet.toList()..sort();
    return sorted.map((y) => y.toString()).toList();
  }

  final List<Map<String, dynamic>> _residents = [];
  int _totalIncome = 0;
  int _lunasCount = 0;
  int _belumLunasCount = 0;
  int _tarifIuran = 50000;
  int _totalYearIncome = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initialFilter != null && widget.initialFilter!.isNotEmpty) {
      _selectedStatusFilter = _normalizeFilter(widget.initialFilter!);
    }
    SupabaseService.instance.paymentVersion.addListener(_fetchPaymentData);
    _fetchPaymentData();
  }

  String _normalizeFilter(String f) {
    if (f == 'Belum Bayar' || f == 'Belum Lunas') return 'Belum Lunas';
    if (f == 'Lunas') return 'Lunas';
    return 'Semua';
  }

  void setFilter(String filter) {
    setState(() {
      _selectedStatusFilter = _normalizeFilter(filter);
      _currentPage = 1;
    });
  }

  Future<void> refreshData() => _fetchPaymentData();

  void _showSetTarifDialog() {
    final controller = TextEditingController(text: _tarifIuran.toString());

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: const [
            Icon(Icons.tune_rounded, color: AppColors.primaryGreen, size: 22),
            SizedBox(width: 8),
            Text(
              'Setel Tarif Iuran',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Besaran tarif iuran kebersihan per bulan untuk seluruh warga:',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                prefixText: 'Rp ',
                hintText: 'Contoh: 50000',
                filled: true,
                fillColor: AppColors.cardSubtle,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () async {
              final val = int.tryParse(controller.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 50000;
              await SupabaseService.instance.setIuranTarif(val);
              if (ctx.mounted) Navigator.of(ctx).pop();
              await _fetchPaymentData();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Tarif iuran berhasil diubah ke Rp ${val.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.')} / bulan'),
                    backgroundColor: AppColors.primaryGreen,
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primaryGreen,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
  }

  Future<void> _fetchPaymentData() async {
    try {
      final tarif = await SupabaseService.instance.getIuranTarif();
      final payments = await SupabaseService.instance.getAllPayments();
      final wargaList = await SupabaseService.instance.getUsersByRole('warga');

      final dynamicYears = _buildDynamicYears(payments);
      final selectedYearInt = int.tryParse(_selectedYear);

      // Total Pemasukan Tahunan (Januari - Desember pada tahun terpilih)
      final yearPayments = payments.where((p) {
        final pYear = p.year ?? p.paidAt?.year;
        return pYear == selectedYearInt;
      }).toList();

      int yearIncome = 0;
      for (final p in yearPayments) {
        yearIncome += (p.amount ?? tarif);
      }

      // Pembayaran khusus bulan terpilih
      final monthPayments = payments
          .where(
            (p) =>
                (p.month ?? '').trim().toLowerCase() ==
                    _selectedMonth.toLowerCase() &&
                (p.year ?? p.paidAt?.year) == selectedYearInt,
          )
          .toList();
      final paidMap = <int, PaymentModel>{};
      for (final p in monthPayments) {
        paidMap[p.idUsers] = p;
      }

      final list = <Map<String, dynamic>>[];
      int income = 0;
      int lunasCount = 0;
      int belumLunasCount = 0;

      for (final w in wargaList) {
        final payment = w.idUsers != null ? paidMap[w.idUsers!] : null;
        final isPaid = payment != null;
        if (isPaid) {
          income += (payment.amount ?? tarif);
          lunasCount++;
        } else {
          belumLunasCount++;
        }

        String housingText = w.housing?.nameHouse ?? 'Wilayah Perumahan';
        if (w.housing?.address != null && w.housing!.address!.isNotEmpty) {
          housingText = '$housingText (${w.housing!.address})';
        }
        list.add({
          'initials': w.initials,
          'name': w.nameUsers,
          'housing': housingText,
          'phone': w.displayPhone,
          'period': '$_selectedMonth $_selectedYear',
          'date': isPaid ? payment.formattedPaidDate : 'Belum ada pembayaran',
          'amount': isPaid
              ? payment.formattedAmount
              : 'Rp${tarif.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.')}',
          'status': isPaid ? 'Lunas' : 'Belum Lunas',
          'isPaid': isPaid,
        });
      }

      if (mounted) {
        setState(() {
          _availableYears = dynamicYears;
          _tarifIuran = tarif;
          _residents.clear();
          _residents.addAll(list);
          _totalIncome = income;
          _totalYearIncome = yearIncome;
          _lunasCount = lunasCount;
          _belumLunasCount = belumLunasCount;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    SupabaseService.instance.paymentVersion.removeListener(_fetchPaymentData);
    _searchController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _filteredResidents {
    final query = _searchController.text.trim().toLowerCase();
    final filtered = _residents.where((r) {
      final matchesQuery = query.isEmpty ||
          (r['name'] as String).toLowerCase().contains(query) ||
          (r['housing'] as String? ?? '').toLowerCase().contains(query) ||
          (r['period'] as String? ?? '').toLowerCase().contains(query) ||
          (r['status'] as String).toLowerCase().contains(query) ||
          (r['date'] as String).toLowerCase().contains(query);
      final matchesStatus =
          _selectedStatusFilter == 'Semua' ||
          r['status'] == _selectedStatusFilter;
      return matchesQuery && matchesStatus;
    }).toList();

    filtered.sort((a, b) {
      final nameA = (a['name'] as String? ?? '').toLowerCase();
      final nameB = (b['name'] as String? ?? '').toLowerCase();
      if (_sortOption == 'Nama Z-A') {
        return nameB.compareTo(nameA);
      } else if (_sortOption == 'Status') {
        final sA = a['status'] == 'Lunas' ? 0 : 1;
        final sB = b['status'] == 'Lunas' ? 0 : 1;
        final cmp = sA.compareTo(sB);
        return cmp != 0 ? cmp : nameA.compareTo(nameB);
      } else {
        return nameA.compareTo(nameB);
      }
    });

    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    final list = _filteredResidents;
    final totalItems = list.length;
    final totalPages = totalItems == 0 ? 1 : (totalItems / _pageSize).ceil();
    final safePage = _currentPage.clamp(1, totalPages);
    final start = totalItems == 0 ? 0 : (safePage - 1) * _pageSize;
    final end = totalItems == 0
        ? 0
        : (start + _pageSize > totalItems ? totalItems : start + _pageSize);
    final pagedList = list.sublist(start, end);

    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _fetchPaymentData,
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
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          'Laporan Pembayaran',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Pantau pembayaran iuran warga',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    ResikAvatarBadge(
                      onTap: () => widget.onNavigateTab?.call(5),
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                // Month & Year Selector Row
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Bulan',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _selectedMonth,
                                isExpanded: true,
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 18,
                                  color: AppColors.textSecondary,
                                ),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                                items: _months.map((m) {
                                  return DropdownMenuItem<String>(
                                    value: m,
                                    child: Text(m),
                                  );
                                }).toList(),
                                onChanged: (val) {
                                  if (val == null || val == _selectedMonth) {
                                    return;
                                  }
                                  setState(() {
                                    _selectedMonth = val;
                                    _currentPage = 1;
                                  });
                                  _fetchPaymentData();
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Tahun',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _selectedYear,
                                isExpanded: true,
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 18,
                                  color: AppColors.textSecondary,
                                ),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                                items: _availableYears.map((y) {
                                  return DropdownMenuItem<String>(
                                    value: y,
                                    child: Text(y),
                                  );
                                }).toList(),
                                onChanged: (val) {
                                  if (val == null || val == _selectedYear) {
                                    return;
                                  }
                                  setState(() => _selectedYear = val);
                                  _fetchPaymentData();
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                // Ringkasan Pemasukan Bulanan & Tahunan
                Row(
                  children: [
                    Expanded(
                      child: _buildMetricCard(
                        icon: Icons.calendar_month_rounded,
                        title: 'Pemasukan Bulanan',
                        value:
                            'Rp${_totalIncome.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.')}',
                        sub: 'Bulan $_selectedMonth $_selectedYear',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildMetricCard(
                        icon: Icons.account_balance_wallet_rounded,
                        title: 'Total Pemasukan Tahunan',
                        value:
                            'Rp${_totalYearIncome.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.')}',
                        sub: 'Tahun $_selectedYear (Jan–Des)',
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                Row(
                  children: [
                    Expanded(
                      child: _buildMetricCard(
                        icon: Icons.check_circle_outline_rounded,
                        title: 'Sudah Bayar',
                        value: '$_lunasCount warga',
                        sub: 'Iuran $_selectedMonth lunas',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setFilter('Belum Lunas'),
                        child: _buildMetricCard(
                          icon: Icons.people_outline_rounded,
                          title: 'Belum Lunas',
                          value: '$_belumLunasCount warga',
                          sub: 'Klik untuk lihat tunggakan',
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                _buildMetricCard(
                  icon: Icons.receipt_long_outlined,
                  title: 'Total Tunggakan ($_selectedMonth)',
                  value:
                      'Rp${(_belumLunasCount * _tarifIuran).toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.')}',
                  sub: 'Uang belum dibayar oleh $_belumLunasCount warga',
                ),

                const SizedBox(height: 12),

                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Tarif Iuran: Rp${_tarifIuran.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.')} / bulan',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primaryGreen,
                      ),
                    ),
                    InkWell(
                      onTap: _showSetTarifDialog,
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.primaryGreen.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.primaryGreen.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          children: const [
                            Icon(Icons.edit_outlined, size: 13, color: AppColors.primaryGreen),
                            SizedBox(width: 4),
                            Text(
                              'Ubah Tarif',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primaryGreen,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                // Section: Riwayat Pembayaran
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Riwayat Pembayaran',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      '$_selectedMonth $_selectedYear',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                // Search Bar & Sort Row
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: TextField(
                          controller: _searchController,
                          onChanged: (_) => setState(() => _currentPage = 1),
                          style: const TextStyle(fontSize: 12.5),
                          decoration: InputDecoration(
                            hintText: 'Cari nama warga...',
                            hintStyle: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textMuted,
                            ),
                            prefixIcon: const Icon(
                              Icons.search_rounded,
                              size: 18,
                              color: AppColors.textSecondary,
                            ),
                            suffixIcon: _searchController.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.close_rounded, size: 16),
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() => _currentPage = 1);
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
                        borderRadius: BorderRadius.circular(10),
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
                            DropdownMenuItem(value: 'Nama A-Z', child: Text('Nama A-Z')),
                            DropdownMenuItem(value: 'Nama Z-A', child: Text('Nama Z-A')),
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

                const SizedBox(height: 10),

                // Filter Chips (Semua, Belum Lunas, Lunas)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildStatusChip('Semua', count: _residents.length),
                      const SizedBox(width: 8),
                      _buildStatusChip('Belum Lunas', count: _belumLunasCount),
                      const SizedBox(width: 8),
                      _buildStatusChip('Lunas', count: _lunasCount),
                    ],
                  ),
                ),

                const SizedBox(height: 12),

                // List of Residents
                if (list.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Center(
                      child: Text(
                        'Tidak ada data warga yang sesuai filter',
                        style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                      ),
                    ),
                  )
                else
                  ...List.generate(pagedList.length, (idx) {
                  final item = pagedList[idx];
                  final isLunas = item['status'] == 'Lunas';

                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: AppColors.cardSubtle,
                          child: Text(
                            item['initials'],
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item['name'],
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                item['housing'] ?? 'Wilayah Perumahan',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isLunas
                                    ? 'Periode ${item['period']} · ${item['date']}'
                                    : 'Tagihan Periode ${item['period']}',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: isLunas ? AppColors.textMuted : AppColors.danger,
                                  fontWeight: isLunas ? FontWeight.normal : FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              item['amount'],
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: isLunas
                                    ? AppColors.badgeSelesaiBg
                                    : Colors.red.shade50,
                                borderRadius: BorderRadius.circular(6),
                                border: isLunas
                                    ? null
                                    : Border.all(color: Colors.red.shade200),
                              ),
                              child: Text(
                                item['status'],
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: isLunas
                                      ? AppColors.badgeSelesaiText
                                      : Colors.red.shade700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),

                const SizedBox(height: 10),

                if (totalItems > 0)
                  ResikPaginationBar(
                    currentPage: safePage,
                    totalItems: totalItems,
                    pageSize: _pageSize,
                    onPageChanged: (page) => setState(() => _currentPage = page),
                    onPageSizeChanged: (size) {
                      setState(() {
                        _pageSize = size;
                        _currentPage = 1;
                      });
                    },
                  ),

                const SizedBox(height: 14),

                // Unduh Laporan Button
                SizedBox(
                  height: 48,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Laporan keuangan berhasil diunduh (PDF/Excel)!',
                          ),
                          backgroundColor: AppColors.primaryGreen,
                        ),
                      );
                    },
                    icon: const Icon(Icons.download_rounded, size: 20),
                    label: const Text(
                      'Unduh Laporan Keuangan',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryGreen,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMetricCard({
    required IconData icon,
    required String title,
    required String value,
    required String sub,
  }) {
    return Container(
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
            children: [
              Icon(icon, size: 16, color: AppColors.textSecondary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusChip(String label, {int? count}) {
    final isSelected = _selectedStatusFilter == label;
    final displayLabel = count != null ? '$label ($count)' : label;
    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedStatusFilter = label;
          _currentPage = 1;
        });
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primaryGreen : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? AppColors.primaryGreen : AppColors.border,
          ),
        ),
        child: Text(
          displayLabel,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
