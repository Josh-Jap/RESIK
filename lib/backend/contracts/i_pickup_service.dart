import '../models/pickup_req_model.dart';

/// Contract for Pickup Request / Pengaduan operations
abstract class IPickupService {
  Future<List<PickupReqModel>> getAllPickupRequests();
  Future<List<PickupReqModel>> getPickupRequestsByUserId(int userId);
  Future<List<PickupReqModel>> getOpenPickupRequests();
  Future<PickupReqModel?> getActivePickupForOfficer(int officerId);
  Future<Map<String, dynamic>> claimPickupTask(int idPickup, int officerId);
  Future<PickupReqModel> createPickupRequest(PickupReqModel request);
  Future<void> updatePickupStatus(int idPickup, String newStatus, {int? idPetugas, String? proofPhoto});
  Future<void> deletePickupRequest(int idPickup);
}
