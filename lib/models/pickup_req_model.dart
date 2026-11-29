import 'user_model.dart';

class PickupReqModel {
  final int? idPickup;
  final String description;
  final int idUsers;
  final DateTime? pickupDate;
  final String?
  status; // 'pending' (Baru), 'in_progress' (Diproses), 'completed' (Selesai), 'cancelled'
  final String? category;
  final String? photo;
  final int? idPetugas;
  final UserModel? user;

  PickupReqModel({
    this.idPickup,
    required this.description,
    required this.idUsers,
    this.pickupDate,
    this.status = 'pending',
    this.category,
    this.photo,
    this.idPetugas,
    this.user,
  });

  factory PickupReqModel.fromMap(Map<String, dynamic> map) {
    return PickupReqModel(
      idPickup: map['id_pickup'] != null
          ? int.tryParse(map['id_pickup'].toString())
          : null,
      description: map['description'] as String? ?? '',
      idUsers: int.tryParse(map['id_users']?.toString() ?? '0') ?? 0,
      pickupDate: map['pickup_date'] != null
          ? DateTime.tryParse(map['pickup_date'].toString())
          : null,
      status: map['status'] as String? ?? 'pending',
      category: map['category'] as String?,
      photo: map['photo'] as String?,
      idPetugas: map['id_petugas'] != null
          ? int.tryParse(map['id_petugas'].toString())
          : (map['officer_id'] != null
              ? int.tryParse(map['officer_id'].toString())
              : null),
      user: map['User'] != null && map['User'] is Map<String, dynamic>
          ? UserModel.fromMap(map['User'] as Map<String, dynamic>)
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    final safePhoto = (photo != null && photo!.trim().isNotEmpty)
        ? (photo!.trim().length > 500
              ? photo!.trim().substring(0, 500)
              : photo!.trim())
        : null;
    return {
      if (idPickup != null && idPickup! > 0) 'id_pickup': idPickup,
      'description': description,
      'id_users': idUsers,
      'pickup_date': (pickupDate ?? DateTime.now()).toIso8601String(),
      'status': status ?? 'pending',
      'category': category,
      'photo': safePhoto,
      if (idPetugas != null && idPetugas! > 0) 'id_petugas': idPetugas,
    };
  }

  /// Map untuk operasi INSERT ke Supabase (tidak mengirim id_pickup agar identity auto-generate)
  Map<String, dynamic> toInsertMap() {
    final map = toMap();
    map.remove('id_pickup');
    return map;
  }

  /// Alias untuk kompatibilitas UI
  String? get tipePickup => category;
  String? get lokasi => shortLocation;
  String get shortLocation {
    if (description.contains(' - ')) {
      return description.split(' - ').first.trim();
    }
    return description;
  }

  String? get tanggalPickup {
    if (pickupDate == null) return null;
    final local = pickupDate!.toLocal();
    final d = local.day.toString().padLeft(2, '0');
    final m = local.month.toString().padLeft(2, '0');
    final h = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    return '$d/$m/${local.year} · $h:$min';
  }

  /// UI Status label matching the mockup: 'Baru', 'Diproses', 'Selesai'
  String get statusLabel {
    switch ((status ?? '').toLowerCase()) {
      case 'in_progress':
      case 'diproses':
        return 'Diproses';
      case 'completed':
      case 'selesai':
        return 'Selesai';
      case 'cancelled':
      case 'dibatalkan':
        return 'Dibatalkan';
      case 'pending':
      case 'baru':
      default:
        return 'Baru';
    }
  }

  PickupReqModel copyWith({
    int? idPickup,
    String? description,
    int? idUsers,
    DateTime? pickupDate,
    String? status,
    String? category,
    String? photo,
    int? idPetugas,
    UserModel? user,
  }) {
    return PickupReqModel(
      idPickup: idPickup ?? this.idPickup,
      description: description ?? this.description,
      idUsers: idUsers ?? this.idUsers,
      pickupDate: pickupDate ?? this.pickupDate,
      status: status ?? this.status,
      category: category ?? this.category,
      photo: photo ?? this.photo,
      idPetugas: idPetugas ?? this.idPetugas,
      user: user ?? this.user,
    );
  }
}
