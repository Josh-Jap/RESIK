import 'package:flutter/material.dart';
import 'petugas_bottom_nav.dart';
import 'petugas_dashboard_screen.dart';
import 'petugas_laporan_screen.dart';
import 'petugas_jadwal_screen.dart';
import 'petugas_profil_screen.dart';

class PetugasMainScreen extends StatefulWidget {
  final int initialIndex;

  const PetugasMainScreen({super.key, this.initialIndex = 0});

  @override
  State<PetugasMainScreen> createState() => _PetugasMainScreenState();
}

class _PetugasMainScreenState extends State<PetugasMainScreen> {
  late int _currentIndex;
  String _laporanFilter = 'Semua';
  final GlobalKey<PetugasDashboardScreenState> _dashboardKey =
      GlobalKey<PetugasDashboardScreenState>();
  final GlobalKey<PetugasLaporanScreenState> _laporanKey =
      GlobalKey<PetugasLaporanScreenState>();
  final GlobalKey<PetugasJadwalScreenState> _jadwalKey =
      GlobalKey<PetugasJadwalScreenState>();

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
      PetugasDashboardScreen(key: _dashboardKey, onNavigateTab: _onTabSelected),
      PetugasLaporanScreen(
        key: _laporanKey,
        initialFilter: _laporanFilter,
        onNavigateTab: _onTabSelected,
      ),
      PetugasJadwalScreen(key: _jadwalKey, onNavigateTab: _onTabSelected),
      PetugasProfilScreen(onNavigateTab: _onTabSelected),
    ];

    return Scaffold(
      body: IndexedStack(index: _currentIndex, children: screens),
      bottomNavigationBar: PetugasBottomNav(
        currentIndex: _currentIndex,
        onTap: _onTabSelected,
      ),
    );
  }
}
