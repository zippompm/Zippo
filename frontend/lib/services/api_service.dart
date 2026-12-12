import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/constants.dart';
import '../models/order_model.dart';
import '../models/rider_model.dart';
import 'preferences_service.dart';

class ApiService {
  static final ApiService _instance = ApiService._internal();
  factory ApiService() => _instance;
  ApiService._internal();

  final String baseUrl = AppConstants.apiBaseUrl;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  Map<String, dynamic>? _safeJsonDecode(String body) {
    try {
      final trimmed = body.trim();
      if (trimmed.isEmpty || trimmed.startsWith('<')) return null;
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) return decoded;
      return null;
    } catch (_) {
      return null;
    }
  }

  // 1. Live Active Riders Count (for Customer Top Bar)
  Future<int> getActiveRidersCount() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/riders/active-count'), headers: _headers)
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['activeRidersCount'] != null) {
        return (data['activeRidersCount'] as num).toInt();
      }
    } catch (e) {}
    return 0; // Default to 0 when no riders are actively online in DB
  }

  // 1b. Get Online Riders List (for Customer Direct Call confirmation)
  Future<List<Map<String, dynamic>>> getOnlineRiders() async {
    // 1. Try dedicated public online-list route
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/riders/online-list'), headers: _headers)
          .timeout(const Duration(seconds: 6));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['riders'] is List) {
        final rawList = data['riders'] as List;
        final list = rawList.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        final onlineOnly = list.where((r) => r['isOnline'] == true).toList();
        if (onlineOnly.isNotEmpty) return onlineOnly;
      }
    } catch (_) {}

    // 2. Direct fallback to existing live Render route /admin/riders
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/admin/riders'), headers: _headers)
          .timeout(const Duration(seconds: 6));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['riders'] is List) {
        final rawList = data['riders'] as List;
        final onlineList = <Map<String, dynamic>>[];
        for (final item in rawList) {
          if (item is Map && item['isOnline'] == true) {
            onlineList.add({
              '_id': item['_id']?.toString() ?? '',
              'name': item['name']?.toString() ?? 'Rider',
              'phone': item['phone']?.toString() ?? '',
              'isOnline': true,
            });
          }
        }
        return onlineList;
      }
    } catch (_) {}

    return [];
  }

  // 2. Create Order (Guest Customer & Testing)
  Future<Map<String, dynamic>> createOrder(Map<String, dynamic> payload) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/orders'),
            headers: _headers,
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 15));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 201 && data != null && data['success'] == true) {
        if (data['order'] != null) {
          await PreferencesService.saveOrderToStore(data['order']);
        }
        return {
          'order': OrderModel.fromJson(data['order']),
          'whatsappTicket': (data['whatsappTicket'] as String?) ?? '🛵 ZIPPO Dispatch Order',
        };
      } else if (data != null && data['message'] != null) {
        throw Exception(data['message']);
      } else {
        throw Exception('Server returned status ${response.statusCode}');
      }
    } catch (e) {
      rethrow;
    }
  }

  // 3. Get Order by ID
  Future<OrderModel> getOrderById(String orderId) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/orders/$orderId'), headers: _headers)
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['order'] != null) {
        await PreferencesService.saveOrderToStore(data['order']);
        return OrderModel.fromJson(data['order']);
      }
      if (response.statusCode == 404 || (data != null && data['success'] == false)) {
        // Order deleted from DB: clear local references
        await PreferencesService.removeOrderFromStore(orderId);
        final activeCust = await PreferencesService.getCustomerActiveOrderId();
        if (activeCust == orderId) {
          await PreferencesService.clearCustomerActiveOrderId();
        }
        final activeRider = await PreferencesService.getRiderActiveOrderId();
        if (activeRider == orderId) {
          await PreferencesService.clearRiderActiveOrderId();
        }
        throw Exception('Order not found');
      }
    } catch (e) {
      if (e.toString().contains('Order not found')) rethrow;
    }

    final stored = await PreferencesService.getStoredOrders();
    for (final s in stored) {
      if (s['_id'] == orderId || s['id'] == orderId || s['orderNumber'] == orderId) {
        return OrderModel.fromJson(s);
      }
    }
    throw Exception('Order not found');
  }

  // 4b. Get ALL Ongoing Active Orders for Customer Phone
  Future<List<OrderModel>> getCustomerActiveOrders(String phone) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/orders/customer/$phone/active'), headers: _headers)
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null) {
        if (data['orders'] is List) {
          final list = (data['orders'] as List)
              .map((e) => OrderModel.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          for (final raw in (data['orders'] as List)) {
            if (raw is Map<String, dynamic>) {
              await PreferencesService.saveOrderToStore(raw);
            }
          }
          return list;
        }
        if (data['hasActiveOrder'] == true && data['order'] != null) {
          await PreferencesService.saveOrderToStore(data['order']);
          return [OrderModel.fromJson(data['order'])];
        }
        return [];
      }
    } catch (_) {}

    final stored = await PreferencesService.getStoredOrders();
    return stored
        .where((s) =>
            (s['customerPhone'] == phone || s['dropPhone'] == phone) &&
            s['status'] != 'DELIVERED' &&
            s['status'] != 'CANCELLED')
        .map((s) => OrderModel.fromJson(s))
        .toList();
  }

  // 4. Get Latest Ongoing Active Order for Customer Phone
  Future<OrderModel?> getCustomerActiveOrder(String phone) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/orders/customer/$phone/active'), headers: _headers)
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null) {
        if (data['hasActiveOrder'] == true && data['order'] != null) {
          await PreferencesService.saveOrderToStore(data['order']);
          return OrderModel.fromJson(data['order']);
        } else {
          // Server explicitly returned 200 with no active order in DB
          await PreferencesService.clearCustomerActiveOrderId();
          return null;
        }
      }
    } catch (_) {}

    final stored = await PreferencesService.getStoredOrders();
    for (final s in stored) {
      if ((s['customerPhone'] == phone || s['dropPhone'] == phone) &&
          s['status'] != 'DELIVERED' &&
          s['status'] != 'CANCELLED') {
        return OrderModel.fromJson(s);
      }
    }
    return null;
  }

  // 4b. Get All Customer Orders History directly from DB
  Future<List<OrderModel>> getCustomerOrders(String phone) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/orders/customer/$phone'), headers: _headers)
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['orders'] is List) {
        final List ordersJson = data['orders'];
        final list = ordersJson.map((i) => OrderModel.fromJson(i)).toList();
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return list;
      }
    } catch (_) {}

    final stored = await PreferencesService.getStoredOrders();
    String last10(String p) {
      final d = p.replaceAll(RegExp(r'\D'), '');
      return d.length >= 10 ? d.substring(d.length - 10) : d;
    }
    final target10 = last10(phone);
    final list = stored
        .where((s) {
          final c10 = last10(s['customerPhone']?.toString() ?? '');
          final d10 = last10(s['dropPhone']?.toString() ?? '');
          return target10.isNotEmpty && (c10 == target10 || d10 == target10);
        })
        .map((s) => OrderModel.fromJson(s))
        .toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  // 5. Cancel Order
  Future<void> cancelOrder(String orderId, {String reason = 'Customer requested', bool isRider = false, String? riderId}) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/orders/$orderId/cancel'),
            headers: _headers,
            body: jsonEncode({'reason': reason, 'isRider': isRider, if (riderId != null) 'riderId': riderId}),
          )
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        if (data['order'] != null) {
          await PreferencesService.saveOrderToStore(data['order']);
        }
        return;
      }
    } catch (_) {}

    // Update locally
    final stored = await PreferencesService.getStoredOrders();
    for (final s in stored) {
      if (s['_id'] == orderId || s['id'] == orderId || s['orderNumber'] == orderId) {
        s['status'] = 'CANCELLED';
        await PreferencesService.saveOrderToStore(s);
        return;
      }
    }
  }

  // 6. Rider Login (Passcode authentication with local authorized fallback)
  Future<RiderModel> loginRider(String password, {String? phone, String? fcmToken}) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/riders/login'),
            headers: _headers,
            body: jsonEncode({
              if (phone != null && phone.isNotEmpty) 'phone': phone,
              'password': password,
              'fcmToken': fcmToken,
            }),
          )
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        return RiderModel.fromJson(data['rider']);
      }
    } catch (_) {}

    // Fallback: Verified Melapalayam Fleet Passcodes
    final fleetMap = {
      // Authorized Fleet Riders (10 New + Core)
      '84985': {'id': 'r_muthu', 'name': 'muthu', 'phone': '9025484985', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '22498': {'id': 'r_vishnu', 'name': 'vishnu', 'phone': '6369022498', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '56221': {'id': 'r_ragu', 'name': 'ragu', 'phone': '8807356221', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '31788': {'id': 'r_muthu selvam', 'name': 'Muthu Selvam', 'phone': '9994831788', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '91990': {'id': 'r_psraja', 'name': 'P S Raja', 'phone': '9344191990', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '00702': {'id': 'r_doss', 'name': 'Doss', 'phone': '9787500702', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '31905': {'id': 'r_karthick', 'name': 'karthick', 'phone': '9843391905', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '36061': {'id': 'r_rohit', 'name': 'rohit', 'phone': '9790360616', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '10215': {'id': 'r_saravana', 'name': 'saravana', 'phone': '7010710215', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '71021': {'id': 'r_saravana', 'name': 'saravana', 'phone': '7010710215', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '75106': {'id': 'r_parthi', 'name': 'Parthi', 'phone': '7540075106', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '83476': {'id': '6ae34ea6ed8921437ffd42da', 'name': 'V Mani', 'phone': '7639483476', 'isOnline': false, 'totalDeliveries': 3, 'totalEarnings': 105, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '82476': {'id': '6ae34ea6ed8921437ffd42da', 'name': 'V Mani', 'phone': '7639483476', 'isOnline': false, 'totalDeliveries': 3, 'totalEarnings': 105, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '29930': {'id': '6ae34ea6ed8921437ffd42db', 'name': 'MS Mani', 'phone': '6379329930', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '02266': {'id': 'r_sudalai', 'name': 'Sudalai', 'phone': '9363302266', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '50818': {'id': 'r_hari', 'name': 'Hari', 'phone': '9344590818', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '76183': {'id': 'r_mathan', 'name': 'Mathan', 'phone': '9791766183', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '07394': {'id': 'r_raja', 'name': 'RAJA', 'phone': '7695807394', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '46003': {'id': 'r_vishnu_g', 'name': 'Vishnu G', 'phone': '7200146003', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '42659': {'id': 'r_mariyappan', 'name': 'Mariyappan', 'phone': '6369142659', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
      '30546': {'id': 'r_iyyappan', 'name': 'Iyyappan', 'phone': '9894230546', 'isOnline': false, 'totalDeliveries': 0, 'totalEarnings': 0, 'todayOrders': 0, 'cashEarnings': 0, 'upiEarnings': 0},
    };

    final p = password.trim();
    if (fleetMap.containsKey(p)) {
      return RiderModel.fromJson(fleetMap[p]!);
    }

    throw Exception('Invalid passcode. Please enter valid 5-digit rider password or master admin key.');
  }

  // 7. Toggle Rider Online/Offline
  Future<bool> toggleOnlineStatus(String riderId, bool isOnline) async {
    try {
      final response = await http
          .patch(
            Uri.parse('$baseUrl/riders/$riderId/online-status'),
            headers: _headers,
            body: jsonEncode({'isOnline': isOnline}),
          )
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        return data['rider']['isOnline'] ?? isOnline;
      }
    } catch (_) {}
    return isOnline;
  }

  // 8. Get Available Orders Pool for Riders
  Future<List<OrderModel>> getAvailableOrders() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/orders/pool/available'), headers: _headers)
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        final List ordersJson = data['orders'] ?? [];
        return ordersJson.map((i) => OrderModel.fromJson(i)).toList();
      }
    } catch (_) {}

    return [];
  }

  // 9. Atomic Claim Order
  Future<OrderModel> claimOrder(String orderId, String riderId, {String? riderName, String? riderPhone}) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/orders/$orderId/claim'),
            headers: _headers,
            body: jsonEncode({'riderId': riderId}),
          )
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        await PreferencesService.saveOrderToStore(data['order']);
        return OrderModel.fromJson(data['order']);
      }
    } catch (_) {}

    // Update locally
    final stored = await PreferencesService.getStoredOrders();
    for (final s in stored) {
      if (s['_id'] == orderId || s['id'] == orderId || s['orderNumber'] == orderId) {
        s['status'] = 'RIDER_ASSIGNED';
        s['assignedRider'] = {
          '_id': riderId,
          'name': riderName ?? 'Assigned Rider',
          'phone': riderPhone ?? '7639483476',
        };
        await PreferencesService.saveOrderToStore(s);
        return OrderModel.fromJson(s);
      }
    }
    throw Exception('Failed to claim order');
  }

  // 10. Update Milestone
  Future<OrderModel> updateMilestone(String orderId, String riderId, String status) async {
    try {
      final response = await http
          .patch(
            Uri.parse('$baseUrl/orders/$orderId/milestone'),
            headers: _headers,
            body: jsonEncode({'riderId': riderId, 'status': status}),
          )
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        await PreferencesService.saveOrderToStore(data['order']);
        return OrderModel.fromJson(data['order']);
      }
    } catch (_) {}

    final stored = await PreferencesService.getStoredOrders();
    for (final s in stored) {
      if (s['_id'] == orderId || s['id'] == orderId || s['orderNumber'] == orderId) {
        s['status'] = status;
        await PreferencesService.saveOrderToStore(s);
        return OrderModel.fromJson(s);
      }
    }
    throw Exception('Failed to update milestone');
  }

  // 11. Complete Delivery
  Future<OrderModel> completeDelivery(
    String orderId,
    String riderId, {
    String? deliveryPin,
    bool isBypass = false,
    String? paymentMode,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/orders/$orderId/complete'),
            headers: _headers,
            body: jsonEncode({
              'riderId': riderId,
              if (deliveryPin != null) 'deliveryPin': deliveryPin,
              'isBypass': isBypass,
              if (paymentMode != null) 'paymentMode': paymentMode,
            }),
          )
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        await PreferencesService.saveOrderToStore(data['order']);
        return OrderModel.fromJson(data['order']);
      }
    } catch (_) {}

    final stored = await PreferencesService.getStoredOrders();
    for (final s in stored) {
      if (s['_id'] == orderId || s['id'] == orderId || s['orderNumber'] == orderId) {
        s['status'] = 'DELIVERED';
        s['isOtpBypassed'] = isBypass;
        if (paymentMode != null) s['paymentMode'] = paymentMode;
        s['completedAt'] = DateTime.now().toIso8601String();
        await PreferencesService.saveOrderToStore(s);
        return OrderModel.fromJson(s);
      }
    }
    throw Exception('Failed to complete delivery');
  }

  // 12b. Get ALL Rider Active V1 Orders
  Future<List<OrderModel>> getRiderActiveOrders(String riderId) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/riders/$riderId/active-order'), headers: _headers)
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null) {
        if (data['orders'] is List) {
          final list = (data['orders'] as List)
              .map((e) => OrderModel.fromJson(Map<String, dynamic>.from(e)))
              .toList();
          for (final raw in (data['orders'] as List)) {
            if (raw is Map<String, dynamic>) {
              await PreferencesService.saveOrderToStore(raw);
            }
          }
          return list;
        }
        if (data['hasActiveOrder'] == true && data['order'] != null) {
          await PreferencesService.saveOrderToStore(data['order']);
          return [OrderModel.fromJson(data['order'])];
        }
        return [];
      }
    } catch (_) {}

    final stored = await PreferencesService.getStoredOrders();
    return stored.where((s) {
      final assigned = s['assignedRider'];
      final assignedId = (assigned is Map) ? (assigned['_id'] ?? assigned['id']) : null;
      return assignedId == riderId && s['status'] != 'DELIVERED' && s['status'] != 'CANCELLED';
    }).map((s) => OrderModel.fromJson(s)).toList();
  }

  // 12. Get Rider Active Order
  Future<OrderModel?> getRiderActiveOrder(String riderId) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/riders/$riderId/active-order'), headers: _headers)
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null) {
        if (data['hasActiveOrder'] == true && data['order'] != null) {
          await PreferencesService.saveOrderToStore(data['order']);
          return OrderModel.fromJson(data['order']);
        } else {
          // Server returned 200 and no active order in DB
          await PreferencesService.clearRiderActiveOrderId();
          return null;
        }
      }
    } catch (_) {}

    final stored = await PreferencesService.getStoredOrders();
    for (final s in stored) {
      final assigned = s['assignedRider'];
      final assignedId = (assigned is Map) ? (assigned['_id'] ?? assigned['id']) : null;
      if (assignedId == riderId && s['status'] != 'DELIVERED' && s['status'] != 'CANCELLED') {
        return OrderModel.fromJson(s);
      }
    }
    return null;
  }

  // 13. Get Rider Profile
  Future<RiderModel> getRiderProfile(String riderId) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/riders/$riderId/profile'), headers: _headers)
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        return RiderModel.fromJson(data['rider']);
      }
    } catch (_) {}

    final riders = await getAdminRiders();
    return riders.firstWhere((r) => r.id == riderId, orElse: () => riders.first);
  }

  // ==========================================
  // ADMIN PORTAL API SERVICES (HYBRID & RESILIENT)
  // ==========================================

  // Admin Login (Master Password: mani2006)
  Future<bool> loginAdmin(String password) async {
    if (password.trim() == 'mani2006') {
      return true;
    }
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/admin/login'),
        headers: _headers,
        body: jsonEncode({'password': password}),
      ).timeout(const Duration(seconds: 8));
      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        return true;
      }
    } catch (_) {}
    throw Exception('Incorrect admin password');
  }

  // Admin Dashboard Statistics
  Future<Map<String, dynamic>> getAppSettingsAdmin() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/admin/settings'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        return Map<String, dynamic>.from(data['settings'] ?? {});
      }
    } catch (_) {}
    return {};
  }

  Future<Map<String, dynamic>> updateAppSettingsAdmin({
    required bool rainMode,
    required int rainExtraFee,
    required bool peakMode,
    required int peakExtraFee,
    required int lateNightExtraFee,
    required int standardDeliveryFee,
    required int below100DeliveryFee,
  }) async {
    try {
      final response = await http
          .patch(
            Uri.parse('$baseUrl/admin/settings'),
            headers: _headers,
            body: jsonEncode({
              'rainMode': rainMode,
              'rainExtraFee': rainExtraFee,
              'peakMode': peakMode,
              'peakExtraFee': peakExtraFee,
              'lateNightExtraFee': lateNightExtraFee,
              'standardDeliveryFee': standardDeliveryFee,
              'below100DeliveryFee': below100DeliveryFee,
            }),
          )
          .timeout(const Duration(seconds: 8));
      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        return data;
      }
      return {'success': false, 'message': data?['message'] ?? 'Failed to update settings'};
    } catch (e) {
      return {'success': false, 'message': e.toString().replaceAll('Exception: ', '')};
    }
  }

  Future<Map<String, dynamic>> getAdminDashboard() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/admin/dashboard'), headers: _headers)
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final data = _safeJsonDecode(response.body);
        if (data != null && data['success'] == true) {
          return data;
        }
      }
    } catch (_) {}

    // Dynamic aggregation from active store + fleet
    final liveOrders = await getAdminLiveOrders();
    final historyOrders = await getAdminRiderHistory();
    final riders = await getAdminRiders();

    final totalOrders = liveOrders.length + historyOrders.length;
    final deliveredOrders = historyOrders.where((o) => o.status == 'DELIVERED').toList();
    final cancelledOrders = historyOrders.where((o) => o.status == 'CANCELLED').toList();
    final totalRevenue = deliveredOrders.fold<int>(0, (sum, o) => sum + o.fare);
    final onlineRiders = riders.where((r) => r.isOnline).length;

    final cashRevenue = deliveredOrders
        .where((o) => o.paymentMode.toUpperCase() != 'UPI')
        .fold<int>(0, (sum, o) => sum + o.fare);
    final upiRevenue = deliveredOrders
        .where((o) => o.paymentMode.toUpperCase() == 'UPI')
        .fold<int>(0, (sum, o) => sum + o.fare);

    final now = DateTime.now();
    final todayDelivered = deliveredOrders.where((o) =>
        o.createdAt.year == now.year &&
        o.createdAt.month == now.month &&
        o.createdAt.day == now.day).toList();
    final todayRevenue = todayDelivered.fold<int>(0, (sum, o) => sum + o.fare);
    final todayCashRevenue = todayDelivered
        .where((o) => o.paymentMode.toUpperCase() != 'UPI')
        .fold<int>(0, (sum, o) => sum + o.fare);
    final todayUpiRevenue = todayDelivered
        .where((o) => o.paymentMode.toUpperCase() == 'UPI')
        .fold<int>(0, (sum, o) => sum + o.fare);

    return {
      'success': true,
      'stats': {
        'totalOrders': totalOrders,
        'liveOrdersCount': liveOrders.length,
        'deliveredOrdersCount': deliveredOrders.length,
        'cancelledOrdersCount': cancelledOrders.length,
        'totalRiders': riders.length,
        'onlineRidersCount': onlineRiders,
        'totalRevenue': totalRevenue,
        'cashRevenue': cashRevenue,
        'upiRevenue': upiRevenue,
        'todayOrdersCount': liveOrders.length + todayDelivered.length,
        'todayDeliveredCount': todayDelivered.length,
        'todayRevenue': todayRevenue,
        'todayCashRevenue': todayCashRevenue,
        'todayUpiRevenue': todayUpiRevenue,
      },
      'riders': riders.map((r) => {
        'id': r.id,
        'name': r.name,
        'phone': r.phone,
        'isOnline': r.isOnline,
        'totalDeliveries': r.totalDeliveries,
        'totalEarnings': r.totalEarnings,
      }).toList(),
    };
  }

  // Admin Live Orders (Never crashes; merges server pool and stored orders)
  Future<List<OrderModel>> getAdminLiveOrders() async {
    List<OrderModel> remoteOrders = [];

    // 1. Try remote dedicated endpoint
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/admin/live-orders'), headers: _headers)
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final data = _safeJsonDecode(response.body);
        if (data != null && data['orders'] is List) {
          for (final item in data['orders']) {
            final om = OrderModel.fromJson(item);
            remoteOrders.add(om);
            await PreferencesService.saveOrderToStore(item);
          }
        }
      }
    } catch (_) {}

    // 2. Fetch active pool from Render backend (/orders/pool/available)
    try {
      final poolRes = await http
          .get(Uri.parse('$baseUrl/orders/pool/available'), headers: _headers)
          .timeout(const Duration(seconds: 8));

      if (poolRes.statusCode == 200) {
        final poolData = _safeJsonDecode(poolRes.body);
        if (poolData != null && poolData['orders'] is List) {
          for (final item in poolData['orders']) {
            await PreferencesService.saveOrderToStore(item);
          }
        }
      }
    } catch (_) {}

    // 3. Merge with local persistent store
    final stored = await PreferencesService.getStoredOrders();
    final Map<String, OrderModel> map = {};

    for (final s in stored) {
      try {
        final om = OrderModel.fromJson(s);
        final key = om.id.isNotEmpty ? om.id : om.orderNumber;
        map[key] = om;
      } catch (_) {}
    }

    for (final ro in remoteOrders) {
      final key = ro.id.isNotEmpty ? ro.id : ro.orderNumber;
      map[key] = ro;
    }

    final live = map.values
        .where((o) => o.status != 'DELIVERED' && o.status != 'CANCELLED')
        .toList();

    live.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return live;
  }

  // Admin Rider History (Delivered & Cancelled closed orders)
  Future<List<OrderModel>> getAdminRiderHistory({
    String? riderId,
    String? status,
    String? timeRange,
    int? month,
    int? year,
  }) async {
    List<OrderModel> remoteOrders = [];

    try {
      final queryParams = <String, String>{};
      if (riderId != null && riderId.isNotEmpty) queryParams['riderId'] = riderId;
      if (status != null && status.isNotEmpty) queryParams['status'] = status;
      if (timeRange != null && timeRange.isNotEmpty) queryParams['timeRange'] = timeRange;
      if (month != null) queryParams['month'] = month.toString();
      if (year != null) queryParams['year'] = year.toString();

      final uri = Uri.parse('$baseUrl/admin/rider-history').replace(
        queryParameters: queryParams.isEmpty ? null : queryParams,
      );
      final response = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final data = _safeJsonDecode(response.body);
        if (data != null && data['orders'] is List) {
          for (final item in data['orders']) {
            final om = OrderModel.fromJson(item);
            remoteOrders.add(om);
            await PreferencesService.saveOrderToStore(item);
          }
        }
      }
    } catch (_) {}

    final stored = await PreferencesService.getStoredOrders();
    final Map<String, OrderModel> map = {};

    for (final s in stored) {
      try {
        final om = OrderModel.fromJson(s);
        final key = om.id.isNotEmpty ? om.id : om.orderNumber;
        map[key] = om;
      } catch (_) {}
    }

    for (final ro in remoteOrders) {
      final key = ro.id.isNotEmpty ? ro.id : ro.orderNumber;
      map[key] = ro;
    }

    var history = map.values
        .where((o) => o.status == 'DELIVERED' || o.status == 'CANCELLED')
        .toList();

    if (riderId != null && riderId != 'all') {
      history = history.where((o) => o.assignedRiderId == riderId).toList();
    }
    if (status != null && status != 'all') {
      history = history.where((o) => o.status == status).toList();
    }

    final now = DateTime.now();
    if (timeRange == 'today') {
      history = history.where((o) =>
          o.createdAt.year == now.year &&
          o.createdAt.month == now.month &&
          o.createdAt.day == now.day).toList();
    } else if (timeRange == 'yesterday') {
      final yesterday = now.subtract(const Duration(days: 1));
      history = history.where((o) =>
          o.createdAt.year == yesterday.year &&
          o.createdAt.month == yesterday.month &&
          o.createdAt.day == yesterday.day).toList();
    } else if (timeRange == 'week') {
      history = history.where((o) => now.difference(o.createdAt).inDays <= 7).toList();
    } else if (timeRange == 'month') {
      history = history.where((o) =>
          o.createdAt.year == now.year &&
          o.createdAt.month == now.month).toList();
    } else if (month != null && year != null) {
      history = history.where((o) =>
          o.createdAt.year == year &&
          o.createdAt.month == month).toList();
    }

    history.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return history;
  }

  // Admin All Riders List
  Future<List<RiderModel>> getAdminRiders() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/admin/riders'), headers: _headers)
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final data = _safeJsonDecode(response.body);
        if (data != null && data['success'] == true && data['riders'] is List) {
          return (data['riders'] as List).map((i) => RiderModel.fromJson(i)).toList();
        }
      }
    } catch (_) {}

    return [];
  }

  // Quick Action: Admin Order Milestone Simulator / Manual Override
  Future<void> adminAdvanceOrder(OrderModel order, String newStatus, {RiderModel? rider}) async {
    final stored = await PreferencesService.getStoredOrders();
    for (final s in stored) {
      if (s['_id'] == order.id || s['id'] == order.id || s['orderNumber'] == order.orderNumber) {
        s['status'] = newStatus;
        if (rider != null) {
          s['assignedRider'] = {
            '_id': rider.id,
            'name': rider.name,
            'phone': rider.phone,
          };
        }
        if (newStatus == 'DELIVERED') {
          s['completedAt'] = DateTime.now().toIso8601String();
        }
        await PreferencesService.saveOrderToStore(s);
        return;
      }
    }

    // If not in stored, create it
    final ordJson = {
      '_id': order.id,
      'orderNumber': order.orderNumber,
      'customerName': order.customerName,
      'customerPhone': order.customerPhone,
      'pickupPhone': order.pickupPhone,
      'dropPhone': order.dropPhone,
      'orderType': order.orderType,
      'category': order.category,
      'itemsList': order.itemsList,
      'pickupAddress': order.pickupAddress,
      'dropAddress': order.dropAddress,
      'status': newStatus,
      'assignedRider': rider != null ? {'_id': rider.id, 'name': rider.name, 'phone': rider.phone} : order.assignedRider,
      'deliveryPin': order.deliveryPin,
      'isOtpBypassed': order.isOtpBypassed,
      'fare': order.fare,
      'estimatedDistanceKm': order.estimatedDistanceKm,
      'createdAt': order.createdAt.toIso8601String(),
      if (newStatus == 'DELIVERED') 'completedAt': DateTime.now().toIso8601String(),
    };
    await PreferencesService.saveOrderToStore(ordJson);
  }

  // --- Notification Broadcast & Device Registration Engine ---

  /// Register or update device FCM token on the backend
  Future<bool> registerDeviceToken({
    required String fcmToken,
    String role = 'CUSTOMER',
    String? phone,
    String platform = 'android',
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/notifications/register'),
            headers: _headers,
            body: jsonEncode({
              'fcmToken': fcmToken,
              'role': role,
              'phone': phone,
              'platform': platform,
            }),
          )
          .timeout(const Duration(seconds: 8));

      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Toggle customer or rider notification preferences (ON / OFF)
  Future<bool> toggleNotificationPreference({
    required String fcmToken,
    required bool enabled,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/notifications/toggle'),
            headers: _headers,
            body: jsonEncode({
              'fcmToken': fcmToken,
              'enabled': enabled,
            }),
          )
          .timeout(const Duration(seconds: 8));

      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Send Targeted Push Notification Broadcast from Admin Console
  Future<Map<String, dynamic>> sendAdminBroadcast({
    required String adminPassword,
    required String target,
    required String title,
    required String message,
    String type = 'ANNOUNCEMENT',
    String? actionUrl,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/notifications/broadcast'),
            headers: _headers,
            body: jsonEncode({
              'adminPassword': adminPassword,
              'target': target,
              'title': title,
              'message': message,
              'type': type,
              'actionUrl': actionUrl,
            }),
          )
          .timeout(const Duration(seconds: 12));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null) {
        return data;
      }
      return {'success': false, 'message': data?['message'] ?? 'Failed to send broadcast'};
    } catch (e) {
      return {'success': false, 'message': e.toString()};
    }
  }

  /// Trigger Quick Alert to Customers: "Riders are Online Now (15 Min Delivery)"
  Future<Map<String, dynamic>> notifyRidersAvailable({
    required String adminPassword,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/notifications/riders-online-alert'),
            headers: _headers,
            body: jsonEncode({'adminPassword': adminPassword}),
          )
          .timeout(const Duration(seconds: 12));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null) {
        return data;
      }
      return {'success': false, 'message': data?['message'] ?? 'Failed to broadcast rider alert'};
    } catch (e) {
      return {'success': false, 'message': e.toString()};
    }
  }

  /// Fetch registered device counts and audience breakdown for Admin Broadcast Desk
  Future<Map<String, dynamic>> getNotificationStats() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/notifications/stats'), headers: _headers)
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        return Map<String, dynamic>.from(data['stats'] ?? {});
      }
      return {};
    } catch (_) {
      return {};
    }
  }

  /// Fetch recent broadcast announcements stored in DB for synchronization
  Future<List<Map<String, dynamic>>> getRecentBroadcasts({String target = 'ALL'}) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/notifications/broadcasts?target=$target'), headers: _headers)
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        return List<Map<String, dynamic>>.from(data['broadcasts'] ?? []);
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  /// Submit customer post-order feedback (Delivered or Cancelled)
  Future<Map<String, dynamic>> submitOrderFeedback({
    required String orderId,
    required int rating,
    required String comment,
    required String orderStatus,
    String? customerPhone,
    String? riderName,
    String? riderPhone,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/orders/$orderId/feedback'),
            headers: _headers,
            body: jsonEncode({
              'rating': rating,
              'comment': comment,
              'orderStatus': orderStatus,
              if (customerPhone != null && customerPhone.isNotEmpty) 'customerPhone': customerPhone,
              if (riderName != null && riderName.isNotEmpty) 'riderName': riderName,
              if (riderPhone != null && riderPhone.isNotEmpty) 'riderPhone': riderPhone,
            }),
          )
          .timeout(const Duration(seconds: 10));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 201 || response.statusCode == 200) {
        return data ?? {'success': true, 'message': 'Feedback received'};
      }
      return {'success': false, 'message': data?['message'] ?? 'Failed to submit feedback'};
    } catch (e) {
      return {'success': false, 'message': e.toString().replaceAll('Exception: ', '')};
    }
  }

  /// Fetch all customer feedbacks for Admin Console
  Future<List<Map<String, dynamic>>> getAdminFeedbacks() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/admin/feedbacks'), headers: _headers)
          .timeout(const Duration(seconds: 8));

      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['feedbacks'] is List) {
        return List<Map<String, dynamic>>.from(data['feedbacks']);
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  // ── STORE V2 API METHODS (UPI Scanner Rotation, Store Orders, Shop & Rider Lifecycle) ──

  Future<Map<String, dynamic>> getActiveUpiScanner() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/store/upi-scanner'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        return data;
      }
    } catch (_) {}
    return {
      'success': true,
      'scanner': {
        'index': 0,
        'id': 'zippo.mpm1@dummyupi',
        'label': 'ZIPPO UPI Scanner #1 (Primary)',
        'accountTag': 'Account 1 (0–9)',
      },
      'usedInSlot': 0,
      'maxPerSlot': 10,
    };
  }

  Future<Map<String, dynamic>> createStoreOrder(Map<String, dynamic> payload) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/store/orders'),
            headers: _headers,
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 12));
      final data = _safeJsonDecode(response.body);
      if ((response.statusCode == 201 || response.statusCode == 200) && data != null && data['success'] == true) {
        return data;
      }
      return {
        'success': false,
        'message': data?['message'] ?? 'Failed to place store order',
      };
    } catch (e) {
      return {'success': false, 'message': e.toString().replaceAll('Exception: ', '')};
    }
  }

  Future<Map<String, dynamic>> getShopAnalytics(String shopId) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/store/shops/$shopId/analytics'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        return data;
      }
    } catch (_) {}
    return {'success': false};
  }

  Future<Map<String, dynamic>> getShopOrders(String shopId) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/store/orders/shop/$shopId'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        return data;
      }
    } catch (_) {}
    return {'success': false, 'activeOrders': [], 'handoverHistory': []};
  }

  Future<Map<String, dynamic>> verifyShopPickupPin(String orderId, String shopId, String pickupPin, {bool bypass = false}) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/store/orders/$orderId/verify-pickup'),
            headers: _headers,
            body: jsonEncode({
              'shopId': shopId,
              'pickupPin': pickupPin,
              'bypass': bypass,
            }),
          )
          .timeout(const Duration(seconds: 10));
      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        return data;
      }
      return {'success': false, 'message': data?['message'] ?? 'Invalid Pickup PIN'};
    } catch (e) {
      return {'success': false, 'message': e.toString().replaceAll('Exception: ', '')};
    }
  }

  Future<void> registerShopFcmToken(String shopId, String fcmToken) async {
    try {
      await http
          .post(
            Uri.parse('$baseUrl/store/shops/$shopId/fcm-token'),
            headers: _headers,
            body: jsonEncode({'fcmToken': fcmToken}),
          )
          .timeout(const Duration(seconds: 6));
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> getRiderStorePool() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/store/orders/rider/pool'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['orders'] is List) {
        return List<Map<String, dynamic>>.from(data['orders']);
      }
    } catch (_) {}
    return [];
  }

  Future<List<Map<String, dynamic>>> getRiderActiveStoreOrders(String riderId) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/store/orders/rider/$riderId/active'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null) {
        if (data['orders'] is List) {
          return List<Map<String, dynamic>>.from(
            (data['orders'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)),
          );
        }
        if (data['order'] != null) {
          return [Map<String, dynamic>.from(data['order'])];
        }
      }
    } catch (_) {}
    return [];
  }

  Future<Map<String, dynamic>?> getRiderActiveStoreOrder(String riderId) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/store/orders/rider/$riderId/active'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['order'] != null) {
        return Map<String, dynamic>.from(data['order']);
      }
    } catch (_) {}
    return null;
  }

  Future<List<Map<String, dynamic>>> getRiderStoreHistory(String riderId, {String? phone}) async {
    try {
      final safeId = riderId.trim().isNotEmpty ? riderId.trim() : 'by-phone';
      final qp = (phone != null && phone.isNotEmpty) ? '?phone=${Uri.encodeComponent(phone)}' : '';
      final response = await http
          .get(Uri.parse('$baseUrl/store/orders/rider/$safeId/history$qp'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['orders'] is List) {
        return List<Map<String, dynamic>>.from(data['orders']);
      }
    } catch (_) {}
    return [];
  }

  Future<Map<String, dynamic>> claimStoreOrder(
    String orderId,
    String riderId, {
    String? riderName,
    String? riderPhone,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/store/orders/$orderId/claim'),
            headers: _headers,
            body: jsonEncode({
              'riderId': riderId,
              if (riderName != null) 'riderName': riderName,
              if (riderPhone != null) 'riderPhone': riderPhone,
            }),
          )
          .timeout(const Duration(seconds: 10));
      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        return data;
      }
      return {'success': false, 'message': data?['message'] ?? 'Could not claim order'};
    } catch (e) {
      return {'success': false, 'message': e.toString().replaceAll('Exception: ', '')};
    }
  }

  Future<Map<String, dynamic>> markStoreOrderPickedByRider(String orderId) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/store/orders/$orderId/rider-pickup'),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 10));
      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        return data;
      }
      return {'success': false, 'message': data?['message'] ?? 'Could not mark item picked'};
    } catch (e) {
      return {'success': false, 'message': e.toString().replaceAll('Exception: ', '')};
    }
  }

  Future<Map<String, dynamic>> completeStoreOrder(
    String orderId, {
    String? deliveryPin,
    bool bypass = false,
    String? paymentMethod,
    String? riderId,
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/store/orders/$orderId/complete'),
            headers: _headers,
            body: jsonEncode({
              if (deliveryPin != null) 'deliveryPin': deliveryPin,
              'bypass': bypass,
              if (paymentMethod != null) 'paymentMethod': paymentMethod,
              if (riderId != null) 'riderId': riderId,
            }),
          )
          .timeout(const Duration(seconds: 10));
      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        return data;
      }
      return {'success': false, 'message': data?['message'] ?? 'Invalid Delivery PIN'};
    } catch (e) {
      return {'success': false, 'message': e.toString().replaceAll('Exception: ', '')};
    }
  }

  Future<Map<String, dynamic>?> getStoreOrderById(String orderId) async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/store/orders/$orderId'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['order'] != null) {
        return Map<String, dynamic>.from(data['order']);
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>> cancelStoreOrder(String orderId) async {
    try {
      final response = await http
          .post(
            Uri.parse('$baseUrl/store/orders/$orderId/cancel'),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 10));
      final data = _safeJsonDecode(response.body);
      if (response.statusCode == 200 && data != null && data['success'] == true) {
        return data;
      }
      return {'success': false, 'message': data?['message'] ?? 'Cannot cancel order'};
    } catch (e) {
      return {'success': false, 'message': e.toString().replaceAll('Exception: ', '')};
    }
  }
}
