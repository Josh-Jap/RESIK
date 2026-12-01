import 'package:flutter/material.dart';
import '../widgets/admin_bottom_nav.dart';
import 'admin_dashboard_screen.dart';
import 'admin_laporan_screen.dart';
import 'admin_sampah_screen.dart';
import 'admin_jadwal_screen.dart';
import 'admin_petugas_screen.dart';
import 'admin_akun_screen.dart';
import 'admin_payment_screen.dart';

class AdminMainScreen extends StatefulWidget {
  final int initialIndex;

  const AdminMainScreen({super.key, this.initialIndex = 0});

  @override
  State<AdminMainScreen> createState() => _AdminMainScreenState();
}

class _AdminMainScreenState extends State<AdminMainScreen> {
  late int _currentIndex;
  String _laporanFilter = 'Semua';
  final GlobalKey<AdminDashboardScreenState> _dashboardKey =
      GlobalKey<AdminDashboardScreenState>();
  final GlobalKey<AdminLaporanScreenState> _laporanKey =
      GlobalKey<AdminLaporanScreenState>();
  final GlobalKey<AdminSampahScreenState> _sampahKey =
      GlobalKey<AdminSampahScreenState>();
  final GlobalKey<AdminJadwalScreenState> _jadwalKey =
      GlobalKey<AdminJadwalScreenState>();
  final GlobalKey<AdminPaymentScreenState> _paymentKey =
      GlobalKey<AdminPaymentScreenState>();

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
  }

  void _onTabSelected(int index, {String? filter}) {
    setState(() {
      if (filter != null && index == 1) {
        _laporanFilter = filter;
      }
      _currentIndex = index;
    });
    if (index == 0) {
      _dashboardKey.currentState?.refreshData();
    } else if (index == 1) {
      if (filter != null) {
        _laporanKey.currentState?.setFilter(filter);
      }
      _laporanKey.currentState?.refreshReports();
    } else if (index == 2) {
      _sampahKey.currentState?.refreshData();
    } else if (index == 3) {
      _jadwalKey.currentState?.refreshSchedules();
    } else if (index == 6) {
      if (filter != null) {
        _paymentKey.currentState?.setFilter(filter);
      }
      _paymentKey.currentState?.refreshData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      AdminDashboardScreen(key: _dashboardKey, onNavigateTab: _onTabSelected),
      AdminLaporanScreen(
        key: _laporanKey,
        initialFilter: _laporanFilter,
        onNavigateTab: _onTabSelected,
      ),
      AdminSampahScreen(key: _sampahKey, onNavigateTab: _onTabSelected),
      AdminJadwalScreen(key: _jadwalKey, onNavigateTab: _onTabSelected),
      const AdminPetugasScreen(),
      const AdminAkunScreen(),
      AdminPaymentScreen(key: _paymentKey, onNavigateTab: _onTabSelected),
    ];

    return Scaffold(
      body: IndexedStack(index: _currentIndex, children: screens),
      bottomNavigationBar: AdminBottomNav(
        currentIndex: _currentIndex,
        onTap: _onTabSelected,
      ),
    );
  }
}
