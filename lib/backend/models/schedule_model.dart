class ScheduleModel {
  final int? idSchedule;
  final String time;
  final String area;
  final String type;
  final String status; // 'Baru', 'Diproses', 'Selesai'
  final String? date;
  final String? day;
  final String? officer;
  final int? idUsers;
  final String? notes;

  ScheduleModel({
    this.idSchedule,
    required this.time,
    required this.area,
    required this.type,
    this.status = 'Baru',
    this.date,
    this.day,
    this.officer,
    this.idUsers,
    this.notes,
  });

  factory ScheduleModel.fromMap(Map<String, dynamic> map) {
    final rawIdUser =
        map['id_users'] ?? map['officer_id'] ?? map['id_petugas'];
    return ScheduleModel(
      idSchedule: map['id_schedule'] != null
          ? int.tryParse(map['id_schedule'].toString())
          : null,
      time: map['time']?.toString() ?? '08:00',
      area: map['area']?.toString() ?? '-',
      type: map['type']?.toString() ?? 'Jenis: Organik',
      status: map['status']?.toString() ?? 'Baru',
      date: map['date']?.toString(),
      day: map['day']?.toString(),
      officer: map['officer']?.toString(),
      idUsers: rawIdUser != null ? int.tryParse(rawIdUser.toString()) : null,
      notes: map['notes']?.toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (idSchedule != null && idSchedule! > 0) 'id_schedule': idSchedule,
      'time': time,
      'area': area,
      'type': type,
      'status': status,
      if (date != null) 'date': date,
      if (day != null) 'day': day,
      if (officer != null) 'officer': officer,
      if (idUsers != null && idUsers! > 0) 'id_users': idUsers,
      if (notes != null) 'notes': notes,
    };
  }

  /// Normalisasi status selesai agar konsisten antara DB & UI
  static bool isCompletedStatus(String? status) {
    final s = (status ?? '').trim().toLowerCase();
    return s == 'selesai' || s == 'completed' || s == 'done';
  }

  bool get isCompleted => isCompletedStatus(status);

  String get normalizedStatusLabel {
    final s = status.trim().toLowerCase();
    if (s == 'selesai' || s == 'completed' || s == 'done') return 'Selesai';
    if (s == 'diproses' || s == 'in_progress') return 'Diproses';
    return 'Baru';
  }

  /// Pencocokan tanggal jadwal secara konsisten untuk Admin, Petugas, dan Warga
  static bool matchesDate(ScheduleModel s, DateTime selectedDate) {
    const dayNamesFull = [
      'minggu',
      'senin',
      'selasa',
      'rabu',
      'kamis',
      'jumat',
      'sabtu',
    ];
    final selectedDayName = dayNamesFull[selectedDate.weekday % 7];
    final rawDate = s.date?.trim() ?? '';
    final hasExplicitDate =
        rawDate.isNotEmpty && rawDate.toLowerCase() != 'pilih tanggal';

    if (hasExplicitDate) {
      // Coba parse ISO / timestamp
      final parsed = DateTime.tryParse(rawDate);
      if (parsed != null) {
        final local =
            (rawDate.contains('T') &&
                (rawDate.endsWith('Z') || rawDate.contains('+')))
            ? parsed.toLocal()
            : parsed;
        return local.year == selectedDate.year &&
            local.month == selectedDate.month &&
            local.day == selectedDate.day;
      }

      // Coba parse format D/M/YYYY atau DD/MM/YYYY atau DD-MM-YYYY
      final parts = rawDate.split(RegExp(r'[-/]'));
      if (parts.length == 3) {
        final p0 = int.tryParse(parts[0]);
        final p1 = int.tryParse(parts[1]);
        final p2 = int.tryParse(parts[2]);
        if (p0 != null && p1 != null && p2 != null) {
          if (parts[0].length == 4) {
            return p0 == selectedDate.year &&
                p1 == selectedDate.month &&
                p2 == selectedDate.day;
          } else {
            return p2 == selectedDate.year &&
                p1 == selectedDate.month &&
                p0 == selectedDate.day;
          }
        }
      }

      final d2 = selectedDate.day.toString().padLeft(2, '0');
      final m2 = selectedDate.month.toString().padLeft(2, '0');
      final y4 = selectedDate.year.toString();
      final dateIso = '$y4-$m2-$d2';
      final dateSlash1 = '${selectedDate.day}/${selectedDate.month}/$y4';
      final dateSlash2 = '$d2/$m2/$y4';
      return rawDate == dateIso ||
          rawDate == dateSlash1 ||
          rawDate == dateSlash2 ||
          rawDate.contains(dateIso);
    }

    final rawDay = s.day?.trim().toLowerCase() ?? '';
    if (rawDay.isNotEmpty) {
      return rawDay == selectedDayName ||
          rawDay.contains(selectedDayName) ||
          selectedDayName.contains(rawDay);
    }

    // Jadwal rutin harian tanpa tanggal/hari spesifik
    return true;
  }

  ScheduleModel copyWith({
    int? idSchedule,
    String? time,
    String? area,
    String? type,
    String? status,
    String? date,
    String? day,
    String? officer,
    int? idUsers,
    String? notes,
  }) {
    return ScheduleModel(
      idSchedule: idSchedule ?? this.idSchedule,
      time: time ?? this.time,
      area: area ?? this.area,
      type: type ?? this.type,
      status: status ?? this.status,
      date: date ?? this.date,
      day: day ?? this.day,
      officer: officer ?? this.officer,
      idUsers: idUsers ?? this.idUsers,
      notes: notes ?? this.notes,
    );
  }
}
