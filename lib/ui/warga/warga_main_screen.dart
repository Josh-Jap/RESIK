import 'package:flutter/material.dart';
import 'warga_bottom_nav.dart';
import 'warga_dashboard_screen.dart';
import 'warga_laporan_screen.dart';
import 'warga_jadwal_screen.dart';
import 'warga_petugas_screen.dart';
import 'warga_profil_screen.dart';
import 'warga_pembayaran_screen.dart';

class WargaMainScreen extends StatefulWidget {
  final int initialIndex;

  const WargaMainScreen({super.key, this.initialIndex = 0});

  @override
  State<WargaMainScreen> createState() => _WargaMainScreenState();
}

class _WargaMainScreenState extends State<WargaMainScreen> {
  late int _currentIndex;
  String _laporanFilter = 'Semua';
  final GlobalKey<WargaDashboardScreenState> _dashboardKey =
      GlobalKey<WargaDashboardScreenState>();
  final GlobalKey<WargaLaporanScreenState> _laporanKey =
      GlobalKey<WargaLaporanScreenState>();
  final GlobalKey<WargaJadwalScreenState> _jadwalKey =
      GlobalKey<WargaJadwalScreenState>();

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
  }

  void _onTabSelected(int index, {String? filter}) {
    setState(() {
      if (filter != null) {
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
      _jadwalKey.currentState?.refreshSchedules();
    }
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      WargaDashboardScreen(key: _dashboardKey, onNavigateTab: _onTabSelected),
      WargaLaporanScreen(
        key: _laporanKey,
        initialFilter: _laporanFilter,
        onNavigateTab: _onTabSelected,
      ),
      WargaJadwalScreen(key: _jadwalKey, onNavigateTab: _onTabSelected),
      WargaPetugasScreen(onNavigateTab: _onTabSelected),
      WargaProfilScreen(onNavigateTab: _onTabSelected),
      WargaPembayaranScreen(onNavigateTab: _onTabSelected),
    ];

    return Scaffold(
      body: IndexedStack(index: _currentIndex, children: screens),
      bottomNavigationBar: WargaBottomNav(
        currentIndex: _currentIndex,
        onTap: _onTabSelected,
      ),
    );
  }
}
