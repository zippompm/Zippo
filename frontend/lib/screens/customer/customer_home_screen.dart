import 'dart:math' as math;
import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../../config/constants.dart';
import '../../models/order_model.dart';
import '../../models/rider_model.dart';
import '../../services/api_service.dart';
import '../../services/location_service.dart';
import '../../services/preferences_service.dart';
import '../../services/notification_service.dart';
import '../../widgets/legal_warning_banner.dart';
import '../admin/admin_login_screen.dart';
import '../admin/admin_shell_screen.dart';
import '../intro/zippo_landing_intro_screen.dart';
import '../../models/store_v2_data.dart';
import '../shop/shop_portal_screen.dart';

class CustomerHomeScreen extends StatefulWidget {
  const CustomerHomeScreen({Key? key}) : super(key: key);

  @override
  State<CustomerHomeScreen> createState() => _CustomerHomeScreenState();
}

class _CustomerHomeScreenState extends State<CustomerHomeScreen> {
  final ApiService _apiService = ApiService();

  // Top App Perspective Switcher ('customer' | 'rider' | 'inspector')
  String _currentViewMode = 'customer';

  // Customer Form State (First Buy For Me, Next Pick and Deliver)
  String _activeTab = 'buy'; // 'buy' | 'pickup'
  int _activeRidersCount = 0;
  bool _isLoadingRiders = false;
  Timer? _pollingTimer;

  // Contact Inputs (Stored Locally)
  final TextEditingController _primaryPhoneCtrl = TextEditingController();
  final TextEditingController _pickupPhoneCtrl = TextEditingController();
  final TextEditingController _dropPhoneCtrl = TextEditingController();

  // Pickup & Drop Inputs
  final TextEditingController _pickupAddressCtrl = TextEditingController();
  final TextEditingController _dropAddressCtrl = TextEditingController();

  // Buy For Me Inputs
  final TextEditingController _buyShopCtrl = TextEditingController();
  final TextEditingController _buyListCtrl = TextEditingController();
  final TextEditingController _buyDropCtrl = TextEditingController();
  final TextEditingController _customBuyItemCtrl = TextEditingController();

  // Custom Item Input
  final TextEditingController _customItemCtrl = TextEditingController();

  String _selectedCategory = 'Medicines';
  String _selectedCategoryLabel = '💊 Medicine';
  String _selectedBuyCategory = 'Meat';
  String _selectedBuyCategoryLabel = '🥩 Fresh Meat';
  String _selectedStoreCategory = 'Rice Shop';
  String _selectedStoreShop = 'Bismillah Rice & Provision';

  // ── Store V2 Reactive State (matching try.html exactly) ─────────────
  String? _storeSelectedCategory;
  String? _storeSelectedShopId;
  String? _freshMeatSelectedType; // null = show all; 'Chicken', 'Mutton', 'Fish', 'Beef'
  String? _stationarySelectedType; // null = show all; 'Notebooks', 'Pens & Writing', 'Exam & Geometry', 'Craft & Xerox'
  String? _shopSelectedSubCategory; // null = show all; subcategory for partner shops
  List<ShopOffer> _activeOffers = [];
  ShopOffer? _activeOpenedOffer;
  List<String> _disabledCategories = ['Grocery'];
  String _storeSearchQuery = '';

  bool _isCategoryDisabled(String category) {
    final clean = category.trim().toLowerCase();
    return _disabledCategories.any((c) => c.trim().toLowerCase() == clean);
  }
  String _activeBottomNavTab = 'delivery'; // 'delivery' | 'history' | 'pickup'
  bool _isBottomNavVisible = true;
  double? _storeDropLat;
  double? _storeDropLng;
  final TextEditingController _storeSearchCtrl = TextEditingController();
  final ScrollController _shopCatalogScrollCtrl = ScrollController();

  void _resetShopCatalogScroll({bool animate = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_shopCatalogScrollCtrl.hasClients) {
        if (animate && _shopCatalogScrollCtrl.offset > 0) {
          _shopCatalogScrollCtrl.animateTo(
            0.0,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          );
        } else {
          _shopCatalogScrollCtrl.jumpTo(0.0);
        }
      }
    });
  }
  final Map<String, String> _storeSelectedWeights = {};
  final Map<String, Map<String, dynamic>> _storeCartItems = {};
  String? _storeCartShopId;
  String? _storeCartShopName;
  List<StoreShopItem> _storeShops = StoreV2Data.initial14Shops;
  bool _rainModeEnabled = false;
  int _rainExtraFee = 15;
  bool _peakModeEnabled = false;
  int _peakExtraFee = 10;
  int _lateNightExtraFee = 10;
  int _standardDeliveryFee = 24;
  int _below100DeliveryFee = 34;
  bool _isSenderMe = true;
  bool _isReceiverMe = false;
  bool _isUrgent = false;
  bool _isPlacingOrder = false;

  // Active Order (for live tracking modal & multi-order persistence)
  OrderModel? _activeOrder;
  List<OrderModel> _customerActiveOrders = [];
  String? _activeStoreOrderDbId;
  bool _showTrackingModal = false;
  bool _showNotificationDrawer = false;

  // WhatsApp Share Dialog
  String? _pendingWhatsAppText;

  // Rider View State
  bool _isRiderLoggedIn = false;
  RiderModel? _loggedInRider;
  final TextEditingController _riderLoginPhoneCtrl = TextEditingController();
  final TextEditingController _riderLoginPasswordCtrl = TextEditingController();
  bool _obscureRiderPassword = true;
  DateTime? _lastShieldTap;
  bool _isRiderOnline = true;
  bool _isRiderHeaderCompact = false;
  bool _isRiderLoading = false;
  List<OrderModel> _riderPoolOrders = [];
  List<Map<String, dynamic>> _riderStorePoolOrders = [];
  Map<String, dynamic>? _riderActiveStoreOrder;
  List<Map<String, dynamic>> _riderActiveStoreOrders = [];
  OrderModel? _riderActiveTrip;
  List<OrderModel> _riderActiveTrips = [];
  final TextEditingController _riderOtpCtrl = TextEditingController();
  String _riderTab = 'active'; // 'active' | 'completed'
  String _closingPaymentMode = 'Cash'; // 'Cash' | 'UPI'
  List<Map<String, dynamic>> _riderCompletedTrips = [];
  final Set<String> _expandedOrderIds = {};
  List<Map<String, dynamic>> _inAppNotifications = [];
  bool get _hasUnreadNotifications => _inAppNotifications.any((n) => n['isRead'] == false || n['isRead'] == null);

  // ── Address autocomplete state ─────────────────────────────────────
  List<PlaceSuggestion> _pickupSuggestions = [];
  List<PlaceSuggestion> _dropSuggestions = [];
  List<PlaceSuggestion> _buyDropSuggestions = [];
  bool _isSearchingPickup = false;
  bool _isSearchingDrop = false;
  bool _isSearchingBuyDrop = false;
  bool _isGpsLoading = false;
  bool _isAutoLocating = false;
  String _gpsTarget = '';
  Timer? _pickupDebounce;
  Timer? _dropDebounce;
  Timer? _buyDropDebounce;
  Timer? _undoSnackBarTimer;


  @override
  void initState() {
    super.initState();
    NotificationService().ensureDeviceRegistered(role: 'CUSTOMER');
    NotificationService.onNotificationCountChanged.addListener(_onRemoteNotificationReceived);
    _loadStoredPreferences();
    _fetchLiveActiveRiders();
    _initStoreShopsWithCache();
    _autoFetchCurrentLocation();

    _pollingTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _fetchLiveActiveRiders();
      if (_currentViewMode == 'rider' && _isRiderLoggedIn) {
        if (_isRiderOnline) _fetchRiderPool();
        if (_riderActiveTrip != null) _refreshRiderActiveTrip();
      }
      if (_activeOrder != null && _showTrackingModal) {
        _refreshActiveOrder();
      }
    });
  }

  void _onRemoteNotificationReceived() async {
    final notifs = await PreferencesService.getInAppNotifications();
    if (mounted) {
      setState(() => _inAppNotifications = notifs);
      if (_activeOrder != null) {
        _refreshActiveOrder();
      }
      if (_currentViewMode == 'rider' && _isRiderLoggedIn && _riderActiveTrip != null) {
        _refreshRiderActiveTrip();
      }
    }
  }

  @override
  void dispose() {
    NotificationService.onNotificationCountChanged.removeListener(_onRemoteNotificationReceived);
    _pollingTimer?.cancel();
    _pickupDebounce?.cancel();
    _dropDebounce?.cancel();
    _buyDropDebounce?.cancel();
    _undoSnackBarTimer?.cancel();
    _primaryPhoneCtrl.dispose();
    _pickupPhoneCtrl.dispose();
    _dropPhoneCtrl.dispose();
    _pickupAddressCtrl.dispose();
    _dropAddressCtrl.dispose();
    _buyShopCtrl.dispose();
    _buyListCtrl.dispose();
    _buyDropCtrl.dispose();
    _customBuyItemCtrl.dispose();
    _customItemCtrl.dispose();
    _riderLoginPhoneCtrl.dispose();
    _riderOtpCtrl.dispose();
    _shopCatalogScrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _initStoreShopsWithCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cachedJson = prefs.getString('cached_store_shops_v2');
      if (cachedJson != null && cachedJson.isNotEmpty) {
        final List<dynamic> decoded = jsonDecode(cachedJson);
        final cachedShops = decoded
            .map((s) => StoreShopItem.fromJson(s as Map<String, dynamic>))
            .toList();
        if (cachedShops.isNotEmpty && mounted) {
          setState(() {
            _storeShops = cachedShops;
          });
        }
      }
    } catch (_) {}

    // Stale-While-Revalidate: fetch fresh catalog & offers from backend in background
    _syncLiveShopsFromBackend();
    _syncLiveOffersFromBackend();
  }

  Future<void> _syncLiveOffersFromBackend() async {
    try {
      final uri = Uri.parse('${AppConstants.apiBaseUrl}/store/offers');
      final res = await http.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['success'] == true && data['offers'] is List && mounted) {
          final parsed = (data['offers'] as List)
              .map((o) => ShopOffer.fromJson(Map<String, dynamic>.from(o as Map)))
              .toList();
          setState(() => _activeOffers = parsed);
        }
      }
    } catch (_) {
      // Keep existing offers if offline
    }
  }

  Future<void> _syncLiveShopsFromBackend() async {
    try {
      final uri = Uri.parse('${AppConstants.apiBaseUrl}/store/shops');
      final res = await http.get(uri).timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['success'] == true && data['shops'] is List) {
          final liveShops = (data['shops'] as List)
              .map((s) => StoreShopItem.fromJson(s as Map<String, dynamic>))
              .toList();
          final ds = data['deliverySettings'];

          if (liveShops.isNotEmpty && mounted) {
            setState(() {
              _storeShops = liveShops;
              if (ds is Map) {
                _rainModeEnabled = ds['rainMode'] == true;
                _rainExtraFee = (ds['rainExtraFee'] as num?)?.toInt() ?? 15;
                _peakModeEnabled = ds['peakMode'] == true;
                _peakExtraFee = (ds['peakExtraFee'] as num?)?.toInt() ?? 10;
                _lateNightExtraFee = (ds['lateNightExtraFee'] as num?)?.toInt() ?? 10;
                _standardDeliveryFee = (ds['standardDeliveryFee'] as num?)?.toInt() ?? 24;
                _below100DeliveryFee = (ds['below100DeliveryFee'] as num?)?.toInt() ?? 34;
                if (ds['disabledCategories'] is List) {
                  _disabledCategories = (ds['disabledCategories'] as List).map((e) => e.toString()).toList();
                }
              }
            });

            // Cache to disk for instant 0ms launch next time
            final prefs = await SharedPreferences.getInstance();
            prefs.setString('cached_store_shops_v2', jsonEncode(data['shops']));
          }
        }
      }
    } catch (_) {
      // Offline fallback: automatically retains cachedShops or StoreV2Data.initial14Shops
    }
  }

  Future<void> _loadStoredPreferences() async {
    final notifs = await PreferencesService.getInAppNotifications();
    if (mounted) setState(() => _inAppNotifications = notifs);
    try {
      final remoteBroadcasts = await _apiService.getRecentBroadcasts();
      if (remoteBroadcasts.isNotEmpty) {
        await PreferencesService.syncRemoteBroadcasts(remoteBroadcasts);
        final syncedNotifs = await PreferencesService.getInAppNotifications();
        if (mounted) setState(() => _inAppNotifications = syncedNotifs);
      }
    } catch (_) {}
    // Keep primary phone empty by default unless user inputs it
    _syncPhoneCheckboxes();

    final lastRole = await PreferencesService.getLastViewMode();
    final isAdmin = await PreferencesService.isAdminLoggedIn();
    if (isAdmin && lastRole == 'admin') {
      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const AdminShellScreen()),
        );
        return;
      }
    }
    final riderSession = await PreferencesService.getRiderSession();
    if (riderSession['id'] != null && riderSession['id']!.isNotEmpty) {
      final cachedRider = RiderModel(
        id: riderSession['id']!,
        name: riderSession['name'] ?? 'ZIPPO Rider',
        phone: riderSession['phone'] ?? '',
        isOnline: true,
        totalDeliveries: 0,
        totalEarnings: 0,
      );
      setState(() {
        _loggedInRider = cachedRider;
        _isRiderLoggedIn = true;
        _isRiderOnline = true;
        if (lastRole == 'rider') {
          _currentViewMode = 'rider';
        }
      });
      try {
        final rider = await _apiService.getRiderProfile(riderSession['id']!);
        if (mounted) {
          setState(() {
            _loggedInRider = rider;
            _isRiderOnline = rider.isOnline;
          });
        }
      } catch (_) {}
    }

    // Load only real completed trips (no fake/sample trips)
    final savedTrips = await PreferencesService.getRiderCompletedTrips();
    final realTrips = savedTrips
        .map((str) {
          try {
            return jsonDecode(str) as Map<String, dynamic>;
          } catch (_) {
            return null;
          }
        })
        .where((t) =>
            t != null &&
            t['orderNumber'] != 'MPM-261028-4102' &&
            t['orderNumber'] != 'MPM-261027-1892')
        .cast<Map<String, dynamic>>()
        .toList();

    setState(() {
      _riderCompletedTrips = realTrips;
    });

    // Recover Customer and Rider active orders on launch
    await _recoverCustomerActiveOrder();
    if (_loggedInRider != null) {
      await _recoverRiderActiveTrip();
    }
  }

  // Active Order Persistence & Multi-Order Recovery from Backend
  Future<void> _recoverCustomerActiveOrder() async {
    try {
      final List<OrderModel> recovered = [];
      final phone = _primaryPhoneCtrl.text.trim();
      if (phone.isNotEmpty) {
        final v1Active = await _apiService.getCustomerActiveOrders(phone);
        recovered.addAll(v1Active.where((o) => !o.isDelivered && !o.isCancelled));
      }

      final cachedOrderId = await PreferencesService.getCustomerActiveOrderId();
      if (cachedOrderId != null && cachedOrderId.isNotEmpty) {
        final already = recovered.any((o) => o.id == cachedOrderId);
        if (!already) {
          try {
            final order = await _apiService.getOrderById(cachedOrderId);
            if (!order.isDelivered && !order.isCancelled) {
              recovered.add(order);
            } else {
              await PreferencesService.clearCustomerActiveOrderId();
            }
          } catch (_) {
            await PreferencesService.clearCustomerActiveOrderId();
          }
        }
      }

      if (!mounted) return;
      if (recovered.isNotEmpty) {
        await PreferencesService.saveCustomerActiveOrderId(recovered.first.id);
        setState(() {
          _customerActiveOrders = recovered;
          _activeOrder = recovered.first;
          _showTrackingModal = true;
        });
      } else {
        await PreferencesService.clearCustomerActiveOrderId();
        setState(() {
          _customerActiveOrders = [];
          _activeOrder = null;
          _showTrackingModal = false;
        });
      }
    } catch (_) {}
  }

  Future<void> _recoverRiderActiveTrip() async {
    if (_loggedInRider == null) return;
    try {
      final results = await Future.wait([
        _apiService.getRiderActiveOrders(_loggedInRider!.id),
        _apiService.getRiderActiveStoreOrders(_loggedInRider!.id),
      ]);
      final v1Trips = (results[0] as List<OrderModel>)
          .where((o) => !o.isDelivered && !o.isCancelled)
          .toList();
      final v2Trips = (results[1] as List<Map<String, dynamic>>)
          .where((so) => so['status'] != 'DELIVERED' && so['status'] != 'CANCELLED')
          .toList();

      if (v1Trips.isNotEmpty) {
        await PreferencesService.saveRiderActiveOrderId(v1Trips.first.id);
      } else {
        await PreferencesService.clearRiderActiveOrderId();
      }

      if (mounted) {
        setState(() {
          _riderActiveTrips = v1Trips;
          _riderActiveTrip = v1Trips.isNotEmpty ? v1Trips.first : null;
          _riderActiveStoreOrders = v2Trips;
          _riderActiveStoreOrder = v2Trips.isNotEmpty ? v2Trips.first : null;
          if (v1Trips.isNotEmpty || v2Trips.isNotEmpty) {
            _currentViewMode = 'rider';
            _riderTab = 'active';
          }
        });
      }
    } catch (_) {}
  }

  Future<void> _refreshRiderActiveTrip() async {
    if (_riderActiveTrip == null || _loggedInRider == null) return;
    try {
      final updated = await _apiService.getOrderById(_riderActiveTrip!.id);
      if (mounted) {
        if (updated.isDelivered || updated.isCancelled) {
          await PreferencesService.clearRiderActiveOrderId();
          setState(() => _riderActiveTrip = null);
        } else {
          setState(() => _riderActiveTrip = updated);
        }
      }
    } catch (e) {
      if (e.toString().contains('Order not found')) {
        await PreferencesService.clearRiderActiveOrderId();
        if (mounted) {
          setState(() => _riderActiveTrip = null);
        }
      }
    }
  }

  void _syncPhoneCheckboxes() {
    final pPhone = _primaryPhoneCtrl.text.trim();
    if (_isSenderMe) _pickupPhoneCtrl.text = pPhone;
    if (_isReceiverMe) _dropPhoneCtrl.text = pPhone;
  }

  Future<void> _fetchLiveActiveRiders() async {
    try {
      final count = await _apiService.getActiveRidersCount();
      if (mounted) {
        if (_activeRidersCount != count) setState(() => _activeRidersCount = count);
      }
    } catch (_) {}
  }

  bool get _isCrossZone {
    final drop = (_activeTab == 'pickup' ? _dropAddressCtrl.text : _buyDropCtrl.text).toLowerCase();
    return drop.contains('palayamkottai') ||
        drop.contains('junction') ||
        drop.contains('high ground');
  }

  int _calculateFare() {
    int fare = AppConstants.baseFare; // ₹30
    if (_isCrossZone) fare += 20; // +₹20 Cross-Zone Surcharge
    if (_isUrgent) fare += AppConstants.urgentSurcharge; // +₹15
    return fare;
  }

  Future<void> _autoFetchCurrentLocation() async {
    if (_buyDropCtrl.text.trim().isNotEmpty) return;
    if (mounted) setState(() => _isAutoLocating = true);
    try {
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }
      Position? position;
      try {
        position = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.medium,
          timeLimit: const Duration(seconds: 8),
        );
      } catch (_) {
        position = await Geolocator.getLastKnownPosition();
      }
      if (position == null) return;

      final addressText = await LocationService.reverseGeocode(
        position.latitude,
        position.longitude,
      );
      if (!mounted) return;
      if (_buyDropCtrl.text.trim().isEmpty) {
        setState(() {
          _buyDropCtrl.text = addressText;
          if (_dropAddressCtrl.text.trim().isEmpty) {
            _dropAddressCtrl.text = addressText;
          }
          _storeDropLat = position!.latitude;
          _storeDropLng = position.longitude;
        });
      }
    } catch (_) {
      // Fail silently on auto-locate; fallback label remains shown
    } finally {
      if (mounted) setState(() => _isAutoLocating = false);
    }
  }

  Future<void> _detectCurrentGPS(String target) async {
    setState(() {
      _isGpsLoading = true;
      _gpsTarget = target;
    });
    try {
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Location permission denied. Please enable in Settings.'),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
        return;
      }

      Position? position;
      try {
        position = await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.high,
          timeLimit: const Duration(seconds: 10),
        );
      } catch (_) {
        position = await Geolocator.getLastKnownPosition();
      }
      if (position == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not detect GPS location. Please turn on Location Services.'),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
        return;
      }

      final pos = position;

      final addressText = await LocationService.reverseGeocode(
        pos.latitude,
        pos.longitude,
      );

      if (!mounted) return;
      setState(() {
        if (target == 'pickup') {
          _pickupAddressCtrl.text = addressText;
          _pickupSuggestions = [];
        } else if (target == 'drop') {
          _dropAddressCtrl.text = addressText;
          _dropSuggestions = [];
        } else if (target == 'buyDrop' || target == 'storeDrop') {
          _dropAddressCtrl.text = addressText;
          _buyDropCtrl.text = addressText;
          _buyDropSuggestions = [];
          _storeDropLat = pos.latitude;
          _storeDropLng = pos.longitude;
        }
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle, color: Colors.white, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'GPS: $addressText',
                  style: const TextStyle(fontSize: 12),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          backgroundColor: const Color(0xFF059669),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          margin: const EdgeInsets.all(12),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('GPS Error: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isGpsLoading = false;
          _gpsTarget = '';
        });
      }
    }
  }

  // ── Address autocomplete search handlers ──
  void _onPickupAddressChanged(String query) {
    _pickupDebounce?.cancel();
    if (query.trim().length < 3) {
      setState(() {
        _pickupSuggestions = [];
        _isSearchingPickup = false;
      });
      return;
    }
    setState(() => _isSearchingPickup = true);
    _pickupDebounce = Timer(const Duration(milliseconds: 450), () async {
      final results = await LocationService.searchPlaces(query);
      if (mounted) {
        setState(() {
          _pickupSuggestions = results;
          _isSearchingPickup = false;
        });
      }
    });
  }

  void _onDropAddressChanged(String query) {
    _dropDebounce?.cancel();
    if (query.trim().length < 3) {
      setState(() {
        _dropSuggestions = [];
        _isSearchingDrop = false;
      });
      return;
    }
    setState(() => _isSearchingDrop = true);
    _dropDebounce = Timer(const Duration(milliseconds: 450), () async {
      final results = await LocationService.searchPlaces(query);
      if (mounted) {
        setState(() {
          _dropSuggestions = results;
          _isSearchingDrop = false;
        });
      }
    });
  }

  void _onBuyDropAddressChanged(String query) {
    _buyDropDebounce?.cancel();
    if (query.trim().length < 3) {
      setState(() {
        _buyDropSuggestions = [];
        _isSearchingBuyDrop = false;
      });
      return;
    }
    setState(() => _isSearchingBuyDrop = true);
    _buyDropDebounce = Timer(const Duration(milliseconds: 450), () async {
      final results = await LocationService.searchPlaces(query);
      if (mounted) {
        setState(() {
          _buyDropSuggestions = results;
          _isSearchingBuyDrop = false;
        });
      }
    });
  }

  Widget _buildQuickLocalityChips({required Function(String) onSelect}) {
    final quickPlaces = [
      {'label': 'Kodimaram (கொடிமரம்)', 'full': 'Kodimaram Main Road, Melapalayam, Tirunelveli - 627005'},
      {'label': 'Anna Street (அண்ணா தெரு)', 'full': 'Anna Street, Melapalayam, Tirunelveli - 627005'},
      {'label': 'Bazaar Road (பஜார்)', 'full': 'Bazaar Main Road, Melapalayam, Tirunelveli - 627005'},
      {'label': 'Periya Theru (பெரிய தெரு)', 'full': 'Periya Theru (Big Street), Melapalayam, Tirunelveli - 627005'},
      {'label': 'Uzhavar Sandhai', 'full': 'Uzhavar Sandhai, Market Road, Melapalayam, Tirunelveli - 627005'},
      {'label': 'Hameempuram 4th St', 'full': 'Hameempuram 4th Street, Melapalayam, Tirunelveli - 627005'},
      {'label': 'Rahmath Nagar', 'full': 'Rahmath Nagar Main Road, Melapalayam, Tirunelveli - 627005'},
      {'label': 'Kurichi (குறிச்சி)', 'full': 'Kurichi Road, Melapalayam, Tirunelveli - 627005'},
      {'label': 'Al Ameen Nagar', 'full': 'Al Ameen Nagar, Melapalayam, Tirunelveli - 627005'},
      {'label': 'Jinnah Nagar', 'full': 'Jinnah Nagar, Melapalayam, Tirunelveli - 627005'},
      {'label': 'Shifa Hospital', 'full': 'Shifa Hospital, Main Road, Melapalayam, Tirunelveli - 627005'},
      {'label': 'Chinna Theru', 'full': 'Chinna Theru, Melapalayam, Tirunelveli - 627005'},
    ];

    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'QUICK SELECT LOCAL AREA (எளிதாக தேர்ந்தெடுக்க):',
            style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF64748B), letterSpacing: 0.3),
          ),
          const SizedBox(height: 5),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: quickPlaces.map((p) {
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InkWell(
                    onTap: () => onSelect(p['full']!),
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.place_outlined, size: 10, color: Color(0xFF6B926A)),
                          const SizedBox(width: 4),
                          Text(
                            p['label']!,
                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF334155)),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAddressSuggestionList({
    required List<PlaceSuggestion> suggestions,
    required bool isSearching,
    required void Function(PlaceSuggestion) onSelect,
  }) {
    if (isSearching) {
      return Container(
        margin: const EdgeInsets.only(top: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Row(
          children: const [
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF76C457)),
            ),
            SizedBox(width: 8),
            Text('Searching nearby Melapalayam places...', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
          ],
        ),
      );
    }
    if (suggestions.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(top: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFCBD5E1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Column(
          children: suggestions.take(4).map((s) {
            return InkWell(
              onTap: () => onSelect(s),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.location_on_outlined, size: 14, color: Color(0xFF76C457)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.displayName,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Color(0xFF0F172A)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            s.fullAddress,
                            style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  void _showNoRidersAvailableOrderDialog() {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                color: Color(0xFFFEF2F2),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.two_wheeler_outlined, color: Color(0xFFDC2626), size: 22),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'No Rider Available Now',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'தற்போது ரைடர்கள் யாரும் ஆன்லைனில் இல்லை.',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFFDC2626)),
            ),
            const SizedBox(height: 6),
            const Text(
              'No rider is currently available. Please wait until a rider becomes available before placing your order.',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A), height: 1.4),
            ),
            const SizedBox(height: 4),
            const Text(
              'ரைடர் வந்தவுடன் உங்கள் ஆர்டர் விரைவாக டெலிவரி செய்யப்படும். ஆர்டர் தொடர்பான விபரங்களுக்கு அழைக்கவும்:',
              style: TextStyle(fontSize: 11, color: Color(0xFF64748B), height: 1.3),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.phone, size: 14, color: Color(0xFF6B926A)),
                          label: const Text('6379329930', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF6B926A))),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color(0xFF86EFAC)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(vertical: 8),
                          ),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _launchPhone('6379329930');
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.phone, size: 14, color: Color(0xFF6B926A)),
                          label: const Text('7639483476', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF6B926A))),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color(0xFF86EFAC)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(vertical: 8),
                          ),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _launchPhone('7639483476');
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Wait & Try Later', style: TextStyle(color: Color(0xFF64748B), fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.refresh_rounded, size: 14),
                  label: const Text('Check Again'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF6B926A),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await _fetchLiveActiveRiders();
                    if (_activeRidersCount > 0) {
                      _placeCustomerOrder();
                    } else {
                      if (mounted) _showNoRidersAvailableOrderDialog();
                    }
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _placeCustomerOrder() async {
    final phone = _primaryPhoneCtrl.text.trim();
    final pickupPhone = _pickupPhoneCtrl.text.trim();
    final dropPhone = _dropPhoneCtrl.text.trim();

    // 1. Phone number validation (at least one valid 10-digit number is mandatory)
    final effectivePhone = phone.isNotEmpty ? phone : (pickupPhone.isNotEmpty ? pickupPhone : dropPhone);
    if (effectivePhone.length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⚠️ Please enter a valid 10-digit Phone Number (கைபேசி எண் உள்ளிடவும்)'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    // Associate customer phone with device FCM token seamlessly
    await NotificationService().ensureDeviceRegistered(role: 'CUSTOMER', phone: effectivePhone);

    final isBuy = _activeTab == 'buy';

    // 2. Validate Pickup & Drop required fields
    if (!isBuy) {
      if (_pickupAddressCtrl.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('⚠️ Please enter Pickup Address (பொருளை எடுக்கும் இடம் உள்ளிடவும்)'),
            backgroundColor: Colors.redAccent,
          ),
        );
        return;
      }

      if (_dropAddressCtrl.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('⚠️ Please enter Drop Address (பொருளை சேர்க்கும் இடம் உள்ளிடவும்)'),
            backgroundColor: Colors.redAccent,
          ),
        );
        return;
      }

      if (_selectedCategory == 'Custom' && _customItemCtrl.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('⚠️ Please enter Item Details (பொருட்கள் விபரம் உள்ளிடவும்)'),
            backgroundColor: Colors.redAccent,
          ),
        );
        return;
      }
    } else {
      // 3. Validate Buy For Me required fields
      if (_buyShopCtrl.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('⚠️ Please enter Shop Name / Location (கடை பெயர் / இடம் உள்ளிடவும்)'),
            backgroundColor: Colors.redAccent,
          ),
        );
        return;
      }

      if (_selectedBuyCategory == 'Others' &&
          _customBuyItemCtrl.text.trim().isEmpty &&
          _buyListCtrl.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('⚠️ Please specify item details manually (பொருள் விபரங்கள் உள்ளிடவும்)'),
            backgroundColor: Colors.redAccent,
          ),
        );
        return;
      }

      if (_buyListCtrl.text.trim().isEmpty && _customBuyItemCtrl.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('⚠️ Please enter Items to Buy (வாங்க வேண்டிய பொருட்கள் உள்ளிடவும்)'),
            backgroundColor: Colors.redAccent,
          ),
        );
        return;
      }

      if (_buyDropCtrl.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('⚠️ Please enter Delivery Address (சேர்க்க வேண்டிய இடம் உள்ளிடவும்)'),
            backgroundColor: Colors.redAccent,
          ),
        );
        return;
      }
    }

    // 4. Pre-Order Placement Rider Availability Guard
    // Check if any rider is online right now before accepting order
    int availableRiders = _activeRidersCount;
    try {
      final freshCount = await _apiService.getActiveRidersCount();
      availableRiders = freshCount;
      if (mounted) setState(() => _activeRidersCount = freshCount);
    } catch (_) {}

    if (availableRiders <= 0) {
      if (!mounted) return;
      _showNoRidersAvailableOrderDialog();
      return;
    }

    setState(() => _isPlacingOrder = true);

    try {
      String? token;
      try {
        token = await NotificationService().getCachedOrFreshToken();
      } catch (_) {
        token = null;
      }

      final itemDesc = isBuy
          ? (_selectedBuyCategory == 'Others' && _customBuyItemCtrl.text.trim().isNotEmpty
              ? '${_customBuyItemCtrl.text.trim()} - ${_buyListCtrl.text.trim()}'
              : _buyListCtrl.text.trim())
          : (_selectedCategory == 'Custom'
              ? _customItemCtrl.text.trim()
              : _selectedCategoryLabel);

      final pickupLoc = isBuy
          ? _buyShopCtrl.text.trim()
          : _pickupAddressCtrl.text.trim();

      final dropLoc = isBuy ? _buyDropCtrl.text.trim() : _dropAddressCtrl.text.trim();
      final fare = _calculateFare();

      final payload = {
        'customerName': 'Customer ($effectivePhone)',
        'customerPhone': effectivePhone,
        'pickupPhone': pickupPhone.isNotEmpty ? pickupPhone : effectivePhone,
        'dropPhone': dropPhone.isNotEmpty ? dropPhone : effectivePhone,
        'orderType': isBuy ? 'BUY_FOR_ME' : 'PICKUP_DROP',
        'category': isBuy
            ? (_selectedBuyCategory == 'Others' && _customBuyItemCtrl.text.trim().isNotEmpty
                ? _customBuyItemCtrl.text.trim()
                : _selectedBuyCategory)
            : _selectedCategory,
        'itemsList': [itemDesc],
        'shopName': isBuy ? pickupLoc : '',
        'isUrgent': _isUrgent,
        'pickupAddress': pickupLoc,
        'dropAddress': dropLoc,
        'estimatedDistanceKm': _isCrossZone ? 4.8 : 1.8,
        'customerFcmToken': token,
        'calculatedFare': fare,
      };

      final result = await _apiService.createOrder(payload);
      final order = result['order'] as OrderModel;

      await PreferencesService.saveCustomerProfile('Customer', effectivePhone);
      await PreferencesService.saveCustomerActiveOrderId(order.id);

      setState(() {
        _activeOrder = order;
        _customerActiveOrders = [order, ..._customerActiveOrders.where((o) => o.id != order.id)];
        _isPlacingOrder = false;
        _showTrackingModal = true;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Order placed successfully! Broadcasted to ZIPPO rider pool 🛵'),
          backgroundColor: Color(0xFF059669),
        ),
      );
    } catch (e) {
      setState(() => _isPlacingOrder = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Order placement failed: $e'), backgroundColor: Colors.redAccent),
      );
    }
  }

  String _formatStoreItemLabel(dynamic i, {bool stripTamil = false}) {
    final qty = i['qty'] ?? 1;
    final rawName = i['name']?.toString() ?? '';
    final name = stripTamil ? _stripTamil(rawName) : rawName;
    final wKey = (i['weightKey']?.toString() ?? '').trim();
    final uLabel = (i['unitLabel']?.toString() ?? '').trim();
    final weightTag = (wKey.isNotEmpty && wKey != 'std')
        ? wKey
        : (uLabel.isNotEmpty && uLabel != 'Standard' ? uLabel : '');
    if (weightTag.isNotEmpty && !name.toLowerCase().contains(weightTag.toLowerCase())) {
      return '${qty}x $name ($weightTag)';
    }
    return '${qty}x $name';
  }

  OrderModel _storeOrderJsonToOrderModel(Map<String, dynamic> ord) {
    final stRaw = (ord['status'] ?? 'PLACED').toString();
    String mappedStatus = 'ORDER_PLACED';
    if (stRaw == 'ASSIGNED') mappedStatus = 'RIDER_ASSIGNED';
    else if (stRaw == 'PICKED_UP') mappedStatus = 'ON_THE_WAY';
    else if (stRaw == 'DELIVERED') mappedStatus = 'DELIVERED';
    else if (stRaw == 'CANCELLED') mappedStatus = 'CANCELLED';

    final items = (ord['items'] as List?) ?? [];
    final itemsList = items.map((i) => _formatStoreItemLabel(i)).toList();
    final riderMap = ord['rider'] is Map<String, dynamic> && (ord['rider']['name']?.toString().isNotEmpty ?? false)
        ? Map<String, dynamic>.from(ord['rider'])
        : null;

    return OrderModel(
      id: ord['_id']?.toString() ?? '',
      orderNumber: ord['orderNumber']?.toString() ?? '',
      customerName: ord['customer']?['name']?.toString() ?? 'Customer',
      customerPhone: ord['customer']?['phone']?.toString() ?? '',
      orderType: 'BUY_FOR_ME',
      category: 'Store Order',
      itemsList: itemsList,
      shopName: ord['shopName']?.toString(),
      budget: (ord['pricing']?['itemsTotal'] as num?)?.toDouble() ?? 0.0,
      isUrgent: false,
      pickupAddress: ord['shopName']?.toString() ?? 'Partner Store',
      dropAddress: ord['customer']?['address']?.toString() ?? 'Melapalayam',
      status: mappedStatus,
      assignedRider: riderMap,
      deliveryPin: ord['customerDeliveryPin']?.toString() ?? '0000',
      isOtpBypassed: false,
      estimatedDistanceKm: (ord['pricing']?['distanceKm'] as num?)?.toDouble() ?? 1.5,
      fare: (ord['pricing']?['grandTotal'] as num?)?.toInt() ?? 0,
      paymentMode: 'CASH',
      createdAt: DateTime.tryParse(ord['createdAt']?.toString() ?? '') ?? DateTime.now(),
    );
  }

  Future<void> _refreshActiveOrder() async {
    if (_activeOrder == null) return;
    try {
      final OrderModel updated;
      if (_activeStoreOrderDbId != null && _activeOrder!.id == _activeStoreOrderDbId) {
        final storeJson = await _apiService.getStoreOrderById(_activeStoreOrderDbId!);
        if (storeJson == null) return;
        updated = _storeOrderJsonToOrderModel(storeJson);
      } else {
        updated = await _apiService.getOrderById(_activeOrder!.id);
      }
      if (mounted) {
        final wasCancelled = updated.isCancelled;
        final cancelReason = updated.cancellationReason ?? 'Cancelled by Rider';
        setState(() {
          _activeOrder = updated;
          if (updated.isDelivered || updated.isCancelled) {
            _customerActiveOrders.removeWhere((o) => o.id == updated.id);
          } else {
            _customerActiveOrders = _customerActiveOrders.map((o) => o.id == updated.id ? updated : o).toList();
          }
        });
        if (updated.isDelivered || updated.isCancelled) {
          _activeStoreOrderDbId = null;
          await PreferencesService.clearCustomerActiveOrderId();
          if (wasCancelled && _showTrackingModal) {
            _showCustomerOrderCancelledDialog(cancelReason);
          }
          final hasFeedback = await PreferencesService.isOrderFeedbackSubmitted(updated.id);
          if (!hasFeedback && mounted) {
            _showOrderFeedbackDialog(updated);
          }
        }
      }
    } catch (e) {
      if (e.toString().contains('Order not found')) {
        await PreferencesService.clearCustomerActiveOrderId();
        if (mounted) {
          setState(() {
            _activeOrder = null;
            _showTrackingModal = false;
          });
        }
      }
    }
  }


  // Dialog to inform Customer when Rider closes/cancels order
  void _showCustomerOrderCancelledDialog(String reason) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.cancel_rounded, color: Color(0xFFDC2626), size: 24),
            SizedBox(width: 8),
            Text('Trip Closed / Cancelled', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'The rider had to close this order.',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Text(
                'Reason: $reason',
                style: const TextStyle(fontSize: 12, color: Color(0xFF991B1B), fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'You can place a new order or call our support desk (7639483476 / 6379329930) for instant help.',
              style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _launchPhone('7639483476');
            },
            child: const Text('Call Support', style: TextStyle(color: Color(0xFF6B926A), fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF0F172A),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                _activeOrder = null;
                _showTrackingModal = false;
              });
            },
            child: const Text('OK / Place New Order'),
          ),
        ],
      ),
    );
  }

  // Post-Order Feedback Bottom Sheet (Delivered or Cancelled)
  Future<void> _showOrderFeedbackDialog(OrderModel order) async {
    final alreadySubmitted = await PreferencesService.isOrderFeedbackSubmitted(order.id);
    if (alreadySubmitted || !mounted) return;

    int selectedRating = order.isDelivered ? 5 : 3;
    final commentCtrl = TextEditingController();
    final quickTagsDelivered = ['⚡ Fast Delivery', '🛵 Polite Rider', '📦 Well Packed', '📍 Exact Location'];
    final quickTagsCancelled = ['⏳ Delayed Response', '❌ Order Delayed', '🔄 Changed Mind', '📞 Rider Unavailable'];
    final tags = order.isDelivered ? quickTagsDelivered : quickTagsCancelled;
    final selectedTags = <String>{};
    bool isSubmitting = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              decoration: const BoxDecoration(
                color: Color(0xFF0F172A),
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                boxShadow: [
                  BoxShadow(color: Colors.black54, blurRadius: 20, offset: Offset(0, -4)),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: (order.isDelivered ? const Color(0xFF22C55E) : const Color(0xFFEF4444)).withOpacity(0.18),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          order.isDelivered ? Icons.star_rounded : Icons.feedback_outlined,
                          color: order.isDelivered ? const Color(0xFF22C55E) : const Color(0xFFEF4444),
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              order.isDelivered ? 'How was your delivery?' : 'Order Feedback',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                              ),
                            ),
                            Text(
                              'Order #${order.orderNumber} • ${order.assignedRider?['name'] ?? 'ZIPPO Rider'}',
                              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white54, size: 20),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Rating Stars
                  Center(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(5, (index) {
                        final starNumber = index + 1;
                        final isFilled = starNumber <= selectedRating;
                        return GestureDetector(
                          onTap: () => setSheetState(() => selectedRating = starNumber),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Icon(
                              isFilled ? Icons.star_rounded : Icons.star_outline_rounded,
                              size: 38,
                              color: isFilled ? const Color(0xFFF59E0B) : const Color(0xFF475569),
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Center(
                    child: Text(
                      selectedRating == 5
                          ? '🌟 Excellent Experience!'
                          : selectedRating == 4
                              ? '👍 Very Good'
                              : selectedRating == 3
                                  ? '👌 Good'
                                  : selectedRating == 2
                                      ? '⚠️ Fair'
                                      : '👎 Needs Improvement',
                      style: const TextStyle(
                        color: Color(0xFFFDE68A),
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Quick Tag Chips
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: tags.map((tag) {
                      final isSelected = selectedTags.contains(tag);
                      return GestureDetector(
                        onTap: () {
                          setSheetState(() {
                            if (isSelected) {
                              selectedTags.remove(tag);
                            } else {
                              selectedTags.add(tag);
                            }
                          });
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: isSelected ? const Color(0xFF22C55E).withOpacity(0.2) : const Color(0xFF1E293B),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: isSelected ? const Color(0xFF22C55E) : const Color(0xFF334155),
                            ),
                          ),
                          child: Text(
                            tag,
                            style: TextStyle(
                              color: isSelected ? const Color(0xFF86EFAC) : const Color(0xFFCBD5E1),
                              fontSize: 11,
                              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),

                  // Comment Input
                  TextField(
                    controller: commentCtrl,
                    maxLines: 2,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Any extra details or notes for the admin team...',
                      hintStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
                      filled: true,
                      fillColor: const Color(0xFF1E293B),
                      contentPadding: const EdgeInsets.all(12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFF334155)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFF334155)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFF22C55E)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Submit Button
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF22C55E),
                        foregroundColor: const Color(0xFF0F172A),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                        elevation: 0,
                      ),
                      onPressed: isSubmitting
                          ? null
                          : () async {
                              setSheetState(() => isSubmitting = true);
                              final combinedComment = [
                                ...selectedTags,
                                if (commentCtrl.text.trim().isNotEmpty) commentCtrl.text.trim(),
                              ].join(' • ');

                              final riderPhone = order.assignedRider?['phone'] ?? '';
                              final riderName = order.assignedRider?['name'] ?? '';

                              await _apiService.submitOrderFeedback(
                                orderId: order.id,
                                rating: selectedRating,
                                comment: combinedComment.isEmpty ? 'Rated $selectedRating stars' : combinedComment,
                                orderStatus: order.status,
                                customerPhone: order.customerPhone,
                                riderName: riderName,
                                riderPhone: riderPhone,
                              );

                              await PreferencesService.saveOrderFeedbackSubmitted(order.id);
                              if (!ctx.mounted) return;
                              Navigator.pop(ctx);
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Thank you! Your feedback was received by our supervisor.'),
                                    backgroundColor: Color(0xFF16A34A),
                                    duration: Duration(seconds: 3),
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              }
                            },
                      child: isSubmitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0F172A)),
                            )
                          : const Text(
                              'Submit Feedback',
                              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _handleCustomerCancel() async {
    if (_activeOrder == null) return;
    final isStoreOrder = _activeStoreOrderDbId != null && _activeOrder!.id == _activeStoreOrderDbId;
    final canCancelNow = isStoreOrder
        ? _activeOrder!.status == 'ORDER_PLACED'
        : _activeOrder!.canCancel;

    if (!canCancelNow) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isStoreOrder
              ? 'Cannot cancel: A rider has already been assigned.'
              : 'Cannot cancel: Rider has already purchased the item.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Cancel Order?', style: TextStyle(fontWeight: FontWeight.bold)),
        content: const Text(
          'Are you sure you want to cancel this order before a rider is assigned?',
          style: TextStyle(fontSize: 13, color: Color(0xFF475569)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Order', style: TextStyle(color: Color(0xFF64748B))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Yes, Cancel', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    try {
      if (isStoreOrder) {
        final res = await _apiService.cancelStoreOrder(_activeStoreOrderDbId!);
        if (res['success'] != true) {
          throw Exception(res['message'] ?? 'Cannot cancel order');
        }
        _activeStoreOrderDbId = null;
      } else {
        await _apiService.cancelOrder(_activeOrder!.id);
      }
      await PreferencesService.clearCustomerActiveOrderId();
      if (mounted) {
        setState(() {
          _activeOrder = null;
          _showTrackingModal = false;
        });
      }
      await _refreshActiveOrder();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Order cancelled successfully.'), backgroundColor: Color(0xFF059669)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Cancellation error: ${e.toString().replaceAll("Exception: ", "")}'), backgroundColor: Colors.redAccent),
        );
      }
    }
  }

  Future<void> _openAdminConsole() async {
    final isAdmin = await PreferencesService.isAdminLoggedIn();
    if (!mounted) return;
    if (isAdmin) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AdminShellScreen()),
      );
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AdminLoginScreen()),
      );
    }
  }

  // --- RIDER ACTIONS ---

  Future<void> _loginRider() async {
    final password = _riderLoginPasswordCtrl.text.trim();

    if (password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter password or passcode')),
      );
      return;
    }

    if (password == 'mani2006') {
      _riderLoginPasswordCtrl.clear();
      await PreferencesService.saveAdminSession();
      await PreferencesService.saveLastViewMode('admin');
      setState(() {
        _isRiderLoading = false;
        _currentViewMode = 'customer';
      });
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AdminShellScreen()),
      );
      return;
    }

    setState(() => _isRiderLoading = true);
    try {
      final token = await NotificationService().getCachedOrFreshToken();
      final rider = await _apiService.loginRider(password, fcmToken: token);

      await PreferencesService.saveRiderSession(id: rider.id, name: rider.name, phone: rider.phone);
      await PreferencesService.saveLastViewMode('rider');
      await NotificationService().ensureDeviceRegistered(role: 'RIDER', phone: rider.phone);

      setState(() {
        _loggedInRider = rider;
        _isRiderLoggedIn = true;
        _isRiderOnline = rider.isOnline;
        _isRiderLoading = false;
      });

      _fetchRiderPool();
      await _recoverRiderActiveTrip();
    } catch (e) {
      setState(() => _isRiderLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceAll('Exception: ', '')), backgroundColor: Colors.redAccent),
      );
    }
  }

  Future<void> _toggleRiderOnline(bool val) async {
    if (_loggedInRider == null) return;
    try {
      final isOnline = await _apiService.toggleOnlineStatus(_loggedInRider!.id, val);
      setState(() => _isRiderOnline = isOnline);
      if (isOnline) {
        await NotificationService().ensureDeviceRegistered(role: 'RIDER', phone: _loggedInRider!.phone);
        _fetchRiderPool();
        _syncRiderCompletedTrips();
      }
      _fetchLiveActiveRiders();
    } catch (_) {}
  }

  Future<void> _fetchRiderPool() async {
    try {
      final results = await Future.wait([
        _apiService.getAvailableOrders(),
        _apiService.getRiderStorePool(),
        if (_loggedInRider != null) _apiService.getRiderActiveStoreOrders(_loggedInRider!.id),
        if (_loggedInRider != null) _apiService.getRiderActiveOrders(_loggedInRider!.id),
      ]);
      final pool = results[0] as List<OrderModel>;
      final storePool = results[1] as List<Map<String, dynamic>>;
      final activeStores = results.length > 2 ? results[2] as List<Map<String, dynamic>> : <Map<String, dynamic>>[];
      final activeV1s = results.length > 3 ? results[3] as List<OrderModel> : <OrderModel>[];

      if (mounted) {
        if (_currentViewMode == 'rider' && _isRiderLoggedIn && _isRiderOnline) {
          final previousIds = _riderPoolOrders.map((o) => o.id).toSet();
          final newOrders = pool.where((o) => !previousIds.contains(o.id)).toList();
          if (newOrders.isNotEmpty && _riderPoolOrders.isNotEmpty) {
            HapticFeedback.heavyImpact();
            final latest = newOrders.first;
            ScaffoldMessenger.of(context).removeCurrentSnackBar();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Row(
                  children: [
                    const Icon(Icons.electric_moped_rounded, color: Colors.white, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '🚨 New Order #' + latest.orderNumber + ' in Pool! (₹' + latest.fare.toString() + ')',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ),
                  ],
                ),
                backgroundColor: const Color(0xFF6B926A),
                duration: const Duration(seconds: 4),
                behavior: SnackBarBehavior.floating,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            );
          }
        }
        setState(() {
          _riderPoolOrders = pool;
          _riderStorePoolOrders = storePool;
          _riderActiveStoreOrders = activeStores;
          _riderActiveStoreOrder = activeStores.isNotEmpty ? activeStores.first : null;
          _riderActiveTrips = activeV1s;
          _riderActiveTrip = activeV1s.isNotEmpty ? activeV1s.first : null;
        });
      }
    } catch (_) {}
  }

  Future<void> _syncRiderCompletedTrips() async {
    if (_loggedInRider == null) return;
    try {
      final results = await Future.wait([
        _apiService.getAdminRiderHistory(
          riderId: _loggedInRider!.id,
          status: 'DELIVERED',
        ),
        _apiService.getRiderStoreHistory(_loggedInRider!.id, phone: _loggedInRider!.phone),
      ]);
      final history = results[0] as List<OrderModel>;
      final storeHistory = results[1] as List<Map<String, dynamic>>;

      if (mounted) {
        final seenOrderNumbers = <String>{};
        final List<Map<String, dynamic>> trips = [];

        for (final o in history) {
          final ordNo = o.orderNumber.trim();
          if (ordNo.isNotEmpty && !seenOrderNumbers.add(ordNo)) continue;
          trips.add({
            'isStoreOrder': false,
            'orderNumber': o.orderNumber,
            'fare': o.fare,
            'items': o.itemsList.isNotEmpty ? o.itemsList.join(', ') : (o.category.isNotEmpty ? o.category : 'General Items'),
            'itemsList': o.itemsList,
            'category': o.category,
            'orderType': o.orderType,
            'shopName': o.shopName ?? '',
            'pickup': o.pickupAddress,
            'pickupAddress': o.pickupAddress,
            'pickupPhone': o.pickupPhone ?? '',
            'drop': o.dropAddress,
            'dropAddress': o.dropAddress,
            'dropPhone': o.dropPhone ?? '',
            'customerName': o.customerName,
            'customerPhone': o.customerPhone,
            'riderName': o.riderName ?? (_loggedInRider?.name ?? ''),
            'riderPhone': o.riderPhone ?? (_loggedInRider?.phone ?? ''),
            'completedAt': (o.completedAt ?? o.createdAt).toIso8601String(),
            'createdAt': o.createdAt.toIso8601String(),
            'paymentMode': o.paymentMode,
            'status': o.status,
            'isCancelled': o.status == 'CANCELLED',
            'reason': o.cancellationReason ?? '',
            'deliveryPin': o.deliveryPin,
          });
        }

        for (final so in storeHistory) {
          final ordNo = (so['orderNumber']?.toString() ?? '').trim();
          if (ordNo.isNotEmpty && !seenOrderNumbers.add(ordNo)) continue;
          final soItems = (so['items'] as List?) ?? [];
          final itemStrings = soItems
              .map((i) => _formatStoreItemLabel(i, stripTamil: true))
              .toList();
          final shopName = _stripTamil(so['shopName']?.toString() ?? 'Partner Shop');
          final dropAddr = _stripTamil(so['customer']?['address']?.toString() ?? 'Melapalayam');
          final grandTotal = (so['pricing']?['grandTotal'] as num?)?.toInt() ?? 0;
          final status = (so['status'] ?? 'DELIVERED').toString();

          trips.add({
            'isStoreOrder': true,
            'rawStoreOrder': so,
            'orderNumber': so['orderNumber']?.toString() ?? '',
            'fare': grandTotal,
            'items': itemStrings.isNotEmpty ? itemStrings.join(', ') : 'Store Order',
            'itemsList': itemStrings,
            'category': 'Buy For Me',
            'orderType': 'STORE',
            'shopName': shopName,
            'pickup': shopName,
            'pickupAddress': shopName,
            'pickupPhone': '',
            'drop': dropAddr,
            'dropAddress': dropAddr,
            'dropPhone': so['customer']?['phone']?.toString() ?? '',
            'customerName': so['customer']?['name']?.toString() ?? 'Customer',
            'customerPhone': so['customer']?['phone']?.toString() ?? '',
            'riderName': so['rider']?['name']?.toString() ?? (_loggedInRider?.name ?? ''),
            'riderPhone': so['rider']?['phone']?.toString() ?? (_loggedInRider?.phone ?? ''),
            'completedAt': (so['deliveredAt'] ?? so['createdAt'] ?? DateTime.now().toIso8601String()).toString(),
            'createdAt': (so['createdAt'] ?? DateTime.now().toIso8601String()).toString(),
            'paymentMode': so['paymentMethod']?.toString() ?? 'Cash on Delivery',
            'status': status,
            'isCancelled': status.toUpperCase() == 'CANCELLED',
            'reason': '',
            'deliveryPin': so['customerDeliveryPin']?.toString() ?? '',
          });
        }

        trips.sort((a, b) {
          final da = DateTime.tryParse(a['completedAt']?.toString() ?? '') ?? DateTime(2000);
          final db = DateTime.tryParse(b['completedAt']?.toString() ?? '') ?? DateTime(2000);
          return db.compareTo(da);
        });

        setState(() => _riderCompletedTrips = trips);
        await PreferencesService.setRiderCompletedTrips(
          trips.map((t) => jsonEncode(t)).toList(),
        );
      }
    } catch (_) {}
  }

  Future<void> _fetchRiderActiveOrder() async {
    await _recoverRiderActiveTrip();
  }

  Future<void> _atomicClaimOrder(OrderModel order) async {
    if (_loggedInRider == null) return;
    try {
      final claimed = await _apiService.claimOrder(order.id, _loggedInRider!.id);
      await PreferencesService.saveRiderActiveOrderId(claimed.id);
      setState(() {
        _riderActiveTrips = [claimed, ..._riderActiveTrips.where((t) => t.id != claimed.id)];
        _riderActiveTrip = claimed;
        _riderTab = 'active';
        _riderPoolOrders.removeWhere((o) => o.id == order.id);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Order locked and claimed! 🛵'), backgroundColor: Color(0xFF059669)),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.redAccent),
      );
      _fetchRiderPool();
    }
  }

  Future<void> _riderUpdateMilestone(String status, {OrderModel? targetTrip}) async {
    final active = targetTrip ?? _riderActiveTrip;
    if (active == null || _loggedInRider == null) return;
    try {
      final updated = await _apiService.updateMilestone(active.id, _loggedInRider!.id, status);
      setState(() {
        _riderActiveTrips = _riderActiveTrips.map((t) => t.id == updated.id ? updated : t).toList();
        if (_riderActiveTrip?.id == updated.id) _riderActiveTrip = updated;
      });
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e'), backgroundColor: Colors.redAccent),
      );
    }
  }

  Future<void> _riderVerifyPin({bool isBypass = false, OrderModel? targetTrip}) async {
    final active = targetTrip ?? _riderActiveTrip;
    if (active == null || _loggedInRider == null) return;
    final pin = _riderOtpCtrl.text.trim();

    if (!isBypass && pin.length != 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter 4-digit Delivery PIN')),
      );
      return;
    }

    try {
      await _apiService.completeDelivery(
        active.id,
        _loggedInRider!.id,
        deliveryPin: pin,
        isBypass: isBypass,
        paymentMode: _closingPaymentMode,
      );

      await PreferencesService.clearRiderActiveOrderId();

      final completedMap = {
        'orderNumber': active.orderNumber,
        'items': active.itemsList.isNotEmpty ? active.itemsList.join(', ') : active.category,
        'itemsList': active.itemsList,
        'category': active.category,
        'orderType': active.orderType,
        'shopName': active.shopName ?? '',
        'pickup': active.pickupAddress,
        'pickupAddress': active.pickupAddress,
        'pickupPhone': active.pickupPhone ?? '',
        'drop': active.dropAddress,
        'dropAddress': active.dropAddress,
        'dropPhone': active.dropPhone ?? '',
        'customerName': active.customerName,
        'customerPhone': active.customerPhone,
        'riderName': _loggedInRider?.name ?? '',
        'riderPhone': _loggedInRider?.phone ?? '',
        'fare': active.fare,
        'paymentMode': _closingPaymentMode,
        'completedAt': DateTime.now().toIso8601String(),
        'createdAt': active.createdAt.toIso8601String(),
        'status': 'DELIVERED',
        'isCancelled': false,
        'deliveryPin': active.deliveryPin,
      };

      await PreferencesService.saveRiderCompletedTrip(jsonEncode(completedMap));

      setState(() {
        _riderCompletedTrips.insert(0, completedMap);
        _riderActiveTrips.removeWhere((t) => t.id == active.id);
        _riderActiveTrip = _riderActiveTrips.isNotEmpty ? _riderActiveTrips.first : null;
        _riderOtpCtrl.clear();
      });

      // Reload rider stats
      _apiService.getRiderProfile(_loggedInRider!.id).then((r) {
        if (mounted) setState(() => _loggedInRider = r);
      }).catchError((_) {});

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Order closed! ₹${completedMap['fare']} collected via $_closingPaymentMode 🎉'),
          backgroundColor: const Color(0xFF059669),
        ),
      );
      _fetchRiderPool();
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('PIN Verification Failed: $e'), backgroundColor: Colors.redAccent),
      );
    }
  }

  Future<void> _logoutRider() async {
    await PreferencesService.clearRiderSession();
    await PreferencesService.clearRiderActiveOrderId();
    await PreferencesService.saveLastViewMode('customer');
    setState(() {
      _isRiderLoggedIn = false;
      _loggedInRider = null;
      _riderActiveTrip = null;
      _currentViewMode = 'customer';
    });
  }

  // Real-time Today Rider Metrics (Orders count, Cash collected, UPI collected)
  int get _todayOrdersCount {
    final now = DateTime.now();
    return _riderCompletedTrips.where((t) {
      final dtStr = (t['completedAt'] ?? t['createdAt']) as String?;
      if (dtStr == null) return false;
      final dt = DateTime.tryParse(dtStr)?.toLocal();
      if (dt == null) return false;
      return dt.year == now.year && dt.month == now.month && dt.day == now.day;
    }).length;
  }

  int get _todayCashTotal {
    final now = DateTime.now();
    int total = 0;
    for (final t in _riderCompletedTrips) {
      final dtStr = (t['completedAt'] ?? t['createdAt']) as String?;
      if (dtStr == null) continue;
      final dt = DateTime.tryParse(dtStr)?.toLocal();
      if (dt == null) continue;
      if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
        final mode = (t['paymentMode'] ?? 'Cash').toString().toUpperCase();
        if (mode.contains('CASH')) {
          total += ((t['fare'] ?? 0) as num).toInt();
        }
      }
    }
    return total;
  }

  int get _todayUpiTotal {
    final now = DateTime.now();
    int total = 0;
    for (final t in _riderCompletedTrips) {
      final dtStr = (t['completedAt'] ?? t['createdAt']) as String?;
      if (dtStr == null) continue;
      final dt = DateTime.tryParse(dtStr)?.toLocal();
      if (dt == null) continue;
      if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
        final mode = (t['paymentMode'] ?? '').toString().toUpperCase();
        if (mode.contains('UPI')) {
          total += ((t['fare'] ?? 0) as num).toInt();
        }
      }
    }
    return total;
  }

  Map<String, List<Map<String, dynamic>>> _groupTripsByDate(List<Map<String, dynamic>> trips) {
    final Map<String, List<Map<String, dynamic>>> grouped = {};
    final now = DateTime.now();

    for (final trip in trips) {
      final dateStr = (trip['completedAt'] ?? trip['createdAt']) as String?;
      DateTime dt = DateTime.now();
      if (dateStr != null) {
        dt = DateTime.tryParse(dateStr)?.toLocal() ?? DateTime.now();
      }

      String dateHeader;
      if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
        dateHeader = "Today, ${dt.day} ${_monthName(dt.month)} ${dt.year}";
      } else if (dt.year == now.year && dt.month == now.month && dt.day == now.day - 1) {
        dateHeader = "Yesterday, ${dt.day} ${_monthName(dt.month)} ${dt.year}";
      } else {
        dateHeader = "${dt.day} ${_monthName(dt.month)} ${dt.year}";
      }

      if (!grouped.containsKey(dateHeader)) {
        grouped[dateHeader] = [];
      }
      grouped[dateHeader]!.add(trip);
    }
    return grouped;
  }

  String _monthName(int m) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return (m >= 1 && m <= 12) ? months[m - 1] : '';
  }

  String _formatTripTime(String? dateStr) {
    if (dateStr == null) return '';
    final dt = DateTime.tryParse(dateStr);
    if (dt == null) return '';
    final hour = dt.hour > 12 ? dt.hour - 12 : (dt.hour == 0 ? 12 : dt.hour);
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    final min = dt.minute.toString().padLeft(2, '0');
    return '$hour:$min $period';
  }

  String _formatFullDateTime(dynamic date) {
    if (date == null) return '';
    DateTime? dt;
    if (date is DateTime) {
      dt = date;
    } else if (date is String) {
      dt = DateTime.tryParse(date);
    }
    if (dt == null) return '';
    final local = dt.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = _monthName(local.month);
    final year = local.year;
    final hour = local.hour > 12 ? local.hour - 12 : (local.hour == 0 ? 12 : local.hour);
    final period = local.hour >= 12 ? 'PM' : 'AM';
    final min = local.minute.toString().padLeft(2, '0');
    return '$day $month $year, $hour:$min $period';
  }

  void _showOrderFullDetailsModal({OrderModel? order, Map<String, dynamic>? trip}) {
    final orderNum = order?.orderNumber ?? trip?['orderNumber']?.toString() ?? 'N/A';
    final status = (order?.status ?? trip?['status']?.toString() ?? 'DELIVERED').toUpperCase();
    final isDelivered = status == 'DELIVERED';
    final isCancelled = status == 'CANCELLED' || trip?['isCancelled'] == true;

    final fare = order?.fare ?? trip?['fare'] ?? 0;
    final paymentMode = order?.paymentMode ?? trip?['paymentMode']?.toString() ?? 'Cash';
    final orderType = order?.orderType ?? trip?['orderType']?.toString() ??
        ((trip?['shopName'] != null && trip!['shopName'].toString().trim().isNotEmpty) ? 'BUY_FOR_ME' : 'PICKUP_DROP');
    final isBuy = orderType == 'BUY_FOR_ME';
    final category = order?.category ?? trip?['category']?.toString() ?? 'Custom';
    final shopName = order?.shopName ?? trip?['shopName']?.toString() ?? '';

    List<String> items = [];
    if (order != null && order.itemsList.isNotEmpty) {
      items = order.itemsList;
    } else if (trip != null && trip['itemsList'] is List && (trip['itemsList'] as List).isNotEmpty) {
      items = (trip['itemsList'] as List).map((e) => e.toString()).toList();
    } else if (trip != null && trip['items'] != null && trip['items'].toString().isNotEmpty) {
      items = [trip['items'].toString()];
    } else if (order != null && order.category.isNotEmpty) {
      items = [order.category];
    } else {
      items = ['Standard delivery package'];
    }

    final pickup = order?.pickupAddress ?? trip?['pickupAddress']?.toString() ?? trip?['pickup']?.toString() ?? (isBuy ? (shopName.isNotEmpty ? shopName : 'Local Market / Store') : 'Melapalayam');
    final pickupPhone = order?.pickupPhone ?? trip?['pickupPhone']?.toString() ?? '';
    final drop = order?.dropAddress ?? trip?['dropAddress']?.toString() ?? trip?['drop']?.toString() ?? 'Melapalayam';
    final dropPhone = order?.dropPhone ?? trip?['dropPhone']?.toString() ?? '';
    final customerName = order?.customerName ?? trip?['customerName']?.toString() ?? 'Customer';
    final customerPhone = order?.customerPhone ?? trip?['customerPhone']?.toString() ?? '';
    final riderName = order?.riderName ?? trip?['riderName']?.toString() ?? (_loggedInRider?.name ?? '');
    final riderPhone = order?.riderPhone ?? trip?['riderPhone']?.toString() ?? (_loggedInRider?.phone ?? '');
    final createdAtStr = order != null ? order.createdAt.toIso8601String() : trip?['createdAt']?.toString();
    final completedAtStr = order?.completedAt != null ? order!.completedAt!.toIso8601String() : trip?['completedAt']?.toString();
    final cancelReason = order?.cancellationReason ?? trip?['reason']?.toString() ?? '';
    final deliveryPin = order?.deliveryPin ?? trip?['deliveryPin']?.toString() ?? '';

    Color badgeBg;
    Color badgeText;
    String statusTitle;
    if (isCancelled) {
      badgeBg = const Color(0xFFFEE2E2);
      badgeText = const Color(0xFFDC2626);
      statusTitle = '❌ CANCELLED';
    } else if (isDelivered) {
      badgeBg = const Color(0xFFDCFCE7);
      badgeText = const Color(0xFF6B926A);
      statusTitle = '✅ DELIVERED';
    } else {
      badgeBg = const Color(0xFFFEF3C7);
      badgeText = const Color(0xFFD97706);
      statusTitle = '⏳ $status';
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.90,
          ),
          decoration: const BoxDecoration(
            color: Color(0xFFF8FAFC),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 44,
                height: 4.5,
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 12),

              // Header
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.receipt_long_rounded, size: 20, color: Color(0xFF0284C7)),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '#$orderNum',
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: Color(0xFF0F172A)),
                            ),
                            Text(
                              isBuy ? 'Buy For Me Order' : 'Pick & Deliver Order',
                              style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Color(0xFF64748B)),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              const Divider(height: 20, color: Color(0xFFE2E8F0)),

              // Scrollable Details
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                  children: [
                    // Status & Fare Bar
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                        boxShadow: [
                          BoxShadow(color: Colors.black.withOpacity(0.02), blurRadius: 6, offset: const Offset(0, 2)),
                        ],
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: badgeBg,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  statusTitle,
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: badgeText),
                                ),
                              ),
                              if (paymentMode.isNotEmpty && !isCancelled) ...[
                                const SizedBox(height: 4),
                                Text(
                                  paymentMode == 'UPI' ? '📱 UPI Payment' : '💵 Cash Handover',
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF475569)),
                                ),
                              ],
                            ],
                          ),
                          Text(
                            isCancelled ? '₹0' : '₹$fare',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: isCancelled ? const Color(0xFF94A3B8) : const Color(0xFF6B926A),
                              decoration: isCancelled ? TextDecoration.lineThrough : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Timestamps Card
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        children: [
                          if (createdAtStr != null && createdAtStr.isNotEmpty)
                            Row(
                              children: [
                                const Icon(Icons.access_time_rounded, size: 14, color: Color(0xFF0284C7)),
                                const SizedBox(width: 8),
                                const Text('Placed: ', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF475569))),
                                Expanded(
                                  child: Text(
                                    _formatFullDateTime(createdAtStr),
                                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
                                  ),
                                ),
                              ],
                            ),
                          if (completedAtStr != null && completedAtStr.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                const Icon(Icons.check_circle_outline_rounded, size: 14, color: Color(0xFF6B926A)),
                                const SizedBox(width: 8),
                                const Text('Delivered: ', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF475569))),
                                Expanded(
                                  child: Text(
                                    _formatFullDateTime(completedAtStr),
                                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: Color(0xFF6B926A)),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (isCancelled && cancelReason.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(Icons.warning_amber_rounded, size: 14, color: Color(0xFFDC2626)),
                                const SizedBox(width: 8),
                                const Text('Reason: ', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFFDC2626))),
                                Expanded(
                                  child: Text(
                                    cancelReason,
                                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFFB91C1C)),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Items Checklist Section
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  Icon(isBuy ? Icons.shopping_basket_rounded : Icons.inventory_2_rounded, size: 16, color: const Color(0xFF0284C7)),
                                  const SizedBox(width: 6),
                                  Text(
                                    isBuy ? 'ITEMS TO BUY & DELIVER' : 'PACKAGE ITEMS',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF0F172A), letterSpacing: 0.5),
                                  ),
                                ],
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  category,
                                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
                                ),
                              ),
                            ],
                          ),
                          if (isBuy && shopName.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.storefront_rounded, size: 14, color: Color(0xFF0284C7)),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Store: $shopName',
                                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF0369A1)),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          for (final it in items)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Padding(
                                    padding: EdgeInsets.only(top: 2),
                                    child: Icon(Icons.check_circle_rounded, size: 14, color: Color(0xFF10B981)),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      it,
                                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF1E293B)),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Route Locations
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'ROUTE DETAILS',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF0F172A), letterSpacing: 0.5),
                          ),
                          const SizedBox(height: 10),
                          // Pickup
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.trip_origin_rounded, size: 14, color: Color(0xFF0284C7)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isBuy ? 'Purchase Location / Shop' : 'Pickup Location',
                                      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF64748B)),
                                    ),
                                    Text(
                                      pickup,
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF1E293B)),
                                    ),
                                    if (pickupPhone.isNotEmpty)
                                      InkWell(
                                        onTap: () => _launchPhone(pickupPhone),
                                        child: Padding(
                                          padding: const EdgeInsets.only(top: 3),
                                          child: Text('📞 $pickupPhone', style: const TextStyle(fontSize: 11, color: Color(0xFF0284C7), fontWeight: FontWeight.bold)),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 8),
                            child: Divider(height: 1, color: Color(0xFFF1F5F9)),
                          ),
                          // Drop
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.location_on_rounded, size: 14, color: Color(0xFFEF4444)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Delivery Landmark',
                                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF64748B)),
                                    ),
                                    Text(
                                      drop,
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF1E293B)),
                                    ),
                                    if (dropPhone.isNotEmpty)
                                      InkWell(
                                        onTap: () => _launchPhone(dropPhone),
                                        child: Padding(
                                          padding: const EdgeInsets.only(top: 3),
                                          child: Text('📞 $dropPhone', style: const TextStyle(fontSize: 11, color: Color(0xFF0284C7), fontWeight: FontWeight.bold)),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Contacts: Customer & Rider
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'ORDER CONTACTS',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF0F172A), letterSpacing: 0.5),
                          ),
                          const SizedBox(height: 10),
                          // Customer
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: const BoxDecoration(color: Color(0xFFEFF6FF), shape: BoxShape.circle),
                                child: const Icon(Icons.person_rounded, size: 16, color: Color(0xFF0284C7)),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(customerName, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
                                    if (customerPhone.isNotEmpty)
                                      Text(customerPhone, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                                  ],
                                ),
                              ),
                              if (customerPhone.isNotEmpty)
                                IconButton(
                                  icon: const Icon(Icons.phone_rounded, color: Color(0xFF10B981), size: 20),
                                  onPressed: () => _launchPhone(customerPhone),
                                  tooltip: 'Call Customer',
                                ),
                            ],
                          ),
                          if (riderName.isNotEmpty) ...[
                            const Divider(height: 16, color: Color(0xFFF1F5F9)),
                            // Rider
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: const BoxDecoration(color: Color(0xFFDCFCE7), shape: BoxShape.circle),
                                  child: const Icon(Icons.two_wheeler_rounded, size: 16, color: Color(0xFF6B926A)),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(riderName, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
                                      if (riderPhone.isNotEmpty)
                                        Text(riderPhone, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                                    ],
                                  ),
                                ),
                                if (riderPhone.isNotEmpty) ...[
                                  IconButton(
                                    icon: const Icon(Icons.phone_rounded, color: Color(0xFF10B981), size: 20),
                                    onPressed: () => _launchPhone(riderPhone),
                                    tooltip: 'Call Rider',
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.chat_bubble_outline_rounded, color: Color(0xFF25D366), size: 20),
                                    onPressed: () => _launchWhatsApp(riderPhone, orderNum),
                                    tooltip: 'WhatsApp Rider',
                                  ),
                                ],
                              ],
                            ),
                          ],
                          if (deliveryPin.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('Verification PIN:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569))),
                                  Text(deliveryPin, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Color(0xFF0F172A), letterSpacing: 1.5)),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _launchGoogleMaps(String address) async {
    final encoded = Uri.encodeComponent(address);
    final url = Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$encoded');
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _launchGoogleMapsForStoreOrder(Map<String, dynamic> so) async {
    final cust = (so['customer'] as Map<String, dynamic>?) ?? {};
    final coords = cust['dropCoords'];
    if (coords is Map && coords['lat'] != null && coords['lng'] != null) {
      final dest = '${coords['lat']},${coords['lng']}';
      await _launchGoogleMaps(dest);
      return;
    }
    final addr = _stripTamil(cust['address']?.toString() ?? cust['area']?.toString() ?? 'Melapalayam, Tirunelveli');
    await _launchGoogleMaps(addr);
  }

  Future<void> _launchEmail(String email) async {
    final uri = Uri.parse('mailto:$email?subject=ZIPPO%20Customer%20Support');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  Future<void> _launchPhone(String phone) async {
    final clean = phone.replaceAll(RegExp(r'\D'), '');
    final uri = Uri.parse('tel:$clean');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  Future<void> _launchWhatsApp(String phone, String orderNumber) async {
    final clean = phone.replaceAll(RegExp(r'\D'), '');
    final fullPhone = clean.length == 10 ? '91$clean' : clean;
    final text = Uri.encodeComponent('Vanakkam! Regarding ZIPPO order #$orderNumber.');
    final url = Uri.parse('https://wa.me/$fullPhone?text=$text');
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _launchWhatsAppEnquiry({String? message}) async {
    final text = Uri.encodeComponent(message ?? 'Vanakkam ZIPPO Team! I have an enquiry regarding ZIPPO delivery service.');
    final url = Uri.parse('https://wa.me/917639483476?text=$text');
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _showRiderCancelTripDialog() async {
    if (_riderActiveTrip == null || _loggedInRider == null) return;
    String selectedReason = 'Customer requested cancellation';
    final reasons = [
      'Customer requested cancellation',
      'Store closed / Item unavailable',
      'Customer unreachable / wrong address',
      'Vehicle breakdown / Emergency',
    ];

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Color(0xFFDC2626)),
              SizedBox(width: 8),
              Text('Cancel Active Trip?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Please select the reason for cancelling this trip. It will be logged in completed trips with a CANCELLED badge.',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 12),
              for (final r in reasons)
                RadioListTile<String>(
                  title: Text(r, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  value: r,
                  groupValue: selectedReason,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  activeColor: const Color(0xFFDC2626),
                  onChanged: (val) {
                    if (val != null) setDlgState(() => selectedReason = val);
                  },
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Go Back', style: TextStyle(color: Color(0xFF64748B))),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirm Cancel'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true && _riderActiveTrip != null) {
      final tripToCancel = _riderActiveTrip!;
      try {
        await _apiService.cancelOrder(
          tripToCancel.id,
          reason: selectedReason,
          isRider: true,
          riderId: _loggedInRider!.id,
        );
      } catch (_) {}

      final completedMap = {
        'orderNumber': tripToCancel.orderNumber,
        'items': tripToCancel.itemsList.isNotEmpty ? tripToCancel.itemsList.join(', ') : tripToCancel.category,
        'itemsList': tripToCancel.itemsList,
        'category': tripToCancel.category,
        'orderType': tripToCancel.orderType,
        'shopName': tripToCancel.shopName ?? '',
        'pickup': tripToCancel.pickupAddress,
        'pickupAddress': tripToCancel.pickupAddress,
        'pickupPhone': tripToCancel.pickupPhone ?? '',
        'drop': tripToCancel.dropAddress,
        'dropAddress': tripToCancel.dropAddress,
        'dropPhone': tripToCancel.dropPhone ?? '',
        'customerName': tripToCancel.customerName,
        'customerPhone': tripToCancel.customerPhone,
        'riderName': _loggedInRider?.name ?? '',
        'riderPhone': _loggedInRider?.phone ?? '',
        'fare': 0,
        'status': 'CANCELLED',
        'isCancelled': true,
        'reason': selectedReason,
        'paymentMode': 'Cancelled',
        'completedAt': DateTime.now().toIso8601String(),
        'createdAt': tripToCancel.createdAt.toIso8601String(),
        'deliveryPin': tripToCancel.deliveryPin,
      };

      await PreferencesService.saveRiderCompletedTrip(jsonEncode(completedMap));
      await PreferencesService.clearRiderActiveOrderId();

      setState(() {
        _riderCompletedTrips.insert(0, completedMap);
        _riderActiveTrip = null;
        _riderOtpCtrl.clear();
        _riderTab = 'completed';
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Trip #${tripToCancel.orderNumber} cancelled and recorded.'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
      _fetchRiderPool();
    }
  }


  // ── Available Riders Bottom Sheet (Direct Call & WhatsApp Confirmation) ──
  void _showAvailableRidersSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.85,
          ),
          decoration: const BoxDecoration(
            color: Color(0xFFF8FAFC),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _apiService.getOnlineRiders(),
            builder: (ctx, snapshot) {
              final riders = snapshot.data ?? [];
              final isLoading = snapshot.connectionState == ConnectionState.waiting;

              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Drag Handle
                  Container(
                    margin: const EdgeInsets.only(top: 12, bottom: 8),
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),

                  // Header
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: const BoxDecoration(
                                color: Color(0xFFDCFCE7),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.phone_in_talk_rounded, size: 20, color: Color(0xFF6B926A)),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: const [
                                Text(
                                  'Available ZIPPO Riders',
                                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
                                ),
                                Text(
                                  'Call rider directly to confirm your order',
                                  style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                ),
                              ],
                            ),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, color: Color(0xFF64748B)),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),

                  const Divider(color: Color(0xFFE2E8F0)),

                  if (isLoading)
                    const Padding(
                      padding: EdgeInsets.all(40),
                      child: CircularProgressIndicator(color: Color(0xFF6B926A)),
                    )
                  else if (riders.isEmpty) ...[
                    // No Riders Available Card (Shown when no one is available)
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.03),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: const BoxDecoration(
                              color: Color(0xFFFEF2F2),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.two_wheeler_outlined, size: 32, color: Color(0xFFEF4444)),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'No rider available now',
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: Color(0xFF0F172A)),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'தற்போது ரைடர்கள் யாரும் ஆன்லைனில் இல்லை',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF64748B)),
                          ),
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Text(
                              'For order enquiry contact:',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF334155)),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  icon: const Icon(Icons.phone, size: 14),
                                  label: const Text('6379329930', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF6B926A),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 10),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    _launchPhone('6379329930');
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: ElevatedButton.icon(
                                  icon: const Icon(Icons.phone, size: 14),
                                  label: const Text('7639483476', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF6B926A),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 10),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    _launchPhone('7639483476');
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.chat_bubble_outline, size: 14, color: Color(0xFF6B926A)),
                              label: const Text('WhatsApp Order Enquiry', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF6B926A))),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: Color(0xFF86EFAC)),
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              onPressed: () {
                                Navigator.pop(ctx);
                                _launchWhatsAppEnquiry();
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    // Active Available Riders List (Only shows genuinely available riders)
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        itemCount: riders.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, idx) {
                          final r = riders[idx];
                          final name = r['name']?.toString() ?? 'ZIPPO Rider';
                          final phone = r['phone']?.toString() ?? '';
                          final vehicle = r['vehicleNumber']?.toString() ?? 'Melapalayam Patrol';
                          final isOnline = r['isOnline'] == true;

                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: const Color(0xFFE2E8F0)),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.02),
                                  blurRadius: 4,
                                  offset: const Offset(0, 1),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF22C55E),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 14.5,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                ),
                                if (phone.isNotEmpty)
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF6B926A),
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    ),
                                    icon: const Icon(Icons.phone, size: 14),
                                    label: const Text('Call', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                    onPressed: () => _launchPhone(phone),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                ],
              );
            },
          ),
        );
      },
    );
  }

  // ── Download QR, Share & Policy Bottom Sheet ───────────────────────
  static const String _playStoreShareUrl = 'https://play.google.com/store/apps/details?id=com.zippo.zippompm';

  void _openAppDownloadAndPolicySheet() {
    const String downloadUrl = AppConstants.appDownloadUrl;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(modalCtx).size.height * 0.92,
          ),
          decoration: const BoxDecoration(
            color: Color(0xFFF8FAFC),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 12),

              // Header
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE0F2FE),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.qr_code_scanner_rounded,
                            size: 20,
                            color: Color(0xFF0284C7),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: const [
                            Text(
                              'Download & Share ZIPPO',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            Text(
                              'Play Store, iPhone PWA & Service Guide',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: Color(0xFF64748B),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 22, color: Color(0xFF64748B)),
                      onPressed: () => Navigator.pop(modalCtx),
                    ),
                  ],
                ),
              ),

              const Divider(height: 16, thickness: 1, color: Color(0xFFE2E8F0)),

              // Scrollable Details
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  children: [
                    // QR Code Card
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.04),
                            blurRadius: 12,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF4FBF0),
                              borderRadius: BorderRadius.circular(9999),
                              border: Border.all(color: const Color(0xFFCBEDBC)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: const [
                                Icon(Icons.verified_rounded, size: 12, color: Color(0xFF3A642B)),
                                SizedBox(width: 4),
                                Text(
                                  'Official ZIPPO App QR Code',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF3A642B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0xFFE2E8F0)),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.asset(
                                'assets/download_qr.png',
                                width: 164,
                                height: 164,
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Scan with any Camera or QR Scanner to get ZIPPO on Google Play (Android) or open the iPhone web app.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              color: Color(0xFF475569),
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Play Store Link Box with Copy Button
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFCBD5E1)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.shop_rounded, size: 16, color: Color(0xFF059669)),
                                const SizedBox(width: 8),
                                const Expanded(
                                  child: SelectableText(
                                    _playStoreShareUrl,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                InkWell(
                                  onTap: () {
                                    Clipboard.setData(const ClipboardData(text: _playStoreShareUrl));
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Play Store link copied! 📋'),
                                        backgroundColor: Color(0xFF059669),
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  },
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0F172A),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: const [
                                        Icon(Icons.copy_rounded, size: 11, color: Colors.white),
                                        SizedBox(width: 4),
                                        Text(
                                          'Copy',
                                          style: TextStyle(fontSize: 10.5, color: Colors.white, fontWeight: FontWeight.bold),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 12),

                          // Share Buttons (Play Store Share + iPhone PWA)
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF16A34A),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    elevation: 0,
                                  ),
                                  icon: const Icon(Icons.share_rounded, size: 15),
                                  label: const FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      'Share Play Store',
                                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                  onPressed: () {
                                    Share.share(
                                      '🛵 Download ZIPPO (Melapalayam Express) — Local Shops, Special Offers, Pickup & Drop & Buy For You across Melapalayam & Tirunelveli!\n\n▶ Google Play Store: $_playStoreShareUrl\n📱 iPhone / Web App: $downloadUrl\n\nHelpline: 7639483476 | zippompm@gmail.com',
                                      subject: 'ZIPPO Express App — Google Play & iPhone',
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF0F172A),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    elevation: 0,
                                  ),
                                  icon: const Icon(Icons.phone_iphone_rounded, size: 15),
                                  label: const FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      'iPhone',
                                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                  onPressed: () async {
                                    final uri = Uri.parse(downloadUrl);
                                    if (await canLaunchUrl(uri)) {
                                      await launchUrl(uri, mode: LaunchMode.externalApplication);
                                    }
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // Services & Dual Modes Card
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: const [
                              Icon(Icons.delivery_dining_rounded, size: 17, color: Color(0xFF76C457)),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'ZIPPO Services & Latest Features',
                                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5, color: Color(0xFF0F172A)),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),

                          // Mode 1: Partner Shops & Special Offers
                          Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEFCE8),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFFDE68A)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: const [
                                Row(
                                  children: [
                                    Icon(Icons.storefront_rounded, size: 14, color: Color(0xFF6B926A)),
                                    SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        '1. Partner Shops & Special Offers',
                                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF166534)),
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 3),
                                Text(
                                  'Order directly from 18+ Melapalayam bakeries, cafes, hotels, juice bars, rice mandies, groceries & fresh meat markets with live offers and store prices.',
                                  style: TextStyle(fontSize: 10.5, color: Color(0xFF92400E), height: 1.3),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 8),

                          // Mode 2: Pickup & Drop
                          Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF0FDF4),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFBBF7D0)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: const [
                                Row(
                                  children: [
                                    Icon(Icons.inventory_2_outlined, size: 14, color: Color(0xFF16A34A)),
                                    SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        '2. Pickup & Drop + Buy For You',
                                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF6B926A)),
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 3),
                                Text(
                                  'Send keys, documents, parcels, lunch boxes or request custom shop purchases across Melapalayam & Tirunelveli (3-tier delivery: ₹24 / ₹34 / ₹44 up to 10 km).',
                                  style: TextStyle(fontSize: 10.5, color: Color(0xFF166534), height: 1.3),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 12),
                          const Text(
                            '📍 Delivery Coverage: Melapalayam & surrounds (Palayamkottai, Vannarpettai, Tirunelveli Town, New Bus Stand within 10 km).',
                            style: TextStyle(fontSize: 11, color: Color(0xFF475569), fontWeight: FontWeight.w600, height: 1.35),
                          ),

                          const SizedBox(height: 10),
                          const Text(
                            'Supported Categories (ஆதரிக்கப்படும் பொருட்கள்):',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF334155)),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              _buildServicePill('Medicines & Pharmacy', '💊'),
                              _buildServicePill('Keys & Urgent Docs', '🔑'),
                              _buildServicePill('Grocery & Shop Items', '🛒'),
                              _buildServicePill('Tailoring & Clothes', '🧵'),
                              _buildServicePill('Lunch / Any Food', '🍱'),
                              _buildServicePill('Fresh Meat / Mutton', '🥩'),
                              _buildServicePill('Any Legal Item / Custom', '✍️'),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // Transparent Fare Policy Card
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: const [
                              Icon(Icons.currency_rupee_rounded, size: 18, color: Color(0xFFD97706)),
                              SizedBox(width: 8),
                              Text(
                                'Transparent Pricing Policy',
                                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: Color(0xFF0F172A)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          _buildFareRow('Base Fare (First 2 km)', '₹30'),
                          _buildFareRow('Distance Rate (beyond 2 km)', '₹10 / km'),
                          _buildFareRow('Urgent Priority Delivery', '+₹15'),
                          _buildFareRow('Cross-Zone Area (Palayamkottai / High Ground)', '+₹20'),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // Legal & Security Warning
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF1F2),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFFECDD3)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [
                          Icon(Icons.gavel_rounded, size: 16, color: Color(0xFFE11D48)),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'பாதுகாப்பு விதிமுறைகள்: பணம் (Cash), மதுபானம், போதைப்பொருட்கள், அல்லது பில் இல்லாத மருந்துகள் கொண்டு செல்லப்பட மாட்டாது.\n\nStrict Prohibition: Cash transfers, liquor, illegal items, and unprescribed pharmacy drugs are strictly prohibited.',
                              style: TextStyle(fontSize: 10.5, color: Color(0xFF881337), height: 1.4, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // ZIPPO Customer Support Desk Card
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFF334155)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: const [
                              Icon(Icons.support_agent_rounded, size: 20, color: Color(0xFF38BDF8)),
                              SizedBox(width: 8),
                              Text(
                                'ZIPPO Customer Support Desk',
                                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13.5),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            '📞 Helpline: +91 7639483476 / +91 6379329930\n✉️ Email: zippompm@gmail.com\nNeed order assistance, parcel inquiry, or delivery support? Reach our support team directly.',
                            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11, height: 1.45),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF0284C7),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  ),
                                  icon: const Icon(Icons.phone, size: 13),
                                  label: const Text('Call: 7639483476', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                  onPressed: () => _launchPhone('7639483476'),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF0369A1),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  ),
                                  icon: const Icon(Icons.phone, size: 13),
                                  label: const Text('Call: 6379329930', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                  onPressed: () => _launchPhone('6379329930'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFF38BDF8),
                                    side: const BorderSide(color: Color(0xFF0284C7)),
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  ),
                                  icon: const Icon(Icons.email_outlined, size: 13),
                                  label: const Text('zippompm@gmail.com', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                  onPressed: () => _launchEmail('zippompm@gmail.com'),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF25D366),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(vertical: 8),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  ),
                                  icon: const Icon(Icons.chat, size: 13),
                                  label: const Text('WhatsApp Help', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                  onPressed: () => _launchWhatsAppEnquiry(),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 30),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildServicePill(String label, String icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(icon, style: const TextStyle(fontSize: 12)),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF334155))),
        ],
      ),
    );
  }

  Widget _buildFareRow(String title, String fare) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title, style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569), fontWeight: FontWeight.w500)),
          Text(fare, style: const TextStyle(fontSize: 12, color: Color(0xFF0F172A), fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  // Customer Orders History Bottom Sheet (User order details, contact numbers & live track reopening)
  Future<void> _openCustomerHistorySheet() async {
    String phone = _primaryPhoneCtrl.text.trim();
    if (phone.isEmpty) {
      final profile = await PreferencesService.getCustomerProfile();
      phone = (profile['phone'] ?? '').trim();
    }
    final List<OrderModel> orders = await _fetchCustomerOrders(phone);

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setModalState) {
            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(modalCtx).size.height * 0.88,
              ),
              decoration: const BoxDecoration(
                color: Color(0xFFF8FAFC),
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 12),
                  Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  const SizedBox(height: 12),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE5F6DE),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.receipt_long_rounded,
                                size: 20,
                                color: Color(0xFF3A642B),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'My Orders & History',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                Text(
                                  '${orders.length} order${orders.length == 1 ? '' : 's'} recorded',
                                  style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                ),
                              ],
                            ),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, color: Color(0xFF64748B)),
                          onPressed: () => Navigator.pop(modalCtx),
                        ),
                      ],
                    ),
                  ),
                  const Divider(color: Color(0xFFE2E8F0)),

                  Expanded(
                    child: orders.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(32),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: const [
                                  Icon(Icons.history_toggle_off_rounded, size: 52, color: Color(0xFF94A3B8)),
                                  SizedBox(height: 12),
                                  Text(
                                    'No past orders yet',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF334155)),
                                  ),
                                  SizedBox(height: 6),
                                  Text(
                                    'Book a Pick and Deliver or Buy For Me delivery to track it and contact your rider anytime here.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                            itemCount: orders.length + 1,
                            itemBuilder: (ctx, index) {
                              if (index == orders.length) {
                                return _buildCustomerHistoryHelplineCard();
                              }
                              final order = orders[index];
                              return _buildCustomerHistoryOrderCard(order, modalCtx, setModalState, orders);
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _confirmDeleteLocalOrder(
    OrderModel order,
    StateSetter setModalState,
    List<OrderModel> ordersList,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: const [
            Icon(Icons.delete_outline_rounded, color: Color(0xFFEF4444), size: 22),
            SizedBox(width: 8),
            Text('Delete from Device?', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ],
        ),
        content: Text(
          'Remove Order # from this device history?\n\n'
          '⚠️ Note: This only clears it from this phone\'s history. The order remains recorded in the system.\n\n'
          '(இது உங்கள் போனிலிருந்து மட்டுமே நீக்கப்படும். சர்வரில் இருக்கும்.)',
          style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dlgCtx, false),
            child: const Text('Keep', style: TextStyle(color: Color(0xFF64748B))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(dlgCtx, true),
            child: const Text('Delete (நீக்கு)', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await PreferencesService.removeOrderFromStore(order.id);
      await PreferencesService.removeOrderFromStore(order.orderNumber);
      setModalState(() {
        ordersList.removeWhere((o) => o.id == order.id || o.orderNumber == order.orderNumber);
      });
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Order # deleted from this device.'),
            backgroundColor: const Color(0xFF334155),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Widget _buildCustomerHistoryOrderCard(
    OrderModel order,
    BuildContext modalCtx,
    StateSetter setModalState,
    List<OrderModel> ordersList,
  ) {
    final isDelivered = order.status == 'DELIVERED';
    final isCancelled = order.status == 'CANCELLED';
    final isOngoing = !isDelivered && !isCancelled;
    final isExpanded = _expandedOrderIds.contains(order.id) || _expandedOrderIds.contains(order.orderNumber);

    Color badgeBg;
    Color badgeText;
    String statusLabel;

    switch (order.status) {
      case 'DELIVERED':
        badgeBg = const Color(0xFFE5F6DE);
        badgeText = const Color(0xFF3A642B);
        statusLabel = '✅ DELIVERED';
        break;
      case 'CANCELLED':
        badgeBg = const Color(0xFFFEE2E2);
        badgeText = const Color(0xFFDC2626);
        statusLabel = '❌ CANCELLED';
        break;
      case 'ON_THE_WAY':
        badgeBg = const Color(0xFFFEF3C7);
        badgeText = const Color(0xFFD97706);
        statusLabel = '🚀 ON THE WAY';
        break;
      case 'ITEM_PURCHASED':
        badgeBg = const Color(0xFFF3E8FF);
        badgeText = const Color(0xFF7E22CE);
        statusLabel = '🛍️ ITEMS BOUGHT';
        break;
      case 'RIDER_ASSIGNED':
        badgeBg = const Color(0xFFDBEAFE);
        badgeText = const Color(0xFF1D4ED8);
        statusLabel = '🛵 RIDER ASSIGNED';
        break;
      default:
        badgeBg = const Color(0xFFF1F5F9);
        badgeText = const Color(0xFF475569);
        statusLabel = '⏳ SEARCHING RIDER';
    }

    final hasRider = order.assignedRider != null || (order.riderName != null && order.riderName!.isNotEmpty);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isOngoing ? const Color(0xFF76C457) : const Color(0xFFE2E8F0),
          width: isOngoing ? 1.5 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: isOngoing
                ? const Color(0xFF76C457).withOpacity(0.12)
                : Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Header: Order Number + Status Badge + Big Visible Price Tag + Delete Icon
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Order Number & Status
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '#' + order.orderNumber,
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 14,
                              color: Color(0xFF0F172A),
                              letterSpacing: 0.2,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: badgeBg,
                              borderRadius: BorderRadius.circular(9999),
                            ),
                            child: Text(
                              statusLabel,
                              style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w900, color: badgeText),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _formatFullDateTime(order.createdAt),
                        style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),

                // BOLD PROMINENT PRICE BADGE
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF86EFAC), width: 1.2),
                  ),
                  child: Text(
                    '₹' + order.fare.toString(),
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                      color: Color(0xFF6B926A),
                    ),
                  ),
                ),
                const SizedBox(width: 4),

                // Delete Trash Icon
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Color(0xFFEF4444)),
                  tooltip: 'Delete from device history',
                  padding: const EdgeInsets.all(6),
                  constraints: const BoxConstraints(),
                  splashRadius: 18,
                  onPressed: () => _confirmDeleteLocalOrder(order, setModalState, ordersList),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),

          // Service / Items Summary
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      order.orderType == 'BUY_FOR_ME' ? Icons.shopping_bag_outlined : Icons.inventory_2_outlined,
                      size: 14,
                      color: const Color(0xFF64748B),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        order.orderType == 'BUY_FOR_ME'
                            ? 'Buy For Me (' + (order.shopName ?? 'Market') + ')'
                            : 'Pick and Deliver (' + order.category + ')',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF334155)),
                      ),
                    ),
                  ],
                ),
                if (order.itemsList.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    order.itemsList.join(', '),
                    style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    maxLines: isExpanded ? 6 : 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),

          // Expanded Details: Addresses, Rider info, Live track button
          if (isExpanded) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Pickup & Drop
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Pickup
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.circle, size: 8, color: Color(0xFF10B981)),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    order.pickupAddress,
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (order.pickupPhone != null && order.pickupPhone!.isNotEmpty)
                                    InkWell(
                                      onTap: () => _launchPhone(order.pickupPhone!),
                                      child: Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Row(
                                          children: [
                                            const Icon(Icons.phone, size: 10, color: Color(0xFF0284C7)),
                                            const SizedBox(width: 4),
                                            Text(
                                              'Pickup Contact: ' + order.pickupPhone!,
                                              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF0284C7)),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 4),
                          child: Divider(height: 1, color: Color(0xFFE2E8F0)),
                        ),
                        // Drop
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.location_on, size: 10, color: Color(0xFFEF4444)),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    order.dropAddress,
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (order.dropPhone != null && order.dropPhone!.isNotEmpty)
                                    InkWell(
                                      onTap: () => _launchPhone(order.dropPhone!),
                                      child: Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Row(
                                          children: [
                                            const Icon(Icons.phone, size: 10, color: Color(0xFF0284C7)),
                                            const SizedBox(width: 4),
                                            Text(
                                              'Drop Contact: ' + order.dropPhone!,
                                              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF0284C7)),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Assigned Rider
                  if (hasRider) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFF86EFAC)),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(6),
                                decoration: const BoxDecoration(
                                  color: Color(0xFFDCFCE7),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.two_wheeler_rounded, size: 16, color: Color(0xFF6B926A)),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      order.riderName ?? 'Assigned Rider',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Color(0xFF14532D)),
                                    ),
                                    Text(
                                      order.riderPhone ?? 'Rider on duty',
                                      style: const TextStyle(fontSize: 10.5, color: Color(0xFF166534)),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (order.riderPhone != null && order.riderPhone!.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF6B926A),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(vertical: 7),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                    icon: const Icon(Icons.phone, size: 12),
                                    label: const Text('Call Rider', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                    onPressed: () => _launchPhone(order.riderPhone!),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF25D366),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(vertical: 7),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                    icon: const Icon(Icons.chat, size: 12),
                                    label: const Text('WhatsApp', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                    onPressed: () => _launchWhatsApp(order.riderPhone!, order.orderNumber),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isOngoing ? const Color(0xFF76C457) : const Color(0xFF0F172A),
                        foregroundColor: isOngoing ? const Color(0xFF0F172A) : Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: Icon(
                        isOngoing ? Icons.navigation_rounded : Icons.visibility_rounded,
                        size: 14,
                      ),
                      label: Text(
                        isOngoing ? '📍 Live Track Order' : 'View Full Order Details',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900),
                      ),
                      onPressed: () {
                        if (isOngoing) {
                          Navigator.pop(modalCtx);
                          setState(() {
                            _activeOrder = order;
                            _showTrackingModal = true;
                          });
                        } else {
                          _showOrderFullDetailsModal(order: order);
                        }
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Expand / Collapse Bar
          InkWell(
            onTap: () {
              setModalState(() {
                if (isExpanded) {
                  _expandedOrderIds.remove(order.id);
                  _expandedOrderIds.remove(order.orderNumber);
                } else {
                  _expandedOrderIds.add(order.id);
                  _expandedOrderIds.add(order.orderNumber);
                }
              });
            },
            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: const BoxDecoration(
                color: Color(0xFFF8FAFC),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
                border: Border(top: BorderSide(color: Color(0xFFF1F5F9))),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    isExpanded ? 'Hide details ▲' : 'Tap for full details ▼ (விபரம் காண்க)',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF0284C7)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerHistoryHelplineCard() {
    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 20),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: const [
              Icon(Icons.support_agent_rounded, size: 20, color: Color(0xFF38BDF8)),
              SizedBox(width: 8),
              Text(
                'ZIPPO Customer Support Desk',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13.5),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            '📞 Helpline: +91 7639483476 / +91 6379329930\n✉️ Email: zippompm@gmail.com\nHave any delivery questions, app enquiries, or order support? Contact directly 24/7.',
            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11, height: 1.45),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.phone, size: 13),
                  label: const Text('Call: 7639483476', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                  onPressed: () => _launchPhone('7639483476'),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0369A1),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.phone, size: 13),
                  label: const Text('Call: 6379329930', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                  onPressed: () => _launchPhone('6379329930'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF38BDF8),
                    side: const BorderSide(color: Color(0xFF0284C7)),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.email_outlined, size: 13),
                  label: const Text('zippompm@gmail.com', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                  onPressed: () => _launchEmail('zippompm@gmail.com'),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.chat, size: 13),
                  label: const Text('WhatsApp Help', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                  onPressed: () => _launchWhatsAppEnquiry(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCustomerHistoryIconButton() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          setState(() {
            _activeBottomNavTab = 'history';
          });
        },
        borderRadius: BorderRadius.circular(9999),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A).withOpacity(0.75),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFF334155).withOpacity(0.8)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.15),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              const Icon(
                Icons.receipt_long_rounded,
                color: Color(0xFFE2E8F0),
                size: 20,
              ),
              if (_activeOrder != null)
                Positioned(
                  top: -2,
                  right: -2,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: const Color(0xFF76C457),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF76C457).withOpacity(0.8),
                          blurRadius: 4,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ==========================================
  // ROOT BUILD METHOD
  // ==========================================
  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_showTrackingModal) {
          setState(() => _showTrackingModal = false);
          return;
        }
        if (_showNotificationDrawer) {
          setState(() => _showNotificationDrawer = false);
          return;
        }
        if (_currentViewMode == 'customer') {
          if (_storeSelectedShopId != null) {
            if (_freshMeatSelectedType != null) {
              setState(() => _freshMeatSelectedType = null);
              return;
            }
            if (_stationarySelectedType != null) {
              setState(() => _stationarySelectedType = null);
              return;
            }
            setState(() {
              _storeSelectedShopId = null;
              _shopSelectedSubCategory = null;
              _isBottomNavVisible = true;
            });
            return;
          }
          if (_storeSelectedCategory != null || _storeSearchQuery.isNotEmpty) {
            setState(() {
              _storeSelectedCategory = null;
              _storeSearchQuery = '';
              _storeSearchCtrl.clear();
              _isBottomNavVisible = true;
            });
            return;
          }
          if (_activeBottomNavTab != 'delivery') {
            setState(() {
              _activeBottomNavTab = 'delivery';
              _activeTab = 'buy';
              _isBottomNavVisible = true;
            });
            return;
          }
        }
        // Already at root Home screen -> close app cleanly
        SystemNavigator.pop();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Color(0xFFF8FAFC),
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        floatingActionButton: (_currentViewMode == 'customer' &&
                !_showTrackingModal &&
                (_activeTab == 'pickup' ||
                    (_storeSelectedCategory == null &&
                        _storeSelectedShopId == null &&
                        _storeSearchQuery.isEmpty &&
                        _storeCartItems.isEmpty)))
            ? Modern270CallOrderButton(
                onTap: _showAvailableRidersSheet,
              )
            : null,
        floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
        body: Stack(
          children: [
            if (_currentViewMode == 'customer')
              NotificationListener<UserScrollNotification>(
                onNotification: (notification) {
                  if (notification.metrics.axis == Axis.vertical) {
                    if (notification.direction == ScrollDirection.reverse) {
                      if (_isBottomNavVisible) {
                        setState(() => _isBottomNavVisible = false);
                      }
                    } else if (notification.direction == ScrollDirection.forward) {
                      if (!_isBottomNavVisible) {
                        setState(() => _isBottomNavVisible = true);
                      }
                    }
                  }
                  return false;
                },
                child: _buildCustomerView(),
              ),
            if (_currentViewMode == 'rider') _buildRiderView(),
            if (_currentViewMode == 'inspector') SafeArea(child: _buildStateInspectorView()),

            // Bottom Menu (Delivery & History) - Commented out for later use
            // if (_currentViewMode == 'customer' && !_showTrackingModal)
            //   AnimatedPositioned(
            //     duration: const Duration(milliseconds: 240),
            //     curve: Curves.easeOutCubic,
            //     left: 64,
            //     right: 64,
            //     bottom: _isBottomNavVisible ? 14 : -80,
            //     child: AnimatedOpacity(
            //       duration: const Duration(milliseconds: 180),
            //       opacity: _isBottomNavVisible ? 1.0 : 0.0,
            //       child: _buildCustomerFloatingBottomBar(),
            //     ),
            //   ),

            // Notification Center Drawer Popup
            if (_showNotificationDrawer && (_currentViewMode == 'customer' || _currentViewMode == 'rider'))
              _buildNotificationDrawer(),

            // Full-screen Tracking Modal Sheet
            if (_showTrackingModal && _activeOrder != null)
              Positioned.fill(child: _buildCustomerTrackingModal()),
          ],
        ),
      ),
      ),
    );
  }

  Future<void> _deleteInAppNotificationWithUndo(Map<String, dynamic> item) async {
    final notifId = item['id']?.toString() ?? '';
    final index = _inAppNotifications.indexOf(item);
    setState(() {
      _inAppNotifications.remove(item);
    });
    await PreferencesService.removeInAppNotification(notifId);

    if (!mounted) return;
    _undoSnackBarTimer?.cancel();
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Icon(Icons.delete_sweep_rounded, color: Colors.white, size: 16),
            SizedBox(width: 8),
            Text(
              'Notification removed',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF0F172A),
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        action: SnackBarAction(
          label: 'UNDO',
          textColor: const Color(0xFF22C55E),
          onPressed: () async {
            _undoSnackBarTimer?.cancel();
            if (index >= 0 && index <= _inAppNotifications.length) {
              _inAppNotifications.insert(index, item);
            } else {
              _inAppNotifications.add(item);
            }
            setState(() {});
            await PreferencesService.restoreInAppNotification(item);
          },
        ),
      ),
    );
    _undoSnackBarTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
      }
    });
  }

  // Live In-App Notification Center Drawer
  Widget _buildNotificationDrawer() {
    final topOffset = MediaQuery.of(context).padding.top + 74;
    final hasActiveOrder = _activeOrder != null;

    return Positioned(
      top: topOffset,
      left: 16,
      right: 16,
      child: Material(
        color: Colors.transparent,
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.72,
          ),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFFE2E8F0)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.18),
                blurRadius: 30,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: const BoxDecoration(
                          color: Color(0xFFE5F6DE),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.notifications_active_rounded, size: 15, color: Color(0xFF467D32)),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Live Alerts & Notifications',
                        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: Color(0xFF0F172A)),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      if (_inAppNotifications.isNotEmpty)
                        InkWell(
                          onTap: () async {
                            await PreferencesService.clearInAppNotifications();
                            if (mounted) setState(() => _inAppNotifications = []);
                          },
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            child: Text(
                              'Clear All',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF94A3B8)),
                            ),
                          ),
                        ),
                      GestureDetector(
                        onTap: () => setState(() => _showNotificationDrawer = false),
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: const BoxDecoration(
                            color: Color(0xFFF1F5F9),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.close, size: 14, color: Color(0xFF64748B)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Content Body
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // 1. Live Active Order Card (Real)
                      if (hasActiveOrder) ...[
                        InkWell(
                          onTap: () {
                            setState(() {
                              _showNotificationDrawer = false;
                              _showTrackingModal = true;
                            });
                          },
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF0FDF4),
                              border: Border.all(color: const Color(0xFF86EFAC), width: 1.5),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFDCFCE7),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(Icons.delivery_dining_rounded, size: 18, color: Color(0xFF6B926A)),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            'Order #' + _activeOrder!.orderNumber,
                                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: Color(0xFF14532D)),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF6B926A),
                                              borderRadius: BorderRadius.circular(999),
                                            ),
                                            child: const Text(
                                              'LIVE TRACK',
                                              style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w900, color: Colors.white),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        'Status: ' + _activeOrder!.status + ' • ₹' + _activeOrder!.fare.toString(),
                                        style: const TextStyle(fontSize: 11, color: Color(0xFF166534), fontWeight: FontWeight.w600),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],



                      // 3. In-App Notifications List with Left-Swipe Dismiss and Delete Icon
                      if (_inAppNotifications.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            children: const [
                              Icon(Icons.swipe_left_rounded, size: 13, color: Color(0xFF94A3B8)),
                              SizedBox(width: 4),
                              Text(
                                'Swipe left or tap trash icon to delete notification',
                                style: TextStyle(fontSize: 10, color: Color(0xFF94A3B8), fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                        ..._inAppNotifications.map((n) {
                          final notifKey = ValueKey(n['id']?.toString() ?? UniqueKey().toString());
                          return Dismissible(
                            key: notifKey,
                            direction: DismissDirection.endToStart, // Swipe left
                            background: Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.only(right: 16),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEF4444),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              alignment: Alignment.centerRight,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: const [
                                  Text(
                                    'Delete',
                                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                                  ),
                                  SizedBox(width: 6),
                                  Icon(Icons.delete_rounded, color: Colors.white, size: 18),
                                ],
                              ),
                            ),
                            onDismissed: (_) {
                              _deleteInAppNotificationWithUndo(n);
                            },
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                border: Border.all(color: const Color(0xFFE2E8F0)),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    margin: const EdgeInsets.only(top: 5),
                                    decoration: const BoxDecoration(
                                      color: Color(0xFF0284C7),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          n['title'] ?? 'Alert',
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Color(0xFF0F172A)),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          n['body'] ?? '',
                                          style: const TextStyle(fontSize: 10.5, color: Color(0xFF475569), height: 1.3),
                                        ),
                                      ],
                                    ),
                                  ),
                                  // Dedicated Delete Icon Button
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Color(0xFF94A3B8)),
                                    tooltip: 'Delete notification',
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    splashRadius: 16,
                                    onPressed: () => _deleteInAppNotificationWithUndo(n),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ],

                      // 4. Clean Empty State (When no active order and no notifications)
                      if (!hasActiveOrder && _inAppNotifications.isEmpty && _activeRidersCount == 0) ...[
                        const SizedBox(height: 16),
                        const Icon(Icons.notifications_none_rounded, size: 36, color: Color(0xFFCBD5E1)),
                        const SizedBox(height: 8),
                        const Text(
                          'No new notifications',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF475569)),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Real-time alerts will appear here when an order is placed, claimed, or delivered.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => setState(() => _showNotificationDrawer = false),
                  style: TextButton.styleFrom(
                    backgroundColor: const Color(0xFFF1F5F9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  child: const Text('Close', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11, color: Color(0xFF475569))),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

    // ── DEDICATED SHOP VIEW (WITH DISTINCT TOP BAR & IMMEDIATE PRODUCTS) ───────────────
  Widget _buildDedicatedShopView() {
    final shop = _storeShops.firstWhere(
      (s) => s.shopId == _storeSelectedShopId,
      orElse: () => _storeShops.first,
    );
    final isOpen = shop.isOpenNow;

    return Stack(
      children: [
        Column(
          children: [
            // Dedicated Top Shop Header (Collapses smoothly when scrolling bottom-to-top)
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 240),
              sizeCurve: Curves.easeOutCubic,
              crossFadeState: _isBottomNavVisible
                  ? CrossFadeState.showFirst
                  : CrossFadeState.showSecond,
              firstChild: _buildDedicatedShopTopBar(shop, isOpen),
              secondChild: _buildCompactDedicatedShopTopBar(shop, isOpen),
            ),

            // Products directly below the dedicated shop header
            Expanded(
              child: _buildShopCatalogView(),
            ),
          ],
        ),

        // Floating Bottom-Right MENU Button (inside shop)
        Positioned(
          right: 16,
          bottom: _storeCartItems.isNotEmpty ? 84 : 20,
          child: _buildFloatingMenuButton(),
        ),

        // Floating Bottom Cart Bar (when cart has items)
        if (_storeCartItems.isNotEmpty)
          Positioned(
            left: 14,
            right: 14,
            bottom: 14,
            child: _buildFloatingCartBar(),
          ),
      ],
    );
  }

  Widget _buildInShopDarkSearchBar(StoreShopItem shop) {
    return Container(
      height: 38,
      decoration: BoxDecoration(
        color: const Color(0xFF334155).withOpacity(0.55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF475569).withOpacity(0.6)),
      ),
      child: TextField(
        controller: _storeSearchCtrl,
        onChanged: (val) {
          setState(() => _storeSearchQuery = val.trim().toLowerCase());
          _resetShopCatalogScroll(animate: true);
        },
        style: const TextStyle(fontSize: 12, color: Colors.white),
        decoration: InputDecoration(
          hintText: 'Search items in ${shop.name}...',
          hintStyle: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
          prefixIcon: const Icon(Icons.search_rounded, size: 17, color: Color(0xFF94A3B8)),
          prefixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 34),
          suffixIcon: _storeSearchQuery.isNotEmpty
              ? GestureDetector(
                  onTap: () {
                    setState(() {
                      _storeSearchCtrl.clear();
                      _storeSearchQuery = '';
                    });
                    _resetShopCatalogScroll(animate: true);
                  },
                  child: const Icon(Icons.close_rounded, size: 16, color: Colors.white70),
                )
              : null,
          border: InputBorder.none,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
        ),
      ),
    );
  }

  Widget _buildCompactDedicatedShopTopBar(StoreShopItem shop, bool isOpen) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(24),
          bottomRight: Radius.circular(24),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.18),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: EdgeInsets.fromLTRB(14, MediaQuery.of(context).padding.top + 10, 14, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: () {
                  setState(() {
                    _storeSelectedShopId = null;
                    _freshMeatSelectedType = null;
                    _stationarySelectedType = null;
                    _shopSelectedSubCategory = null;
                    _storeSearchQuery = '';
                    _storeSearchCtrl.clear();
                    _isBottomNavVisible = true;
                  });
                },
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 18),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildShopNameSplit(
                  shop.name,
                  engStyle: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: isOpen ? const Color(0xFF22C55E).withOpacity(0.2) : const Color(0xFFEF4444).withOpacity(0.2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: isOpen ? const Color(0xFF22C55E) : const Color(0xFFEF4444)),
                ),
                child: Text(
                  isOpen ? 'OPEN' : 'CLOSED',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                    color: isOpen ? const Color(0xFF4ADE80) : const Color(0xFFFCA5A5),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _buildInShopDarkSearchBar(shop),
        ],
      ),
    );
  }

  Widget _buildDedicatedShopTopBar(StoreShopItem shop, bool isOpen) {
    final totalCartQty = _storeCartItems.values.fold(0, (sum, i) => sum + (i['qty'] as int));

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F172A), Color(0xFF1E293B), Color(0xFF132238)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(24),
          bottomRight: Radius.circular(24),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.18),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: EdgeInsets.fromLTRB(16, MediaQuery.of(context).padding.top + 8, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Row: Back Button, Shop Image, Shop Name & Rating/Status, Cart Badge
          Row(
            children: [
              GestureDetector(
                onTap: () {
                  setState(() {
                    _storeSelectedShopId = null;
                    _freshMeatSelectedType = null;
                    _stationarySelectedType = null;
                    _shopSelectedSubCategory = null;
                    _storeSearchQuery = '';
                    _storeSearchCtrl.clear();
                  });
                },
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white.withOpacity(0.18)),
                  ),
                  child: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 20),
                ),
              ),
              const SizedBox(width: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: _buildSmartImage(
                    shop.coverUrl,
                    fit: BoxFit.cover,
                    fallback: Container(
                      color: const Color(0xFF334155),
                      child: const Icon(Icons.storefront_rounded, color: Colors.white70, size: 22),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildShopNameSplit(
                      shop.name,
                      engStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: const Color(0xFF6B926A).withOpacity(0.2),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFF6B926A).withOpacity(0.5)),
                          ),
                          child: Text(
                            shop.category.toUpperCase(),
                            style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Color(0xFFD4AF37)),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: isOpen ? const Color(0xFF16A34A).withOpacity(0.2) : const Color(0xFFDC2626).withOpacity(0.2),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: isOpen ? const Color(0xFF22C55E) : const Color(0xFFEF4444)),
                          ),
                          child: Text(
                            isOpen ? '● OPEN NOW' : '● CLOSED (Opens ${StoreShopItem.format12Hr(shop.openTime)})',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: isOpen ? const Color(0xFF4ADE80) : const Color(0xFFF87171),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6B926A),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.star_rounded, size: 11.5, color: Colors.white),
                        const SizedBox(width: 2.5),
                        Text(
                          '${shop.rating}',
                          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                  if (_storeCartItems.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF6B926A),
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF6B926A).withOpacity(0.4),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.shopping_bag_outlined, size: 13, color: Colors.white),
                          const SizedBox(width: 3),
                          Text(
                            '$totalCartQty',
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),

          const SizedBox(height: 8),

          // Address below shop name, followed by full opening-closing time
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(Icons.location_on_rounded, size: 12.5, color: Color(0xFF94A3B8)),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  shop.landmark,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Color(0xFFCBD5E1), fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              const Icon(Icons.access_time_rounded, size: 12, color: Color(0xFF94A3B8)),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  shop.formattedHours,
                  style: const TextStyle(fontSize: 11, color: Color(0xFFCBD5E1), fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // In-Shop Live Search Bar
          _buildInShopDarkSearchBar(shop),
        ],
      ),
    );
  }

  // Compact Customer Header Strip (Normal seamless location & active riders row when scrolled)
  Widget _buildCompactCustomerHeader() {
    final locText = _buyDropCtrl.text.trim().isNotEmpty
        ? _buyDropCtrl.text.trim()
        : (_isAutoLocating ? 'Detecting location...' : 'Melapalayam, Tirunelveli');
    return Container(
      color: const Color(0xFFF8FAFC),
      padding: EdgeInsets.fromLTRB(16, MediaQuery.of(context).padding.top + 8, 16, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () => _detectCurrentGPS('storeDrop'),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: const BoxDecoration(
                      color: Color(0xFFF1F5F9),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.location_on_rounded, size: 15, color: Color(0xFF6B926A)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      locText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF0F172A),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: _activeRidersCount > 0 ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: _activeRidersCount > 0 ? const Color(0xFF86EFAC) : const Color(0xFFE2E8F0),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _BlinkingLiveDot(isActive: _activeRidersCount > 0, size: 8),
                const SizedBox(width: 6),
                Text(
                  '$_activeRidersCount Online',
                  style: TextStyle(
                    color: _activeRidersCount > 0 ? const Color(0xFF166534) : const Color(0xFF64748B),
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------
  // 2. VIEW A: CUSTOMER GUEST VIEW
  // ----------------------------------------------------
  Widget _buildCustomerView() {
    if (_activeBottomNavTab == 'delivery' && _activeTab == 'buy' && _storeSelectedShopId != null) {
      return _buildDedicatedShopView();
    }
    return Column(
      children: [
        // Customer Header With Organic Modern Curve (Collapses smoothly on scroll)
        AnimatedCrossFade(
          duration: const Duration(milliseconds: 240),
          sizeCurve: Curves.easeOutCubic,
          crossFadeState: _isBottomNavVisible
              ? CrossFadeState.showFirst
              : CrossFadeState.showSecond,
          secondChild: _buildCompactCustomerHeader(),
          firstChild: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF0F172A), Color(0xFF1E293B), Color(0xFF162A1A)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.only(
              bottomLeft: Radius.circular(32),
              bottomRight: Radius.circular(32),
            ),
            boxShadow: [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 15,
                offset: Offset(0, 6),
              ),
            ],
          ),
          padding: EdgeInsets.fromLTRB(18, MediaQuery.of(context).padding.top + 30, 18, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        GestureDetector(
                          onTap: () {
                            if (_currentViewMode != 'customer') {
                              setState(() => _currentViewMode = 'customer');
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.15),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.asset(
                                'assets/logo.png',
                                cacheWidth: 90,
                                cacheHeight: 90,
                                width: 40,
                                height: 40,
                                fit: BoxFit.contain,
                                errorBuilder: (context, error, stackTrace) => Container(
                                  width: 40,
                                  height: 40,
                                  color: const Color(0xFF6B926A),
                                  child: const Icon(Icons.two_wheeler_rounded, color: Colors.white, size: 22),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(
                                    'ZIPPO',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 18,
                                      letterSpacing: 0.8,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        colors: [Color(0xFFD4AF37), Color(0xFFF59E0B)],
                                      ),
                                      borderRadius: BorderRadius.circular(9999),
                                    ),
                                    child: const Text(
                                      'மேலப்பாளையம்',
                                      style: TextStyle(color: Color(0xFF14532D), fontSize: 9, fontWeight: FontWeight.w900),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  _BlinkingLiveDot(isActive: _activeRidersCount > 0, size: 7),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      _activeRidersCount > 0
                                          ? '$_activeRidersCount ${_activeRidersCount == 1 ? 'Rider' : 'Riders'} Online'
                                          : '0 Riders Online',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: _activeRidersCount > 0 ? const Color(0xFFFDE68A) : Colors.white70,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 10.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),

                  // Header actions: Notification Bell & Discreet Rider Portal
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Dedicated Notification Bell with vibrant green unread state
                      GestureDetector(
                        onTap: () async {
                          await PreferencesService.markNotificationsAsRead();
                          final notifs = await PreferencesService.getInAppNotifications();
                          if (mounted) {
                            setState(() {
                              _inAppNotifications = notifs;
                              _showNotificationDrawer = !_showNotificationDrawer;
                            });
                          }
                        },
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: _hasUnreadNotifications
                                ? const Color(0xFF22C55E).withOpacity(0.22)
                                : const Color(0xFF1E293B).withOpacity(0.9),
                            border: Border.all(
                              color: _hasUnreadNotifications
                                  ? const Color(0xFF22C55E)
                                  : const Color(0xFF334155),
                              width: _hasUnreadNotifications ? 1.5 : 1.0,
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _hasUnreadNotifications
                                ? Icons.notifications_active_rounded
                                : Icons.notifications_none_rounded,
                            color: _hasUnreadNotifications
                                ? const Color(0xFF22C55E)
                                : const Color(0xFF94A3B8),
                            size: 19,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),

                      // Shield Trigger: Single Tap -> QR & Policy Sheet | Double Tap -> Rider/Admin Portal
                      GestureDetector(
                        onTap: () => _openAppDownloadAndPolicySheet(),
                        onDoubleTap: () async {
                          final isAdmin = await PreferencesService.isAdminLoggedIn();
                          if (isAdmin) {
                            if (!mounted) return;
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const AdminShellScreen()),
                            );
                            return;
                          }
                          setState(() => _currentViewMode = 'rider');
                          if (_isRiderLoggedIn) {
                            PreferencesService.saveLastViewMode('rider');
                          }
                        },
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E293B).withOpacity(0.9),
                            border: Border.all(color: const Color(0xFF334155)),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.shield_outlined, color: Color(0xFF94A3B8), size: 16),
                        ),
                      ),
                      const SizedBox(width: 6),

                      // Shop '+' Icon: Shop Owner Login Portal
                      GestureDetector(
                        onTap: () => _openShopOwnerLoginDialog(),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E293B).withOpacity(0.9),
                            border: Border.all(color: const Color(0xFF6B926A)),
                            shape: BoxShape.circle,
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              const Icon(Icons.storefront_rounded, color: Color(0xFFD4AF37), size: 17),
                              Positioned(
                                top: 2,
                                right: 2,
                                child: Container(
                                  padding: const EdgeInsets.all(1.5),
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF6B926A),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Text(
                                    '+',
                                    style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w900),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),

              const SizedBox(height: 16),

              // Tactile Pill Service Buttons (BUY FOR ME FIRST, PICK AND DELIVER NEXT)
              Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A).withOpacity(0.55),
                        border: Border.all(color: const Color(0xFF334155).withOpacity(0.7)),
                        borderRadius: BorderRadius.circular(9999),
                      ),
                      padding: const EdgeInsets.all(4),
                      child: Row(
                        children: [
                          Expanded(
                            child: _buildServiceTabButton('buy', Icons.storefront_rounded, 'Buy For Me'),
                          ),
                          Expanded(
                            child: _buildServiceTabButton('pickup', Icons.inventory_2_outlined, 'Pick and Deliver'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Separate History Icon Button (User Order Details, Contact & Live Track)
                  _buildCustomerHistoryIconButton(),
                ],
              ),
            ],
          ),
        ),
        ),

        // Scrollable Form Body: Buy For Me uses try.html experience, Pick and Deliver uses existing old UI
        Expanded(
          child: _activeBottomNavTab == 'history'
              ? _buildEmbeddedCustomerHistoryView()
              : (_activeBottomNavTab == 'pickup' || _activeTab == 'pickup')
                  ? ListView(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
                      children: [
                    // Active Order Banner (if exists and ongoing)
                    if (_activeOrder != null && !_activeOrder!.isDelivered && !_activeOrder!.isCancelled) ...[
                      _buildActiveOrderBanner(),
                      const SizedBox(height: 12),
                    ],

                    // Contact Phone Card (Stored Locally)
                    _buildContactPhoneCard(),

                    const SizedBox(height: 12),

                    // Existing Pick and Deliver Form (Followed 100% Intact)
                    _buildPickupFormGroup(),

                    const SizedBox(height: 12),

                    // Urgent Priority Card
                    _buildUrgentPriorityCard(),

                    const SizedBox(height: 14),

                    // Modern Fare Engine & Action Button Bar (Payment Card)
                    _buildFareEngineActionCard(),

                    const SizedBox(height: 14),

                    // Safety Legal Warning Banner (Amber) - Moved below payment card
                    const LegalWarningBanner(),

                    const SizedBox(height: 24),
                  ],
                )
              : _buildBuyForMeStoreView(),
        ),
      ],
    );
  }

  Widget _buildServiceTabButton(String tab, IconData icon, String label) {
    final isSelected = (_activeBottomNavTab == 'delivery' && tab == 'buy') ||
        (_activeBottomNavTab == 'pickup' && tab == 'pickup');
    return GestureDetector(
      onTap: () => setState(() {
        _activeTab = tab;
        _activeBottomNavTab = (tab == 'buy') ? 'delivery' : 'pickup';
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF76C457) : Colors.transparent,
          borderRadius: BorderRadius.circular(9999),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: const Color(0xFF76C457).withOpacity(0.45),
                    blurRadius: 16,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 14,
              color: isSelected ? const Color(0xFF0F172A) : const Color(0xFFCBD5E1),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: isSelected ? const Color(0xFF0F172A) : const Color(0xFFCBD5E1),
                fontWeight: FontWeight.w900,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Floating Active Orders Banner (supports multiple concurrent active orders)
  Widget _buildActiveOrderBanner() {
    final ordersToShow = _customerActiveOrders.isNotEmpty
        ? _customerActiveOrders
        : (_activeOrder != null ? [_activeOrder!] : <OrderModel>[]);
    if (ordersToShow.isEmpty) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: ordersToShow.map((ord) {
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
            border: Border.all(color: const Color(0xFF76C457).withOpacity(0.4)),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0F172A).withOpacity(0.08),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFF76C457).withOpacity(0.2),
                        border: Border.all(color: const Color(0xFF76C457).withOpacity(0.4)),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(Icons.alt_route_rounded, color: Color(0xFF76C457), size: 18),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: ord.shopName != null && ord.shopName!.isNotEmpty
                                    ? _buildShopNameSplit(
                                        ord.shopName!,
                                        engStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                                        tamilStyle: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600, fontSize: 10),
                                      )
                                    : const Text(
                                        'Active Order',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                                      ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF76C457),
                                  borderRadius: BorderRadius.circular(9999),
                                ),
                                child: Text(
                                  '#${ord.orderNumber}',
                                  style: const TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.w900, fontSize: 9.5),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            '${ord.status.replaceAll('_', ' ')}${ord.riderName != null ? ' • ${ord.riderName}' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xFFA7DF92), fontSize: 10, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF76C457),
                  foregroundColor: const Color(0xFF0F172A),
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                  shadowColor: const Color(0xFF76C457).withOpacity(0.45),
                ),
                onPressed: () => setState(() {
                  _activeOrder = ord;
                  _showTrackingModal = true;
                }),
                child: const Text('Track', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11)),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  // Contact Phone Card (Reverted to White Background UI)
  Widget _buildContactPhoneCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 10, offset: const Offset(0, 3)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: const [
                  Icon(Icons.phone_outlined, size: 13, color: Color(0xFF467D32)),
                  SizedBox(width: 5),
                  Text(
                    'CUSTOMER MOBILE (கைபேசி எண்)',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 10.5, color: Color(0xFF334155), letterSpacing: 0.5),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFE5F6DE),
                  borderRadius: BorderRadius.circular(9999),
                ),
                child: const Text(
                  'Stored Locally',
                  style: TextStyle(color: Color(0xFF3A642B), fontWeight: FontWeight.bold, fontSize: 9),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Phone Field with +91 Prefix
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12),
                  child: Text('+91', style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF64748B), fontSize: 12)),
                ),
                Expanded(
                  child: TextField(
                    controller: _primaryPhoneCtrl,
                    keyboardType: TextInputType.phone,
                    maxLength: 10,
                    style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF0F172A), fontSize: 12),
                    decoration: const InputDecoration(
                      hintText: '10-digit mobile number',
                      hintStyle: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                      border: InputBorder.none,
                      counterText: '',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 10),
                    ),
                    onChanged: (val) {
                      PreferencesService.saveCustomerProfile('Guest', val);
                      _syncPhoneCheckboxes();
                    },
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 8),

          // Checkboxes
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              GestureDetector(
                onTap: () {
                  setState(() {
                    _isSenderMe = !_isSenderMe;
                    _syncPhoneCheckboxes();
                  });
                },
                child: Row(
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: Checkbox(
                        value: _isSenderMe,
                        activeColor: const Color(0xFF76C457),
                        onChanged: (v) {
                          setState(() {
                            _isSenderMe = v ?? false;
                            _syncPhoneCheckboxes();
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Text('I am the Sender', style: TextStyle(fontSize: 11, color: Color(0xFF475569))),
                  ],
                ),
              ),
              GestureDetector(
                onTap: () {
                  setState(() {
                    _isReceiverMe = !_isReceiverMe;
                    _syncPhoneCheckboxes();
                  });
                },
                child: Row(
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: Checkbox(
                        value: _isReceiverMe,
                        activeColor: const Color(0xFF76C457),
                        onChanged: (v) {
                          setState(() {
                            _isReceiverMe = v ?? false;
                            _syncPhoneCheckboxes();
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Text('I am the Receiver', style: TextStyle(fontSize: 11, color: Color(0xFF475569))),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),

          // Secondary Contacts
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Pickup Contact', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF64748B))),
                    const SizedBox(height: 3),
                    TextField(
                      controller: _pickupPhoneCtrl,
                      keyboardType: TextInputType.phone,
                      style: const TextStyle(fontSize: 11),
                      decoration: _cleanInputDecoration("Sender's Phone"),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Drop Contact', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF64748B))),
                    const SizedBox(height: 3),
                    TextField(
                      controller: _dropPhoneCtrl,
                      keyboardType: TextInputType.phone,
                      style: const TextStyle(fontSize: 11),
                      decoration: _cleanInputDecoration("Receiver's Phone"),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // Pickup & Drop Form Group
  Widget _buildPickupFormGroup() {
    return Column(
      children: [
        // Category Pills Grid (6 items in 3 columns)
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFE2E8F0)),
            boxShadow: [
              BoxShadow(color: Colors.black.withOpacity(0.02), blurRadius: 6, offset: const Offset(0, 2)),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'ITEM CATEGORY (பொருள் வகை)',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 10.5, color: Color(0xFF334155), letterSpacing: 0.5),
              ),
              const SizedBox(height: 10),
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 1.5,
                children: AppConstants.prototypeCategories.map((item) {
                  final isSelected = _selectedCategory == item['id'];
                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        _selectedCategory = item['id']!;
                        _selectedCategoryLabel = '${item['emoji']} ${item['label']}';
                      });
                    },
                    child: Container(
                      decoration: BoxDecoration(
                        color: isSelected ? const Color(0xFFF4FBF0) : Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isSelected ? const Color(0xFF76C457) : const Color(0xFFE2E8F0),
                          width: isSelected ? 1.6 : 1,
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(item['emoji']!, style: const TextStyle(fontSize: 16)),
                          const SizedBox(height: 2),
                          Text(
                            item['label']!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                              color: isSelected ? const Color(0xFF172E12) : const Color(0xFF334155),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),

              if (_selectedCategory == 'Custom') ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _customItemCtrl,
                  style: const TextStyle(fontSize: 12),
                  decoration: _cleanInputDecoration('Specify item details (பொருள் விபரங்கள்)...'),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 12),

        // Pickup Location Field
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          margin: const EdgeInsets.only(top: 3),
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: const Color(0xFF76C457),
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0xFFCBEDBC), width: 2),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: const [
                              Text(
                                'PICKUP ADDRESS',
                                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11, color: Color(0xFF334155)),
                              ),
                              Text(
                                '(பொருளை எடுக்கும் இடம்)',
                                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 9.5, color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () => _detectCurrentGPS('pickup'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE5F6DE),
                        border: Border.all(color: const Color(0xFFCBEDBC)),
                        borderRadius: BorderRadius.circular(9999),
                      ),
                      child: Row(
                        children: const [
                          Icon(Icons.location_searching, size: 10, color: Color(0xFF3A642B)),
                          SizedBox(width: 4),
                          Text('Use GPS ', style: TextStyle(color: Color(0xFF3A642B), fontWeight: FontWeight.bold, fontSize: 9.5)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Stack(
                children: [
                  TextField(
                    controller: _pickupAddressCtrl,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
                    decoration: _cleanInputDecoration('e.g. Periya Theru, Near Big Mosque, Melapalayam'),
                    onChanged: _onPickupAddressChanged,
                  ),
                  if (_isGpsLoading && _gpsTarget == 'pickup')
                    Positioned(
                      left: 0, right: 0, bottom: 0,
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(10)),
                        child: const LinearProgressIndicator(
                          minHeight: 3,
                          backgroundColor: Color(0xFFE5F6DE),
                          valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF3A642B)),
                        ),
                      ),
                    ),
                ],
              ),
              if (_isGpsLoading && _gpsTarget == 'pickup')
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: const [
                      SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 1.5, color: Color(0xFF3A642B))),
                      SizedBox(width: 5),
                      Text('Getting GPS address…', style: TextStyle(fontSize: 10, color: Color(0xFF3A642B), fontWeight: FontWeight.w500)),
                    ],
                  ),
                )
              else if (_isSearchingPickup)
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: const [
                      SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 1.5, color: Color(0xFF3A642B))),
                      SizedBox(width: 5),
                      Text('Searching places…', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                    ],
                  ),
                )
              else if (_pickupAddressCtrl.text.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 5, left: 2),
                  child: GestureDetector(
                    onTap: () => setState(() {
                      _pickupAddressCtrl.clear();
                      _pickupSuggestions = [];
                    }),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Icon(Icons.cancel_rounded, size: 11, color: Color(0xFF94A3B8)),
                        SizedBox(width: 3),
                        Text('Clear address', style: TextStyle(fontSize: 10, color: Color(0xFF94A3B8), decoration: TextDecoration.underline)),
                      ],
                    ),
                  ),
                ),
              if (_pickupAddressCtrl.text.isEmpty && _pickupSuggestions.isEmpty)
                _buildQuickLocalityChips(
                  onSelect: (addr) => setState(() {
                    _pickupAddressCtrl.text = addr;
                    _pickupSuggestions = [];
                  }),
                ),
              _buildAddressSuggestionList(
                suggestions: _pickupSuggestions,
                isSearching: _isSearchingPickup,
                onSelect: (s) {
                  setState(() {
                    _pickupAddressCtrl.text = s.fullAddress;
                    _pickupSuggestions = [];
                  });
                  FocusScope.of(context).unfocus();
                },
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // Drop Location Field with Cross-Zone Intelligence
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          margin: const EdgeInsets.only(top: 3),
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF43F5E), // rose-500
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0xFFFECDD3), width: 2),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: const [
                              Text(
                                'DROP ADDRESS',
                                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11, color: Color(0xFF334155)),
                              ),
                              Text(
                                '(பொருளை சேர்க்கும் இடம்)',
                                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 9.5, color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () => _detectCurrentGPS('drop'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE5F6DE),
                        border: Border.all(color: const Color(0xFFCBEDBC)),
                        borderRadius: BorderRadius.circular(9999),
                      ),
                      child: Row(
                        children: const [
                          Icon(Icons.location_searching, size: 10, color: Color(0xFF3A642B)),
                          SizedBox(width: 4),
                          Text('Use GPS ', style: TextStyle(color: Color(0xFF3A642B), fontWeight: FontWeight.bold, fontSize: 9.5)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Stack(
                children: [
                  TextField(
                    controller: _dropAddressCtrl,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
                    decoration: _cleanInputDecoration('e.g. Melapalayam Bazaar Market'),
                    onChanged: (val) {
                      setState(() {});
                      _onDropAddressChanged(val);
                    },
                  ),
                  if (_isGpsLoading && _gpsTarget == 'drop')
                    Positioned(
                      left: 0, right: 0, bottom: 0,
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(10)),
                        child: const LinearProgressIndicator(
                          minHeight: 3,
                          backgroundColor: Color(0xFFFFECEC),
                          valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFF43F5E)),
                        ),
                      ),
                    ),
                ],
              ),
              if (_isGpsLoading && _gpsTarget == 'drop')
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: const [
                      SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 1.5, color: Color(0xFFF43F5E))),
                      SizedBox(width: 5),
                      Text('Getting GPS address…', style: TextStyle(fontSize: 10, color: Color(0xFFF43F5E), fontWeight: FontWeight.w500)),
                    ],
                  ),
                )
              else if (_isSearchingDrop)
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: const [
                      SizedBox(width: 10, height: 10, child: CircularProgressIndicator(strokeWidth: 1.5, color: Color(0xFF64748B))),
                      SizedBox(width: 5),
                      Text('Searching places…', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                    ],
                  ),
                )
              else if (_dropAddressCtrl.text.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 5, left: 2),
                  child: GestureDetector(
                    onTap: () => setState(() {
                      _dropAddressCtrl.clear();
                      _dropSuggestions = [];
                    }),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Icon(Icons.cancel_rounded, size: 11, color: Color(0xFF94A3B8)),
                        SizedBox(width: 3),
                        Text('Clear address', style: TextStyle(fontSize: 10, color: Color(0xFF94A3B8), decoration: TextDecoration.underline)),
                      ],
                    ),
                  ),
                ),
              if (_dropAddressCtrl.text.isEmpty && _dropSuggestions.isEmpty)
                _buildQuickLocalityChips(
                  onSelect: (addr) => setState(() {
                    _dropAddressCtrl.text = addr;
                    _dropSuggestions = [];
                  }),
                ),
              _buildAddressSuggestionList(
                suggestions: _dropSuggestions,
                isSearching: _isSearchingDrop,
                onSelect: (s) {
                  setState(() {
                    _dropAddressCtrl.text = s.fullAddress;
                    _dropSuggestions = [];
                  });
                  FocusScope.of(context).unfocus();
                },
              ),

              // Auto-detected Cross-Zone Notice
              if (_isCrossZone) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB), // amber-50
                    border: Border.all(color: const Color(0xFFFDE68A)),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: const [
                      Row(
                        children: [
                          Icon(Icons.map_outlined, size: 12, color: Color(0xFFD97706)),
                          SizedBox(width: 5),
                          Text('Cross-Zone (Palayamkottai / Junction area)',
                              style: TextStyle(fontSize: 10, color: Color(0xFF78350F), fontWeight: FontWeight.w600)),
                        ],
                      ),
                      Text('+₹20 Surcharge', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFB45309))),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ── Shop Owner Login Portal Screen (Separate Screen with 14 Stores Dropdown) ──
  void _openShopOwnerLoginDialog() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ShopLoginScreen(
          shops: _storeShops,
          onShopUpdated: (updatedShop) {
            setState(() {
              final idx = _storeShops.indexWhere((s) => s.shopId == updatedShop.shopId);
              if (idx != -1) _storeShops[idx] = updatedShop;
            });
          },
        ),
      ),
    );
  }

  // ── STORE V2 REACTIVE HELPERS & CALCULATIONS (matching try.html) ───────
  Widget _buildSmartImage(
    String url, {
    BoxFit fit = BoxFit.cover,
    double? width,
    double? height,
    Widget? fallback,
  }) {
    final cleanUrl = url.trim();
    if (cleanUrl.isEmpty) {
      return fallback ??
          Container(
            color: const Color(0xFFF1F5F9),
            child: const Icon(Icons.shopping_bag_outlined, color: Colors.grey),
          );
    }
    if (cleanUrl.startsWith('assets/') || !cleanUrl.startsWith('http')) {
      final assetPath = cleanUrl.startsWith('assets/') ? cleanUrl : 'assets/$cleanUrl';
      return Image.asset(
        assetPath,
        fit: fit,
        width: width,
        height: height,
        errorBuilder: (_, __, ___) =>
            fallback ??
            Container(
              color: const Color(0xFFF1F5F9),
              child: const Icon(Icons.shopping_bag_outlined, color: Colors.grey),
            ),
      );
    }
    // Auto-inject Cloudinary auto-format & auto-quality CDN transforms if missing
    String finalUrl = cleanUrl;
    if (finalUrl.contains('res.cloudinary.com') && !finalUrl.contains('/f_auto')) {
      finalUrl = finalUrl.replaceFirst('/upload/', '/upload/w_500,q_auto,f_auto/');
    }

    return Image.network(
      finalUrl,
      fit: fit,
      width: width,
      height: height,
      cacheWidth: width != null ? (width * 2).toInt() : 400,
      errorBuilder: (_, __, ___) =>
          fallback ??
          Container(
            color: const Color(0xFFF1F5F9),
            child: const Icon(Icons.shopping_bag_outlined, color: Colors.grey),
          ),
    );
  }

  int _calculateSplitPrice(int base1kgPrice, String weightKey) {
    switch (weightKey) {
      case '100g':
        return (base1kgPrice * 0.1).round();
      case '250g':
        return (base1kgPrice * 0.25).round();
      case '500g':
        return (base1kgPrice * 0.5).round();
      case '1kg':
      default:
        return base1kgPrice;
    }
  }

  int get _storeCartItemsTotal {
    int sum = 0;
    for (final item in _storeCartItems.values) {
      sum += ((item['price'] as num?)?.toInt() ?? 0) * ((item['qty'] as num?)?.toInt() ?? 0);
    }
    return sum;
  }

  int get _storeCartTotalQty {
    int count = 0;
    for (final item in _storeCartItems.values) {
      count += ((item['qty'] as num?)?.toInt() ?? 0);
    }
    return count;
  }

  bool get _storeCartHasHeavy {
    return _storeCartItems.values.any((item) => item['isHeavy'] == true);
  }

  // ── Pricing display rules (as requested by user) ──────────────────────
  // Below 50: +5 (e.g. 40 -> 45 cut to 40)
  // 50 to 100: +10 (e.g. 50 -> 60 cut to 50)
  // Above 100: +15 (e.g. 1450 -> 1465 cut to 1450)
  int _getOriginalDisplayPrice(int basePrice) {
    if (basePrice < 50) return basePrice + 5;
    if (basePrice <= 100) return basePrice + 10;
    return basePrice + 15;
  }

  int _getDiscountPercent(int basePrice, int origPrice) {
    if (origPrice <= basePrice) return 0;
    return (((origPrice - basePrice) / origPrice) * 100).round();
  }

  // Delivery Charge Rule:
  // Order >= 100: ₹24 standard delivery
  // Order < 100: ₹34 delivery
  // Rain Mode ON: +₹15 Rain Delivery surcharge
  // Peak Mode ON: +₹10 Traffic / Rush surcharge
  // Late Night (10:00 PM - 5:00 AM IST): +₹10 Late Night surcharge
  bool get _isLateNightNow {
    final istNow = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
    return istNow.hour >= 22 || istNow.hour < 5;
  }

  int get _storeCartDeliveryFee {
    final baseFee = _storeCartItemsTotal >= 100 ? _standardDeliveryFee : _below100DeliveryFee;
    final rainFee = _rainModeEnabled ? _rainExtraFee : 0;
    final peakFee = _peakModeEnabled ? _peakExtraFee : 0;
    final lateNightFee = _isLateNightNow ? _lateNightExtraFee : 0;
    final heavyFee = _storeCartHasHeavy ? 15 : 0;
    return baseFee + rainFee + peakFee + lateNightFee + heavyFee;
  }

  int get _storeCartGrandTotal => _storeCartItemsTotal + _storeCartDeliveryFee;

  void _updateStoreCart({
    required String shopId,
    required String shopName,
    required String productId,
    required String productName,
    required String weight,
    required int price,
    required bool isHeavy,
    required int delta,
  }) {
    if (_storeCartShopId != null && _storeCartShopId != shopId && _storeCartItems.isNotEmpty) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Start New Cart?', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          content: Text('Your cart contains items from "$_storeCartShopName". Clear cart and add from "$shopName"?', style: const TextStyle(fontSize: 13)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel', style: TextStyle(color: Color(0xFF64748B))),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF6B926A),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () {
                Navigator.pop(ctx);
                setState(() {
                  _storeCartItems.clear();
                  _storeCartShopId = shopId;
                  _storeCartShopName = shopName;
                });
                _updateStoreCart(
                  shopId: shopId,
                  shopName: shopName,
                  productId: productId,
                  productName: productName,
                  weight: weight,
                  price: price,
                  isHeavy: isHeavy,
                  delta: delta,
                );
              },
              child: const Text('Clear & Add'),
            ),
          ],
        ),
      );
      return;
    }

    setState(() {
      _storeCartShopId = shopId;
      _storeCartShopName = shopName;
      final key = '${productId}__$weight';
      final existing = _storeCartItems[key];
      final currentQty = existing != null ? (existing['qty'] as int) : 0;
      final newQty = currentQty + delta;
      if (newQty <= 0) {
        _storeCartItems.remove(key);
        if (_storeCartItems.isEmpty) {
          _storeCartShopId = null;
          _storeCartShopName = null;
        }
      } else {
        _storeCartItems[key] = {
          'shopId': shopId,
          'shopName': shopName,
          'productId': productId,
          'productName': productName,
          'weight': weight,
          'price': price,
          'isHeavy': isHeavy,
          'qty': newQty,
        };
      }
    });
  }

  // ── BUY FOR ME STORE VIEW (MATCHING try.html EXACTLY) ───────────────
  Widget _buildBuyForMeStoreView() {
    return Stack(
      children: [
        Column(
          children: [
            if (_activeOrder != null && !_activeOrder!.isDelivered && !_activeOrder!.isCancelled)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                child: _buildActiveOrderBanner(),
              ),

            // Top Search Bar with Reduced Width & Category Dropdown (Chips row removed per user request)
            _buildStoreTopSearchBarWithDropdown(),

            // Main Content Body
            Expanded(
              child: _storeSelectedShopId != null
                  ? _buildShopCatalogView()
                  : _buildStoreCategoryGridView(),
            ),
          ],
        ),

        // Floating Bottom-Right MENU Button (inside shop)
        if (_storeSelectedShopId != null)
          Positioned(
            right: 16,
            bottom: _storeCartItems.isNotEmpty ? 84 : 20,
            child: _buildFloatingMenuButton(),
          ),

        // Floating Bottom Cart Bar (when cart has items)
        if (_storeCartItems.isNotEmpty)
          Positioned(
            left: 14,
            right: 14,
            bottom: 14,
            child: _buildFloatingCartBar(),
          ),
      ],
    );
  }

  // 1. Top Search Bar with Reduced Width + Category Dropdown Button
  Widget _buildStoreTopSearchBarWithDropdown() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFFF8FAFC), Color(0xFFF1F5F9)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      child: Row(
        children: [
          // Reduced-width Search Bar
          Expanded(
            child: Container(
              height: 44,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.03),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: TextField(
                controller: _storeSearchCtrl,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
                decoration: InputDecoration(
                  hintText: 'Search Seenilala, Chicken, Notes, Rice...',
                  hintStyle: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8), fontWeight: FontWeight.normal),
                  prefixIcon: const Icon(Icons.search_rounded, size: 20, color: Color(0xFF94A3B8)),
                  suffixIcon: _storeSearchCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.cancel_rounded, size: 18, color: Color(0xFF94A3B8)),
                          onPressed: () {
                            setState(() {
                              _storeSearchCtrl.clear();
                              _storeSearchQuery = '';
                            });
                          },
                        )
                      : null,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                ),
                onChanged: (val) {
                  setState(() {
                    _storeSearchQuery = val.trim().toLowerCase();
                  });
                },
              ),
            ),
          ),
          const SizedBox(width: 8),

          // Category Dropdown Button
          GestureDetector(
            onTap: _openStoreCategoryDropdown,
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: (_storeSelectedCategory != null) ? const Color(0xFFFEFCE8) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: (_storeSelectedCategory != null) ? const Color(0xFF6B926A) : const Color(0xFFCBD5E1),
                  width: (_storeSelectedCategory != null) ? 1.4 : 1.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.03),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _getCategoryDropdownIcon(),
                    size: 16,
                    color: (_storeSelectedCategory != null) ? const Color(0xFF6B926A) : const Color(0xFF64748B),
                  ),
                  const SizedBox(width: 5),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 82),
                    child: Text(
                      _getCategoryDropdownLabel(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: (_storeSelectedCategory != null) ? const Color(0xFF6B926A) : const Color(0xFF334155),
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  const Icon(Icons.arrow_drop_down_rounded, size: 20, color: Color(0xFF6B926A)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  IconData _getCategoryDropdownIcon() {
    if (_storeSelectedCategory == 'Fresh Meat') return Icons.set_meal_rounded;
    if (_storeSelectedCategory == 'Stationary') return Icons.menu_book_rounded;
    if (_storeSelectedCategory == 'Rice Shop') return Icons.grain_rounded;
    if (_storeSelectedCategory == 'Bakery') return Icons.cake_rounded;
    if (_storeSelectedCategory == 'Juice Shop') return Icons.local_drink_rounded;
    if (_storeSelectedCategory == 'Hotel') return Icons.restaurant_rounded;
    if (_storeSelectedCategory == 'Fast Food') return Icons.fastfood_rounded;
    if (_storeSelectedCategory == 'Grocery') return Icons.shopping_basket_rounded;
    return Icons.tune_rounded;
  }

  String _getCategoryDropdownLabel() {
    if (_storeSelectedCategory == 'Fresh Meat') {
      return _freshMeatSelectedType ?? 'Meat';
    }
    if (_storeSelectedCategory == 'Stationary') {
      if (_stationarySelectedType == 'Notebooks') return 'Note';
      if (_stationarySelectedType == 'Pens & Writing') return 'Pen';
      if (_stationarySelectedType == 'Exam & Geometry') return 'Pencil/Pad';
      if (_stationarySelectedType == 'Craft & Xerox') return 'Xerox';
      return 'Stationary';
    }
    if (_storeSelectedCategory != null) {
      return _storeSelectedCategory!;
    }
    return 'Category';
  }

  void _openStoreCategoryDropdown() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _buildCategoryDropdownModal(ctx),
    );
  }

  // Dropdown Bottom Sheet with 25% Left Category Sidebar & 75% Right Shop / Subcategory Pane
  Widget _buildCategoryDropdownModal(BuildContext ctx) {
    // Default to currently selected category or Fresh Meat
    String activeModalCategory = _storeSelectedCategory ?? 'Fresh Meat';

    final categoriesList = [
      {
        'id': 'Fresh Meat',
        'title': 'Fresh Meat',
        'sub': '4 Varieties',
        'icon': '🥩',
        'hasShops': false,
      },
      {
        'id': 'Hotel',
        'title': 'Hotels',
        'sub': '3 Stores',
        'icon': '🍛',
        'hasShops': true,
      },
      {
        'id': 'Bakery',
        'title': 'Bakeries',
        'sub': '3 Stores',
        'icon': '🧁',
        'hasShops': true,
      },
      {
        'id': 'Cafe',
        'title': 'Cafe',
        'sub': '1 Store',
        'icon': '☕',
        'hasShops': true,
      },
      {
        'id': 'Juice Shop',
        'title': 'Juice',
        'sub': '3 Stores',
        'icon': '🧃',
        'hasShops': true,
      },
      {
        'id': 'Fast Food',
        'title': 'Fast Food',
        'sub': '3 Stores',
        'icon': '🍜',
        'hasShops': true,
      },
      {
        'id': 'Rice Shop',
        'title': 'Rice',
        'sub': '3 Stores',
        'icon': '🌾',
        'hasShops': true,
      },
      {
        'id': 'Stationary',
        'title': 'Stationery',
        'sub': '4 Varieties',
        'icon': '📚',
        'hasShops': false,
      },
      {
        'id': 'Grocery',
        'title': 'Groceries',
        'sub': '3 Stores',
        'icon': '🛒',
        'hasShops': true,
      },
    ];

    return StatefulBuilder(
      builder: (modalCtx, setModalState) {
        final screenHeight = MediaQuery.of(ctx).size.height;
        final screenWidth = MediaQuery.of(ctx).size.width;

        return Container(
          constraints: BoxConstraints(
            maxHeight: screenHeight * 0.88,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              // Drag handle
              Container(
                margin: const EdgeInsets.only(top: 10, bottom: 6),
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),

              // Modal Top Header
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEFCE8),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.storefront_rounded, size: 18, color: Color(0xFF6B926A)),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: const [
                            Text(
                              'Browse Stores & Categories',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            Text(
                              'Melapalayam Partner Stores',
                              style: TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                            ),
                          ],
                        ),
                      ],
                    ),
                    GestureDetector(
                      onTap: () {
                        setState(() {
                          _storeSelectedCategory = null;
                          _storeSelectedShopId = null;
                          _freshMeatSelectedType = null;
                          _stationarySelectedType = null;
                          _shopSelectedSubCategory = null;
                        });
                        Navigator.pop(ctx);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'All Stores',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),

              // 2-Pane Split View: Left 25% Categories | Right 75% Shops / Product Categories
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── LEFT 25% CATEGORY SIDEBAR ──
                    Container(
                      width: screenWidth * 0.25,
                      decoration: const BoxDecoration(
                        color: Color(0xFFF8FAFC),
                        border: Border(right: BorderSide(color: Color(0xFFE2E8F0))),
                      ),
                      child: ListView.builder(
                        itemCount: categoriesList.length,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        itemBuilder: (c, idx) {
                          final cat = categoriesList[idx];
                          final id = cat['id'] as String;
                          final isSelected = activeModalCategory == id;

                          return GestureDetector(
                            onTap: () {
                              setModalState(() {
                                activeModalCategory = id;
                              });
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                              decoration: BoxDecoration(
                                color: isSelected ? Colors.white : Colors.transparent,
                                border: Border(
                                  left: BorderSide(
                                    color: isSelected ? const Color(0xFF6B926A) : Colors.transparent,
                                    width: 3.5,
                                  ),
                                  bottom: const BorderSide(color: Color(0xFFF1F5F9), width: 0.8),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(cat['icon'] as String, style: const TextStyle(fontSize: 18)),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          cat['title'] as String,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                            color: isSelected ? const Color(0xFF0F172A) : const Color(0xFF64748B),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Padding(
                                    padding: const EdgeInsets.only(left: 24),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                      decoration: BoxDecoration(
                                        color: isSelected ? const Color(0xFFFEFCE8) : const Color(0xFFE2E8F0),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        cat['sub'] as String,
                                        style: TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w700,
                                          color: isSelected ? const Color(0xFF6B926A) : const Color(0xFF64748B),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),

                    // ── RIGHT 70% CONTENT PANE ──
                    Expanded(
                      child: Container(
                        color: Colors.white,
                        child: _buildModalRightPaneContent(ctx, activeModalCategory),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // Right pane content builder (70% width)
  Widget _buildModalRightPaneContent(BuildContext ctx, String activeCategory) {
    // 1. FRESH MEAT (No individual shops, show 4 product categories)
    if (activeCategory == 'Fresh Meat') {
      return _buildFreshMeatModalRightPane(ctx);
    }

    // 2. STATIONERY (No individual shops, show 4 product categories)
    if (activeCategory == 'Stationary') {
      return _buildStationaryModalRightPane(ctx);
    }

    // 3. CATEGORIES WITH SHOPS (Rice, Bakery, Juice, Hotel, Grocery)
    final categoryShops = _storeShops.where((s) => s.category == activeCategory).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 30),
      children: [
        // Category Header Badge
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${categoryShops.length} Partner ${categoryShops.length == 1 ? "Store" : "Stores"}',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        if (categoryShops.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: const [
                Icon(Icons.store_outlined, size: 36, color: Color(0xFF94A3B8)),
                SizedBox(height: 6),
                Text('No stores found in this category', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
              ],
            ),
          )
        else
          ...categoryShops.map((shop) {
            final isOpen = shop.isOpenNow;

            return GestureDetector(
              onTap: () {
                setState(() {
                  _storeSelectedCategory = shop.category;
                  _storeSelectedShopId = shop.shopId;
                  _freshMeatSelectedType = null;
                  _stationarySelectedType = null;
                  _shopSelectedSubCategory = null;
                  _storeSearchQuery = '';
                  _storeSearchCtrl.clear();
                });
                _resetShopCatalogScroll();
                Navigator.pop(ctx);
              },
              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.03),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Shop Cover Thumbnail
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: 58,
                        height: 58,
                        child: _buildSmartImage(
                          shop.coverUrl,
                          fit: BoxFit.cover,
                          fallback: Container(color: const Color(0xFF0F172A)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),

                    // Shop Details
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildShopNameSplit(
                            shop.name,
                            engStyle: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '📍 ${shop.landmark}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: isOpen ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  isOpen ? 'Open Now' : 'Closed',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: isOpen ? const Color(0xFF6B926A) : const Color(0xFFDC2626),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '⭐ ${shop.rating}',
                                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFFB45309)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // Right Arrow Indicator
                    Container(
                      margin: const EdgeInsets.only(top: 14),
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEFCE8),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.chevron_right_rounded, size: 16, color: Color(0xFF6B926A)),
                    ),
                  ],
                ),
              ),
            );
          }),

        // View full directory option
        const SizedBox(height: 4),
        Center(
          child: TextButton.icon(
            onPressed: () {
              setState(() {
                _storeSelectedCategory = activeCategory;
                _storeSelectedShopId = null;
                _freshMeatSelectedType = null;
                _stationarySelectedType = null;
                _shopSelectedSubCategory = null;
              });
              Navigator.pop(ctx);
            },
            icon: const Icon(Icons.grid_view_rounded, size: 14, color: Color(0xFF6B926A)),
            label: Text(
              'View All $activeCategory in Directory',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF6B926A)),
            ),
          ),
        ),
      ],
    );
  }

  // Right pane for Fresh Meat Market (4 Product Categories)
  Widget _buildFreshMeatModalRightPane(BuildContext ctx) {
    final meatCategories = [
      {
        'type': 'Chicken',
        'title': '🍗 Chicken (கோழி)',
        'sub': 'Broiler, Nattu Kozhi, Kaadai, Boneless, Lollipop',
        'rate': 'From ₹220 / kg',
        'cuts': '5 Cuts',
        'imgUrl': 'https://res.cloudinary.com/pyinpnev/image/upload/v1795526792/zippo-store/Meat/broiler_chicken.jpg',
      },
      {
        'type': 'Mutton',
        'title': '🥩 Mutton (ஆட்டிறைச்சி)',
        'sub': 'Velladu Goat, Semmari Lamb, Liver, Soup Bones',
        'rate': 'From ₹600 / kg',
        'cuts': '4 Cuts',
        'imgUrl': 'https://res.cloudinary.com/pyinpnev/image/upload/v1795526792/zippo-store/Meat/mutton.jpg',
      },
      {
        'type': 'Fish',
        'title': '🐟 Fish & Seafood (மீன்)',
        'sub': 'Vanjaram Seer, Sankara, Nethili, Ayala, Prawns',
        'rate': 'From ₹220 / kg',
        'cuts': '5 Catches',
        'imgUrl': 'https://res.cloudinary.com/pyinpnev/image/upload/v1795526794/zippo-store/Meat/vanjaram_seer_fish.jpg',
      },
      {
        'type': 'Beef',
        'title': '🥩 Beef (மாட்டு இறைச்சி)',
        'sub': 'Boneless Cubes, Bone Curry, Liver, Minced Keema',
        'rate': 'From ₹340 / kg',
        'cuts': '4 Cuts',
        'imgUrl': 'https://res.cloudinary.com/pyinpnev/image/upload/v1795526792/zippo-store/Meat/beef.jpg',
      },
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 30),
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFFFEFCE8),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFFEF3C7)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: const [
              Text(
                '🥩 Fresh Meat Market (4 Choices)',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF92400E)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        ...meatCategories.map((m) {
          final type = m['type'] as String;

          return GestureDetector(
            onTap: () {
              setState(() {
                _storeSelectedCategory = 'Fresh Meat';
                _storeSelectedShopId = 'common-fresh-meat';
                _freshMeatSelectedType = type;
                _stationarySelectedType = null;
                _storeSearchQuery = '';
                _storeSearchCtrl.clear();
              });
              _resetShopCatalogScroll();
              Navigator.pop(ctx);
            },
            child: Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.03),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 58,
                      height: 58,
                      child: _buildSmartImage(
                        m['imgUrl'] as String,
                        fit: BoxFit.cover,
                        fallback: Container(color: const Color(0xFF0F172A)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                m['title'] as String,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEFCE8),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                m['cuts'] as String,
                                style: const TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold, color: Color(0xFF6B926A)),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          m['sub'] as String,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 9.5, color: Color(0xFF64748B), height: 1.2),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              m['rate'] as String,
                              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF6B926A)),
                            ),
                            const Text(
                              'View Items ➔',
                              style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }),

        const SizedBox(height: 4),
        Center(
          child: TextButton.icon(
            onPressed: () {
              setState(() {
                _storeSelectedCategory = 'Fresh Meat';
                _storeSelectedShopId = 'common-fresh-meat';
                _freshMeatSelectedType = null; // Show all 4 choices
              });
              _resetShopCatalogScroll();
              Navigator.pop(ctx);
            },
            icon: const Icon(Icons.list_alt_rounded, size: 14, color: Color(0xFF6B926A)),
            label: const Text(
              'View All Meat Products',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF6B926A)),
            ),
          ),
        ),
      ],
    );
  }

  // Right pane for Stationery & Xerox (4 Product Categories)
  Widget _buildStationaryModalRightPane(BuildContext ctx) {
    final stationaryCategories = [
      {
        'type': 'Notebooks',
        'title': '📓 Notebooks & Long Books',
        'sub': 'Classmate Ruled, Unruled, 192 Pgs Long Size',
        'rate': 'From ₹65',
        'badge': 'Long Size',
        'imgUrl': 'https://res.cloudinary.com/pyinpnev/image/upload/v1795526797/zippo-store/Stationery/Notes/long_size_ruled_notebook.jpg',
      },
      {
        'type': 'Pens & Writing',
        'title': '🖊️ Pens & Writing',
        'sub': 'Reynolds, Gel Pens, Permanent Markers, Refills',
        'rate': 'From ₹30',
        'badge': 'Reynolds & Gel',
        'imgUrl': 'https://res.cloudinary.com/pyinpnev/image/upload/v1795526804/zippo-store/Stationery/Pen_and_Pencil/ballpoint_pen.jpg',
      },
      {
        'type': 'Exam & Geometry',
        'title': '✏️ Exam & Geometry',
        'sub': 'Camlin Geometry Box, Exam Pads, Nataraj Pencils',
        'rate': 'From ₹45',
        'badge': 'Camlin & Pad',
        'imgUrl': 'https://res.cloudinary.com/pyinpnev/image/upload/v1795526806/zippo-store/Stationery/Pen_and_Pencil/scale_geometry_box.jpg',
      },
      {
        'type': 'Craft & Xerox',
        'title': '🎨 Craft & Xerox',
        'sub': 'Chart Papers, A4 Color Sheets, Xerox & Prints',
        'rate': 'From ₹15',
        'badge': 'Chart & Xerox',
        'imgUrl': 'https://res.cloudinary.com/pyinpnev/image/upload/v1795526808/zippo-store/Stationery/Sheets/chart_paper.jpg',
      },
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 30),
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: const [
              Text(
                '📚 Stationery & Xerox (4 Categories)',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        ...stationaryCategories.map((s) {
          final type = s['type'] as String;

          return GestureDetector(
            onTap: () {
              setState(() {
                _storeSelectedCategory = 'Stationary';
                _storeSelectedShopId = 'common-stationary';
                _stationarySelectedType = type;
                _freshMeatSelectedType = null;
                _storeSearchQuery = '';
                _storeSearchCtrl.clear();
              });
              _resetShopCatalogScroll();
              Navigator.pop(ctx);
            },
            child: Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.03),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 58,
                      height: 58,
                      child: _buildSmartImage(
                        s['imgUrl'] as String,
                        fit: BoxFit.cover,
                        fallback: Container(color: const Color(0xFF0F172A)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                s['title'] as String,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                s['badge'] as String,
                                style: const TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s['sub'] as String,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 9.5, color: Color(0xFF64748B), height: 1.2),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              s['rate'] as String,
                              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                            ),
                            const Text(
                              'View Items ➔',
                              style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF6B926A)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }),

        const SizedBox(height: 4),
        Center(
          child: TextButton.icon(
            onPressed: () {
              setState(() {
                _storeSelectedCategory = 'Stationary';
                _storeSelectedShopId = 'common-stationary';
                _stationarySelectedType = null; // Show all stationery items
              });
              _resetShopCatalogScroll();
              Navigator.pop(ctx);
            },
            icon: const Icon(Icons.list_alt_rounded, size: 14, color: Color(0xFF0F172A)),
            label: const Text(
              'View All Stationery Products',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDropdownItemChip({
    required String label,
    required String desc,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF6B926A) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? const Color(0xFF6B926A) : const Color(0xFFCBD5E1),
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: const Color(0xFF6B926A).withOpacity(0.3),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: isSelected ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 1),
            Text(
              desc,
              style: TextStyle(
                fontSize: 9.5,
                color: isSelected ? Colors.white.withOpacity(0.9) : const Color(0xFF64748B),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPartnerStoreCategoryTile({
    required String icon,
    required String title,
    required String sub,
    required VoidCallback onTap,
  }) {
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      leading: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(icon, style: const TextStyle(fontSize: 18)),
      ),
      title: Text(title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
      subtitle: Text(sub, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
      trailing: const Icon(Icons.chevron_right_rounded, size: 18, color: Color(0xFF94A3B8)),
      onTap: onTap,
    );
  }

  // Helper: Strips all Tamil characters/parentheticals for Shop & Rider views
  String _stripTamil(String text) {
    final cleaned = text
        .replaceAll(RegExp(r'\s*\([^\)]*[\u0B80-\u0BFF]+[^\)]*\)'), '')
        .replaceAll(RegExp(r'[\u0B80-\u0BFF]+'), '')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
    return cleaned.isNotEmpty ? cleaned : text;
  }

  // Helper: Strips trailing Tamil parenthetical text when string is too long for tight mobile UI
  String _cleanDisplayTitle(String text, {int maxLen = 22}) {
    if (text.length <= maxLen) return text;
    return _stripTamil(text);
  }

  // Helper: Renders English shop name on line 1 and Tamil (தமிழ்) cleanly underneath on line 2
  Widget _buildShopNameSplit(
    String rawName, {
    required TextStyle engStyle,
    TextStyle? tamilStyle,
    int maxEngLines = 1,
  }) {
    final trimmed = rawName.trim();
    final match = RegExp(r'^(.*?)\s*(\([^\)]*[\u0B80-\u0BFF]+[^\)]*\))\s*$').firstMatch(trimmed);
    if (match != null) {
      final eng = match.group(1)!.trim();
      final tamil = match.group(2)!.trim();
      final effectiveTamilStyle = tamilStyle ??
          engStyle.copyWith(
            fontSize: (engStyle.fontSize ?? 13) - 2.5,
            fontWeight: FontWeight.w600,
            color: (engStyle.color ?? const Color(0xFF0F172A)) == Colors.white
                ? Colors.white.withOpacity(0.85)
                : const Color(0xFF64748B),
          );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(eng, maxLines: maxEngLines, overflow: TextOverflow.ellipsis, style: engStyle),
          const SizedBox(height: 1),
          Text(tamil, maxLines: 1, overflow: TextOverflow.ellipsis, style: effectiveTamilStyle),
        ],
      );
    }
    return Text(trimmed, maxLines: maxEngLines, overflow: TextOverflow.ellipsis, style: engStyle);
  }

  // Helper: Time-of-day category priority (IST)
  // Morning 5-11: Meat Shop | 10-4: Bakery & Juice | 11-2: Hotel | 2-6: Juice & Bakery | Evening 6-12: Fast Food, Hotel, Bakery & Juice
  int _getTimeBasedCategoryRank(String category) {
    final istHour = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)).hour;
    List<String> order;
    if (istHour >= 5 && istHour < 10) {
      order = ['Fresh Meat', 'Grocery', 'Rice Shop', 'Bakery', 'Cafe', 'Juice Shop', 'Hotel', 'Fast Food', 'Stationary', 'Stationery'];
    } else if (istHour == 10) {
      order = ['Fresh Meat', 'Bakery', 'Juice Shop', 'Cafe', 'Hotel', 'Fast Food', 'Grocery', 'Rice Shop', 'Stationary', 'Stationery'];
    } else if (istHour >= 11 && istHour < 14) {
      order = ['Hotel', 'Bakery', 'Juice Shop', 'Cafe', 'Fast Food', 'Fresh Meat', 'Grocery', 'Rice Shop', 'Stationary', 'Stationery'];
    } else if (istHour >= 14 && istHour < 18) {
      order = ['Juice Shop', 'Bakery', 'Cafe', 'Hotel', 'Fast Food', 'Grocery', 'Rice Shop', 'Fresh Meat', 'Stationary', 'Stationery'];
    } else if (istHour >= 18 || istHour == 0) {
      order = ['Fast Food', 'Hotel', 'Bakery', 'Juice Shop', 'Cafe', 'Grocery', 'Rice Shop', 'Stationary', 'Stationery', 'Fresh Meat'];
    } else {
      order = ['Fresh Meat', 'Bakery', 'Juice Shop', 'Cafe', 'Hotel', 'Fast Food', 'Grocery', 'Rice Shop', 'Stationary', 'Stationery'];
    }
    final idx = order.indexOf(category);
    return idx == -1 ? 99 : idx;
  }

  // Helper: Orders shops: Open shops first (closed move down), Evening Fast Food boost (6 PM-12 AM), then Admin Priority, then Time-of-day category, then default
  List<StoreShopItem> _getOrderedShops(List<StoreShopItem> shops) {
    final list = List<StoreShopItem>.from(shops);
    final istHour = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)).hour;
    final isEveningFastFoodWindow = istHour >= 18 || istHour == 0;
    const defaultPriorityIds = [
      'juice-aj',
      'cafe-lazzy',
      'juice-alsaudia',
      'bakery-seenilala',
      'hotel-taj',
    ];
    list.sort((a, b) {
      // 1. Open shops first, closed shops at bottom
      final aOpen = a.isOpenNow ? 0 : 1;
      final bOpen = b.isOpenNow ? 0 : 1;
      if (aOpen != bOpen) return aOpen.compareTo(bOpen);

      // 2. Evening 6 PM - 12 AM: Fast Food displayed at the front
      if (isEveningFastFoodWindow) {
        final aFf = a.category == 'Fast Food' ? 0 : 1;
        final bFf = b.category == 'Fast Food' ? 0 : 1;
        if (aFf != bFf) return aFf.compareTo(bFf);
      }

      // 3. Explicit Admin Priority (1 = top)
      final pCmp = a.priority.compareTo(b.priority);
      if (pCmp != 0) return pCmp;

      // 3. Time-of-day category priority
      final cCmp = _getTimeBasedCategoryRank(a.category).compareTo(_getTimeBasedCategoryRank(b.category));
      if (cCmp != 0) return cCmp;

      // 4. Default featured store order
      final idxA = defaultPriorityIds.indexOf(a.shopId);
      final idxB = defaultPriorityIds.indexOf(b.shopId);
      if (idxA != -1 && idxB != -1) return idxA.compareTo(idxB);
      if (idxA != -1) return -1;
      if (idxB != -1) return 1;
      return a.name.compareTo(b.name);
    });
    return list;
  }

  // 3. Step 1: 2-Row Horizontally Scrolling Categories + Recommended Stores Feed
  Widget _buildStoreCategoryGridView() {
    final categories = List<Map<String, dynamic>>.from(StoreV2Data.categoryMetadata)
      ..sort((a, b) {
        final idA = a['id'] as String;
        final idB = b['id'] as String;
        if (idA == 'All') return 1; // keep 'All' at the end or sorted cleanly
        if (idB == 'All') return -1;
        return _getTimeBasedCategoryRank(idA).compareTo(_getTimeBasedCategoryRank(idB));
      });
    final orderedShops = _getOrderedShops(_storeShops);

    // Apply active category or search query
    final filteredShops = orderedShops.where((shop) {
      if (_storeSelectedCategory != null && _storeSelectedCategory != 'All') {
        if (shop.category != _storeSelectedCategory) return false;
      }
      if (_storeSearchQuery.isNotEmpty) {
        final q = _storeSearchQuery.toLowerCase();
        final matchName = shop.name.toLowerCase().contains(q);
        final matchCat = shop.category.toLowerCase().contains(q);
        final matchArea = shop.landmark.toLowerCase().contains(q);
        final matchProd = shop.products.any((p) => p.name.toLowerCase().contains(q));
        if (!matchName && !matchCat && !matchArea && !matchProd) return false;
      }
      return true;
    }).toList();

    // When user types a search query, prioritize exact/prefix shop name matches over landmark/product matches
    if (_storeSearchQuery.isNotEmpty) {
      final q = _storeSearchQuery.toLowerCase();
      int searchRank(StoreShopItem shop) {
        final name = shop.name.trim().toLowerCase();
        final cat = shop.category.trim().toLowerCase();
        if (name.startsWith(q)) return 0;
        if (name.split(RegExp(r'\s+')).any((w) => w.startsWith(q))) return 1;
        if (name.contains(q)) return 2;
        if (cat.startsWith(q) || cat.contains(q)) return 3;
        if (shop.products.any((p) => p.name.toLowerCase().startsWith(q))) return 4;
        if (shop.products.any((p) => p.name.toLowerCase().contains(q))) return 5;
        return 6; // landmark match only
      }

      filteredShops.sort((a, b) {
        final rankCmp = searchRank(a).compareTo(searchRank(b));
        if (rankCmp != 0) return rankCmp;
        final openCmp = (a.isOpenNow ? 0 : 1).compareTo(b.isOpenNow ? 0 : 1);
        if (openCmp != 0) return openCmp;
        return a.name.compareTo(b.name);
      });
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 100),
      children: [
        if (_storeSearchQuery.isEmpty) ...[
          // Category Header
          Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text(
                  'What are you looking for?',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
                SizedBox(height: 1),
                Text(
                  'Melapalayam Partner Stores & Markets',
                  style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFFEFCE8),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFEF3C7)),
              ),
              child: Text(
                '${_storeShops.length} Stores',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF6B926A),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // 2-Row Horizontally Scrolling Category Grid (Both rows scroll together simultaneously)
        SizedBox(
          height: 185,
          child: GridView.builder(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 8,
              mainAxisSpacing: 10,
              mainAxisExtent: 80,
            ),
            itemCount: categories.length,
            itemBuilder: (ctx, idx) {
              final cat = categories[idx];
              final id = cat['id'] as String;
              final isDisabled = _isCategoryDisabled(id);
              final isSelected = (_storeSelectedCategory == id) ||
                  (id == 'All' && _storeSelectedCategory == null);

              return GestureDetector(
                onTap: () {
                  if (isDisabled) {
                    setState(() {
                      _storeSelectedCategory = id;
                      _storeSelectedShopId = null;
                    });
                    return;
                  }
                  setState(() {
                    if (id == 'Fresh Meat') {
                      _storeSelectedCategory = 'Fresh Meat';
                      _storeSelectedShopId = 'common-fresh-meat';
                      _freshMeatSelectedType = null;
                      _stationarySelectedType = null;
                      _shopSelectedSubCategory = null;
                      _storeSearchQuery = '';
                      _storeSearchCtrl.clear();
                      _resetShopCatalogScroll();
                    } else if (id == 'Stationary') {
                      _storeSelectedCategory = 'Stationary';
                      _storeSelectedShopId = 'common-stationary';
                      _freshMeatSelectedType = null;
                      _stationarySelectedType = null;
                      _shopSelectedSubCategory = null;
                      _storeSearchQuery = '';
                      _storeSearchCtrl.clear();
                      _resetShopCatalogScroll();
                    } else if (id == 'All') {
                      _storeSelectedCategory = null;
                      _storeSelectedShopId = null;
                    } else {
                      _storeSelectedCategory = (_storeSelectedCategory == id) ? null : id;
                      _storeSelectedShopId = null;
                    }
                  });
                },
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Opacity(
                      opacity: isDisabled ? 0.45 : 1.0,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white,
                              border: Border.all(
                                color: isSelected
                                    ? const Color(0xFF6B926A)
                                    : const Color(0xFFE2E8F0),
                                width: isSelected ? 2.5 : 1.2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: isSelected
                                      ? const Color(0xFF6B926A).withOpacity(0.25)
                                      : Colors.black.withOpacity(0.04),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: ClipOval(
                              child: _buildSmartImage(
                                cat['imgUrl'] as String,
                                fit: BoxFit.cover,
                                fallback: Container(color: const Color(0xFF0F172A)),
                              ),
                            ),
                          ),
                          if (isDisabled)
                            Positioned(
                              bottom: -3,
                              right: -4,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0F172A),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text(
                                  'Soon',
                                  style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, color: Colors.white),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      cat['label'] as String,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                        color: isSelected
                            ? const Color(0xFF6B926A)
                            : const Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),

        const SizedBox(height: 16),
        ],

        // Section Title: Featured Spots (Horizontal Carousel)
        if (_storeSelectedCategory == null && _storeSearchQuery.isEmpty && filteredShops.length >= 2) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 4,
                    height: 30,
                    margin: const EdgeInsets.only(right: 9),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6B926A),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [
                      Text(
                        'Popular in Melapalayam',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      SizedBox(height: 1),
                      Text(
                        'Top Picks in Melapalayam',
                        style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFF86EFAC)),
                ),
                child: const Text(
                  '🔥 Trending',
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF15803D)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 202,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: filteredShops.length > 6 ? 6 : filteredShops.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (ctx, idx) => _buildFeaturedShopCard(filteredShops[idx]),
            ),
          ),
          const SizedBox(height: 18),
        ],

        // Section Title: Best Offers % Carousel (Clean transparent header, Blue Theme)
        if (_storeSelectedCategory == null && _storeSearchQuery.isEmpty && _activeOffers.isNotEmpty) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 4,
                    height: 30,
                    margin: const EdgeInsets.only(right: 9),
                    decoration: BoxDecoration(
                      color: const Color(0xFF38BDF8),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Recommended Shops with',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0284C7),
                          letterSpacing: 0.3,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Row(
                        children: [
                          const Text(
                            'Best Offers',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF38BDF8),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              '%',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF60A5FA), Color(0xFF38BDF8)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF38BDF8).withOpacity(0.32),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: const Center(
                  child: Icon(Icons.percent_rounded, size: 19, color: Colors.white),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 184,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: _activeOffers.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (ctx, idx) => _buildOfferCarouselCard(_activeOffers[idx]),
            ),
          ),
          const SizedBox(height: 18),
        ],

        // Section Title: All Partner Stores
        const Divider(height: 1, color: Color(0xFFE2E8F0)),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  width: 4,
                  height: 30,
                  margin: const EdgeInsets.only(right: 9),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _storeSelectedCategory != null
                          ? '${_storeSelectedCategory!} Stores'
                          : 'All Partner Stores',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _storeSelectedCategory != null
                          ? 'Showing ${_storeSelectedCategory!} in Melapalayam'
                          : 'AJ Cool Bar, Lazzy Cafe & Local Markets',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              ],
            ),
            if (_storeSelectedCategory != null)
              GestureDetector(
                onTap: () => setState(() => _storeSelectedCategory = null),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'Show All',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                  ),
                ),
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Text(
                  '${filteredShops.length} Shops',
                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF334155)),
                ),
              ),
          ],
        ),

        const SizedBox(height: 12),

        // Shop Cards Feed (or Coming Soon banner when category is disabled)
        if (_storeSelectedCategory != null && _isCategoryDisabled(_storeSelectedCategory!))
          Container(
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: const BoxDecoration(
                    color: Color(0xFFFEF3C7),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.hourglass_top_rounded, size: 34, color: Color(0xFFD97706)),
                ),
                const SizedBox(height: 12),
                Text(
                  '${_storeSelectedCategory!} — Coming Soon!',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
                ),
                const SizedBox(height: 6),
                const Text(
                  'We are onboarding partner stores in this category. It will be live shortly!',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B), height: 1.4),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => setState(() => _storeSelectedCategory = null),
                  child: const Text('Browse Other Categories', style: TextStyle(color: Color(0xFF6B926A), fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          )
        else if (filteredShops.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              children: [
                const Icon(Icons.store_mall_directory_outlined, size: 36, color: Color(0xFF94A3B8)),
                const SizedBox(height: 8),
                const Text(
                  'No stores match your search',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _storeSelectedCategory = null;
                      _storeSearchQuery = '';
                      _storeSearchCtrl.clear();
                    });
                  },
                  child: const Text('Reset Search', style: TextStyle(color: Color(0xFF6B926A), fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          )
        else
          ...filteredShops.map((shop) => _buildStoreCardItem(shop)),

        const SizedBox(height: 16),
      ],
    );
  }

  void _openShopFromOffer(ShopOffer offer) {
    final matchingShop = _storeShops.firstWhere(
      (s) => s.shopId == offer.shopId,
      orElse: () => _storeShops.first,
    );
    setState(() {
      _storeSelectedShopId = matchingShop.shopId;
      _freshMeatSelectedType = null;
      _stationarySelectedType = null;
      _activeOpenedOffer = offer;
      _shopSelectedSubCategory = 'Offers';
      _storeSearchQuery = '';
      _storeSearchCtrl.clear();
      _isBottomNavVisible = true;
    });
    _resetShopCatalogScroll();
  }

  Widget _buildOfferCarouselCard(ShopOffer offer) {
    final matchingShop = _storeShops.where((s) => s.shopId == offer.shopId).toList();
    final shop = matchingShop.isNotEmpty ? matchingShop.first : null;
    final cover = offer.shopCoverUrl.isNotEmpty
        ? offer.shopCoverUrl
        : (shop != null ? shop.coverUrl : '');
    final rating = shop != null ? shop.rating : '4.8';
    final deliveryTime = (shop != null && shop.hours.isNotEmpty)
        ? shop.hours
        : '15–20 mins';

    return GestureDetector(
      onTap: () => _openShopFromOffer(offer),
      child: SizedBox(
        width: 152,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: 128,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _buildSmartImage(
                      cover,
                      fit: BoxFit.cover,
                      fallback: Container(
                        color: const Color(0xFF1E3A8A),
                        child: const Icon(Icons.local_offer_rounded, color: Colors.white54, size: 32),
                      ),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withOpacity(0.12),
                            Colors.black.withOpacity(0.45),
                          ],
                        ),
                      ),
                    ),
                    // Top-left diagonal cross-corner Light Blue zigzag discount ribbon
                    Positioned(
                      top: 17,
                      left: -34,
                      child: Transform.rotate(
                        angle: -0.785398,
                        child: ClipPath(
                          clipper: _ZigzagRibbonClipper(),
                          child: Container(
                            width: 136,
                            padding: const EdgeInsets.fromLTRB(14, 5, 14, 8),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF60A5FA), Color(0xFF38BDF8)],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF0284C7).withOpacity(0.32),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Text(
                              offer.badgeText.toUpperCase().contains('OFF')
                                  ? offer.badgeText
                                  : '${offer.badgeText} OFFER',
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Bottom-left green rating pill
                    Positioned(
                      bottom: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF6B926A),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.star_rounded, size: 11, color: Colors.white),
                            const SizedBox(width: 2),
                            Text(
                              rating,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              offer.shopName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                const Icon(Icons.access_time_rounded, size: 12, color: Color(0xFF64748B)),
                const SizedBox(width: 3),
                Text(
                  deliveryTime,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _openShopFromCard(StoreShopItem shop) {
    if (_isCategoryDisabled(shop.category)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${shop.category} is Coming Soon!'),
          backgroundColor: const Color(0xFF0F172A),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    setState(() {
      _activeOpenedOffer = null;
      if (shop.shopId == 'common-fresh-meat') {
        _storeSelectedCategory = 'Fresh Meat';
        _storeSelectedShopId = 'common-fresh-meat';
        _freshMeatSelectedType = null;
      } else if (shop.shopId == 'common-stationary') {
        _storeSelectedCategory = 'Stationary';
        _storeSelectedShopId = 'common-stationary';
        _stationarySelectedType = null;
      } else {
        _storeSelectedShopId = shop.shopId;
        _freshMeatSelectedType = null;
        _stationarySelectedType = null;
        _shopSelectedSubCategory = null;
      }
      _storeSearchQuery = '';
      _storeSearchCtrl.clear();
      _isBottomNavVisible = true;
    });
    _resetShopCatalogScroll();
  }

  // Featured Horizontal Portrait Card (Clean Swiggy/Zomato style)
  Widget _buildFeaturedShopCard(StoreShopItem shop) {
    final isOpen = shop.isOpenNow;
    final subTag = shop.subCategories.isNotEmpty ? shop.subCategories.take(2).join(' • ') : shop.category;

    return GestureDetector(
      onTap: () => _openShopFromCard(shop),
      child: Container(
        width: 164,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
                  child: SizedBox(
                    height: 112,
                    width: double.infinity,
                    child: _buildSmartImage(
                      shop.coverUrl,
                      fit: BoxFit.cover,
                      fallback: Container(color: const Color(0xFF0F172A)),
                    ),
                  ),
                ),
                // Rating pill top-left
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF16A34A),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.star_rounded, size: 11, color: Colors.white),
                        const SizedBox(width: 2),
                        Text(
                          shop.rating,
                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
                // Open/Closed pill top-right
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.94),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      isOpen ? '15 min' : 'Closed',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        color: isOpen ? const Color(0xFF0F172A) : const Color(0xFFDC2626),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildShopNameSplit(
                          shop.name,
                          engStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subTag,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF6B926A),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isOpen ? const Color(0xFF22C55E) : const Color(0xFFEF4444),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          isOpen ? 'Open' : 'Closed',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: isOpen ? const Color(0xFF6B926A) : const Color(0xFFDC2626),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Modern Compact Horizontal-Split Store List Card
  Widget _buildStoreCardItem(StoreShopItem shop) {
    final isOpen = shop.isOpenNow;
    final subTag = shop.subCategories.isNotEmpty ? shop.subCategories.take(2).join(' • ') : shop.category;

    return GestureDetector(
      onTap: () => _openShopFromCard(shop),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.96),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFE2E8F0).withOpacity(0.85), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F172A).withOpacity(0.055),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Left: Crisp Square Thumbnail with Rating Badge
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    width: 96,
                    height: 96,
                    child: _buildSmartImage(
                      shop.coverUrl,
                      fit: BoxFit.cover,
                      fallback: Container(color: const Color(0xFF0F172A)),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 6,
                  left: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFF16A34A),
                      borderRadius: BorderRadius.circular(7),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withOpacity(0.2), blurRadius: 4),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.star_rounded, size: 11, color: Colors.white),
                        const SizedBox(width: 2),
                        Text(
                          shop.rating,
                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 12),

            // Right: Structured Details
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _buildShopNameSplit(
                          shop.name,
                          engStyle: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '$subTag • ${shop.products.length} items',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF6B926A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(Icons.location_on_outlined, size: 12, color: Color(0xFF64748B)),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          shop.landmark,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isOpen ? const Color(0xFF22C55E) : const Color(0xFFEF4444),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            isOpen ? 'Open • 15 min' : 'Closed',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: isOpen ? const Color(0xFF6B926A) : const Color(0xFFDC2626),
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F172A),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'View Menu →',
                          style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── FLOATING BOTTOM NAVIGATION BAR (Delivery & History Only) ──────────────
  Widget _buildCustomerFloatingBottomBar() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(32),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.84),
            borderRadius: BorderRadius.circular(32),
            border: Border.all(color: Colors.white.withOpacity(0.95), width: 1.4),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0F172A).withOpacity(0.10),
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              // 1. Delivery Tab
              Expanded(
                child: _buildBottomNavTabItem(
                  tabId: 'delivery',
                  icon: Icons.home_rounded,
                  label: 'Delivery',
                  activeIconColor: const Color(0xFFF87171),
                  onTap: () {
                    setState(() {
                      _activeBottomNavTab = 'delivery';
                      _activeTab = 'buy';
                      _storeSelectedShopId = null;
                      _isBottomNavVisible = true;
                    });
                  },
                ),
              ),
              const SizedBox(width: 4),

              // 2. History Tab
              Expanded(
                child: _buildBottomNavTabItem(
                  tabId: 'history',
                  icon: Icons.receipt_long_rounded,
                  label: 'History',
                  activeIconColor: const Color(0xFFD4AF37),
                  onTap: () {
                    setState(() {
                      _activeBottomNavTab = 'history';
                      _isBottomNavVisible = true;
                    });
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomNavTabItem({
    required String tabId,
    required IconData icon,
    required String label,
    required Color activeIconColor,
    required VoidCallback onTap,
  }) {
    final isActive = _activeBottomNavTab == tabId;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        height: 42,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isActive ? const Color(0xFF0F172A) : Colors.transparent,
          borderRadius: BorderRadius.circular(22),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: isActive ? 18 : 17,
              color: isActive ? activeIconColor : const Color(0xFF64748B),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                  color: isActive ? Colors.white : const Color(0xFF475569),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── EMBEDDED CUSTOMER HISTORY VIEW (Order details, status & live tracking) ──
  Widget _buildEmbeddedCustomerHistoryView() {
    final phone = _primaryPhoneCtrl.text.trim();

    return FutureBuilder<List<OrderModel>>(
      future: _fetchCustomerOrders(phone),
      builder: (ctx, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: Color(0xFF6B926A)),
          );
        }

        final orders = snapshot.data ?? [];

        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 100),
          children: [
            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE5F6DE),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.receipt_long_rounded,
                        size: 20,
                        color: Color(0xFF3A642B),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Order History',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          '${orders.length} ${orders.length == 1 ? "order" : "orders"} on this device',
                          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.refresh_rounded, color: Color(0xFF64748B)),
                  onPressed: () => setState(() {}),
                ),
              ],
            ),
            const SizedBox(height: 12),

            if (orders.isEmpty)
              Container(
                margin: const EdgeInsets.only(top: 24),
                padding: const EdgeInsets.all(32),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.history_toggle_off_rounded, size: 54, color: Color(0xFF94A3B8)),
                    const SizedBox(height: 14),
                    const Text(
                      'No past orders yet',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: Color(0xFF334155)),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Order from AJ Cool Bar, Lazzy Cafe, or any partner store to view live tracking and receipts here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: Color(0xFF64748B), height: 1.4),
                    ),
                    const SizedBox(height: 18),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F172A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      onPressed: () {
                        setState(() {
                          _activeBottomNavTab = 'delivery';
                          _activeTab = 'buy';
                        });
                      },
                      icon: const Icon(Icons.storefront_rounded, size: 18),
                      label: const Text('Browse Stores', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              )
            else ...[
              ...orders.map((order) {
                return _buildCustomerHistoryOrderCard(order, context, (fn) => setState(fn), orders);
              }),
              _buildCustomerHistoryHelplineCard(),
            ],
          ],
        );
      },
    );
  }

  Future<List<OrderModel>> _fetchCustomerOrders(String phone) async {
    String effectivePhone = phone.trim();
    if (effectivePhone.isEmpty) {
      final profile = await PreferencesService.getCustomerProfile();
      effectivePhone = (profile['phone'] ?? '').trim();
    }

    final List<OrderModel> orders = [];
    final seen = <String>{};
    void addUnique(OrderModel o) {
      final key = o.orderNumber.isNotEmpty ? o.orderNumber : o.id;
      if (key.isNotEmpty && !seen.add(key)) return;
      orders.add(o);
    }

    if (effectivePhone.isNotEmpty) {
      try {
        final remote = await _apiService.getCustomerOrders(effectivePhone);
        for (final o in remote) {
          addUnique(o);
        }
      } catch (_) {}
    }

    final stored = await PreferencesService.getStoredOrders();
    for (final s in stored) {
      try {
        addUnique(OrderModel.fromJson(s));
      } catch (_) {}
    }

    if (_activeOrder != null) {
      addUnique(_activeOrder!);
    }

    orders.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return orders;
  }

  // 4. Step 2: Store Directory List for Category
  Widget _buildStoreDirectoryView() {
    final activeCat = _storeSelectedCategory ?? 'All';
    final query = _storeSearchQuery;
    final ordered = _getOrderedShops(_storeShops);

    final filteredShops = ordered.where((shop) {
      final matchesCat = activeCat == 'All' || shop.category == activeCat;
      if (!matchesCat) return false;
      if (query.isEmpty) return true;
      final matchName = shop.name.toLowerCase().contains(query);
      final matchArea = shop.landmark.toLowerCase().contains(query);
      final matchProd = shop.products.any((p) => p.name.toLowerCase().contains(query));
      return matchName || matchArea || matchProd;
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 100),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                GestureDetector(
                  onTap: () {
                    setState(() {
                      _storeSelectedCategory = null;
                      _storeSearchQuery = '';
                      _storeSearchCtrl.clear();
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Icon(Icons.arrow_back_rounded, size: 14, color: Color(0xFF0F172A)),
                        SizedBox(width: 4),
                        Text('Categories', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${activeCat == 'All' ? 'All Stores' : activeCat + 's'} (${filteredShops.length})',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),

        if (filteredShops.isEmpty)
          Container(
            padding: const EdgeInsets.all(30),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              children: [
                const Icon(Icons.store_mall_directory_outlined, size: 40, color: Color(0xFF94A3B8)),
                const SizedBox(height: 8),
                Text('No partner stores found for "$query"', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF475569))),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _storeSelectedCategory = null;
                      _storeSearchQuery = '';
                      _storeSearchCtrl.clear();
                    });
                  },
                  child: const Text('View All Categories', style: TextStyle(color: Color(0xFF6B926A), fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          )
        else
          ...filteredShops.map((shop) {
            final isOpen = shop.isOpenNow;

            return GestureDetector(
              onTap: () {
                setState(() {
                  _storeSelectedShopId = shop.shopId;
                  _freshMeatSelectedType = null;
                  _stationarySelectedType = null;
                  _shopSelectedSubCategory = null;
                  _storeSearchQuery = '';
                  _storeSearchCtrl.clear();
                });
                _resetShopCatalogScroll();
              },
              child: Container(
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.04),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Shop Cover Photo with Badges
                    Stack(
                      children: [
                        ClipRRect(
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
                          child: SizedBox(
                            height: 125,
                            width: double.infinity,
                            child: _buildSmartImage(
                              shop.coverUrl,
                              fit: BoxFit.cover,
                              fallback: Container(color: const Color(0xFF0F172A)),
                            ),
                          ),
                        ),
                        Container(
                          height: 125,
                          decoration: BoxDecoration(
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withOpacity(0.25),
                                Colors.black.withOpacity(0.75),
                              ],
                            ),
                          ),
                        ),
                        // Top Left: Rating & Distance
                        Positioned(
                          top: 8,
                          left: 10,
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.black.withOpacity(0.7),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.star_rounded, size: 13, color: Color(0xFFFBBF24)),
                                    const SizedBox(width: 3),
                                    Text(shop.rating, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Top Right: Open / Closed Badge
                        Positioned(
                          top: 8,
                          right: 10,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: isOpen ? const Color(0xFF22C55E) : const Color(0xFFDC2626),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isOpen) ...[
                                  Container(
                                    width: 5,
                                    height: 5,
                                    decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Text(
                                  isOpen ? 'Open Now' : 'Closed (Opens ${StoreShopItem.format12Hr(shop.openTime)})',
                                  style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: Colors.white),
                                ),
                              ],
                            ),
                          ),
                        ),
                        // Bottom on Cover: Name & Landmark
                        Positioned(
                          bottom: 8,
                          left: 12,
                          right: 12,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildShopNameSplit(
                                shop.name,
                                engStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                '📍 ${shop.landmark}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 10.5, color: Colors.white.withOpacity(0.9)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    // Bottom info strip
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.access_time_rounded, size: 13, color: Color(0xFF64748B)),
                              const SizedBox(width: 4),
                              Text(shop.formattedHours, style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  // 5. Step 3: Inside Shop Catalog View
  Widget _buildShopCatalogView() {
    final shop = _storeShops.firstWhere(
      (s) => s.shopId == _storeSelectedShopId,
      orElse: () => _storeShops.first,
    );
    // When Fresh Meat is opened with no specific type selected & no search query,
    // show the 4 Meat choices (Chicken, Mutton, Fish, Beef) first with their individual timings.
    if (shop.shopId == 'common-fresh-meat' &&
        _freshMeatSelectedType == null &&
        _storeSearchQuery.isEmpty) {
      return _buildFreshMeatThreeChoiceView(shop);
    }

    final isOpen = (shop.shopId == 'common-fresh-meat' && _freshMeatSelectedType != null)
        ? shop.isSubCategoryOpen(_freshMeatSelectedType!)
        : shop.isOpenNow;

    final shopOffer = (_activeOpenedOffer != null && _activeOpenedOffer!.shopId == shop.shopId)
        ? _activeOpenedOffer
        : _activeOffers.cast<ShopOffer?>().firstWhere((o) => o?.shopId == shop.shopId, orElse: () => null);
    final Map<String, ShopOfferProduct> offerProductMap = {
      if (shopOffer != null)
        for (final op in shopOffer.products) op.productId: op,
    };

    var products = shop.products;

    // Filter by selected Fresh Meat variety
    if (shop.shopId == 'common-fresh-meat' && _freshMeatSelectedType != null) {
      products = products.where((p) => p.subCategory == _freshMeatSelectedType).toList();
    }
    // Filter by selected Stationery subcategory
    else if (shop.shopId == 'common-stationary' && _stationarySelectedType != null) {
      products = products.where((p) => p.subCategory == _stationarySelectedType).toList();
    }
    // Filter by active Offers tab
    else if (_shopSelectedSubCategory == 'Offers' && shopOffer != null) {
      products = products.where((p) => offerProductMap.containsKey(p.id)).toList();
    }
    // Filter by general shop subcategory
    else if (_shopSelectedSubCategory != null) {
      products = products.where((p) => p.subCategory == _shopSelectedSubCategory).toList();
    }

    if (_storeSearchQuery.isNotEmpty) {
      products = products
          .where((p) =>
              p.name.toLowerCase().contains(_storeSearchQuery) ||
              p.subCategory.toLowerCase().contains(_storeSearchQuery))
          .toList();
    }

    // Group products by sub-category
    final Map<String, List<StoreProduct>> grouped = {};
    for (final p in products) {
      final sub = p.subCategory.isNotEmpty ? p.subCategory : 'General';
      grouped.putIfAbsent(sub, () => []).add(p);
    }
    final subCatKeys = grouped.keys.toList();

    return ListView(
      controller: _shopCatalogScrollCtrl,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 100),
      children: [
        // Shop Closed Notice Banner (if closed)
        if (!isOpen) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF1F2),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFFECDD3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.warning_amber_rounded, size: 16, color: Color(0xFFBE123C)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        shop.isClosedForFridayPrayer
                            ? 'Closed for Friday Prayer (12:00 PM – 2:30 PM)'
                            : shop.isClosedForSundayHoliday
                                ? 'Closed Today (Sunday Holiday)'
                                : 'Shop Currently Closed • Opens at ${StoreShopItem.format12Hr(shop.openTime)}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFFBE123C)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'You can browse products and counter prices, but adding to cart is paused until opening hours.',
                  style: TextStyle(fontSize: 10.5, color: Color(0xFF881337), height: 1.3),
                ),
              ],
            ),
          ),
        ],

        // Shop Offers & Category Switcher Tabs (shown when shop has an active offer)
        if (shopOffer != null) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                GestureDetector(
                  onTap: () => setState(() => _shopSelectedSubCategory = 'Offers'),
                  child: Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: _shopSelectedSubCategory == 'Offers' ? const Color(0xFFE11D48) : const Color(0xFFFFF1F2),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: _shopSelectedSubCategory == 'Offers' ? const Color(0xFFE11D48) : const Color(0xFFFECDD3),
                      ),
                    ),
                    child: Text(
                      '🎁 Offers (${offerProductMap.length})',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: _shopSelectedSubCategory == 'Offers' ? Colors.white : const Color(0xFFE11D48),
                      ),
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: () => setState(() => _shopSelectedSubCategory = null),
                  child: Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: _shopSelectedSubCategory == null ? const Color(0xFF0F172A) : Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                    ),
                    child: Text(
                      'All',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: _shopSelectedSubCategory == null ? Colors.white : const Color(0xFF334155),
                      ),
                    ),
                  ),
                ),
                ...shop.subCategories.map((cat) {
                  final sel = _shopSelectedSubCategory == cat;
                  return GestureDetector(
                    onTap: () => setState(() => _shopSelectedSubCategory = cat),
                    child: Container(
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: sel ? const Color(0xFF6B926A) : Colors.white,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: sel ? const Color(0xFF6B926A) : const Color(0xFFCBD5E1)),
                      ),
                      child: Text(
                        cat,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: sel ? Colors.white : const Color(0xFF334155),
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ],

        // Active Subcategory Filter Bar (shown only when a subcategory filter is active)
        if ((shop.shopId == 'common-fresh-meat' && _freshMeatSelectedType != null) ||
            (shop.shopId == 'common-stationary' && _stationarySelectedType != null) ||
            (_shopSelectedSubCategory != null)) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.filter_alt_outlined, size: 15, color: Color(0xFF6B926A)),
                    const SizedBox(width: 6),
                    Text(
                      'Filtered: ${_freshMeatSelectedType ?? _stationarySelectedType ?? _shopSelectedSubCategory}',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                    ),
                  ],
                ),
                GestureDetector(
                  onTap: () {
                    setState(() {
                      _freshMeatSelectedType = null;
                      _stationarySelectedType = null;
                      _shopSelectedSubCategory = null;
                    });
                    _resetShopCatalogScroll();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                    ),
                    child: const Text(
                      'Show All ✕',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF6B926A)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 16),

        // Sub-Category Sections
        if (subCatKeys.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Center(
              child: Text('No items match "${_storeSearchQuery}"', style: const TextStyle(fontSize: 13, color: Color(0xFF64748B))),
            ),
          )
        else
          ...subCatKeys.map((subCat) {
            final prods = grouped[subCat]!;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Sub-Category Section Header
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(width: 6, height: 6, decoration: const BoxDecoration(color: Color(0xFF6B926A), shape: BoxShape.circle)),
                          const SizedBox(width: 8),
                          Text(subCat, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                          const SizedBox(width: 6),
                          Text('(${prods.length})', style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                        ],
                      ),
                      const Text('SUB-CATEGORY', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF94A3B8), letterSpacing: 0.5)),
                    ],
                  ),
                ),

                // Products inside sub-category
                ...prods.map((prod) {
                  final offerItem = offerProductMap[prod.id];
                  final isWeightSplit = prod.weightSplit;
                  final hasVariants = !isWeightSplit && prod.variants.isNotEmpty;
                  final selectedWeight = isWeightSplit
                      ? (_storeSelectedWeights[prod.id] ?? '1kg')
                      : (hasVariants
                          ? (_storeSelectedWeights[prod.id] ?? prod.variants.first.label)
                          : 'std');
                  final basePrice = isWeightSplit
                      ? _calculateSplitPrice(prod.userPrice, selectedWeight)
                      : (hasVariants
                          ? prod.variants
                              .firstWhere((v) => v.label == selectedWeight, orElse: () => prod.variants.first)
                              .userPrice
                          : prod.userPrice);
                  final int activePrice = offerItem != null
                      ? (isWeightSplit
                          ? _calculateSplitPrice(offerItem.offerPrice, selectedWeight)
                          : (hasVariants
                              ? (offerItem.originalPrice > 0
                                  ? (basePrice * (offerItem.offerPrice / offerItem.originalPrice)).round()
                                  : offerItem.offerPrice)
                              : offerItem.offerPrice))
                      : basePrice;
                  final int strikePrice = offerItem != null
                      ? (isWeightSplit
                          ? _calculateSplitPrice(offerItem.originalPrice, selectedWeight)
                          : (hasVariants ? basePrice : offerItem.originalPrice))
                      : _getOriginalDisplayPrice(activePrice);
                  final cartKey = '${prod.id}__$selectedWeight';
                  final inCartQty = (_storeCartShopId == shop.shopId && _storeCartItems.containsKey(cartKey))
                      ? (_storeCartItems[cartKey]!['qty'] as int)
                      : 0;

                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: inCartQty > 0 ? const Color(0xFF6B926A) : const Color(0xFFE2E8F0),
                        width: inCartQty > 0 ? 1.8 : 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.03),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Product Photo on Top
                        Stack(
                          children: [
                            ClipRRect(
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(19)),
                              child: SizedBox(
                                height: 130,
                                width: double.infinity,
                                child: _buildSmartImage(
                                  prod.imgUrl,
                                  fit: BoxFit.cover,
                                  fallback: Container(color: const Color(0xFFF1F5F9), child: const Icon(Icons.fastfood, color: Colors.grey)),
                                ),
                              ),
                            ),
                            Positioned(
                              top: 8,
                              left: 8,
                              child: Row(
                                children: [
                                  if (prod.isHeavy)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      margin: const EdgeInsets.only(right: 4),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFD97706),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text('🏋️ 25kg Sack', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.white)),
                                    ),
                                  if (isWeightSplit)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withOpacity(0.75),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text('⚖️ 1kg Base: ₹${prod.userPrice}', style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.white)),
                                    )
                                  else
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withOpacity(0.7),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(prod.unitLabel, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.white)),
                                    ),
                                ],
                              ),
                            ),
                            Positioned(
                              top: 8,
                              right: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: prod.inStock ? Colors.white.withOpacity(0.95) : const Color(0xFFDC2626),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  prod.inStock ? '● In Stock' : 'Out of Stock',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: prod.inStock ? const Color(0xFF6B926A) : Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),

                        // Product Details & Add Stepper Below
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(prod.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                              if (prod.desc.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(prod.desc, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                              ],
                              const SizedBox(height: 8),

                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Text('₹$activePrice', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: offerItem != null ? const Color(0xFFE11D48) : const Color(0xFF0F172A))),
                                      const SizedBox(width: 5),
                                      Text('₹$strikePrice', style: const TextStyle(fontSize: 12, decoration: TextDecoration.lineThrough, color: Color(0xFF94A3B8), fontWeight: FontWeight.w600)),
                                      const SizedBox(width: 5),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                        decoration: BoxDecoration(
                                          color: offerItem != null ? const Color(0xFFFFF1F2) : const Color(0xFFDCFCE7),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          offerItem != null && shopOffer != null
                                              ? shopOffer.badgeText
                                              : '${_getDiscountPercent(activePrice, strikePrice)}% OFF',
                                          style: TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.w900,
                                            color: offerItem != null ? const Color(0xFFE11D48) : const Color(0xFF6B926A),
                                          ),
                                        ),
                                      ),
                                      if (isWeightSplit) ...[
                                        const SizedBox(width: 4),
                                        Text('($selectedWeight)', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF6B926A))),
                                      ],
                                    ],
                                  ),

                                  // ADD + or Stepper
                                  if (!isOpen)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE2E8F0),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Text('Shop Closed', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B))),
                                    )
                                  else if (!prod.inStock)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFEE2E2),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Text('Out of Stock', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFDC2626))),
                                    )
                                  else if (shop.subCategoryTimings.isNotEmpty && !shop.isSubCategoryOpen(prod.subCategory))
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFEF3C7),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: const Color(0xFFFDE68A)),
                                      ),
                                      child: Text(
                                        'Opens ${shop.subCategoryHoursLabel(prod.subCategory)}',
                                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFFB45309)),
                                      ),
                                    )
                                  else if (!prod.isAvailableNow)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFEF3C7),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: const Color(0xFFFDE68A)),
                                      ),
                                      child: Text(
                                        'Available ${prod.availableAfterLabel}',
                                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFFB45309)),
                                      ),
                                    )
                                  else if (inCartQty == 0)
                                    ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(0xFF6B926A),
                                        foregroundColor: Colors.white,
                                        elevation: 0,
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                      ),
                                      onPressed: () {
                                        _updateStoreCart(
                                          shopId: shop.shopId,
                                          shopName: shop.name,
                                          productId: prod.id,
                                          productName: prod.name,
                                          weight: selectedWeight,
                                          price: activePrice,
                                          isHeavy: prod.isHeavy,
                                          delta: 1,
                                        );
                                      },
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text('ADD', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: Colors.white)),
                                          SizedBox(width: 4),
                                          Icon(Icons.add_rounded, size: 16, color: Colors.white),
                                        ],
                                      ),
                                    )
                                  else
                                    Container(
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF6B926A),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            icon: const Icon(Icons.remove, size: 16, color: Colors.white),
                                            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                            padding: EdgeInsets.zero,
                                            onPressed: () {
                                              _updateStoreCart(
                                                shopId: shop.shopId,
                                                shopName: shop.name,
                                                productId: prod.id,
                                                productName: prod.name,
                                                weight: selectedWeight,
                                                price: activePrice,
                                                isHeavy: prod.isHeavy,
                                                delta: -1,
                                              );
                                            },
                                          ),
                                          Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 4),
                                            child: Text('$inCartQty', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: Colors.white)),
                                          ),
                                          IconButton(
                                            icon: const Icon(Icons.add, size: 16, color: Colors.white),
                                            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                            padding: EdgeInsets.zero,
                                            onPressed: () {
                                              _updateStoreCart(
                                                shopId: shop.shopId,
                                                shopName: shop.name,
                                                productId: prod.id,
                                                productName: prod.name,
                                                weight: selectedWeight,
                                                price: activePrice,
                                                isHeavy: prod.isHeavy,
                                                delta: 1,
                                              );
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),

                              // Product Variants (Ruled/Unruled, Size, Color, Brand)
                              if (hasVariants) ...[
                                const SizedBox(height: 10),
                                const Divider(height: 1, color: Color(0xFFF1F5F9)),
                                const SizedBox(height: 6),
                                const Text(
                                  'Select Option:',
                                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF94A3B8)),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: prod.variants.map((v) {
                                    final isVSelected = selectedWeight == v.label;
                                    return GestureDetector(
                                      onTap: () {
                                        setState(() {
                                          _storeSelectedWeights[prod.id] = v.label;
                                        });
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: isVSelected ? const Color(0xFF6B926A) : const Color(0xFFF8FAFC),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(
                                            color: isVSelected ? const Color(0xFF6B926A) : const Color(0xFFE2E8F0),
                                          ),
                                        ),
                                        child: Text(
                                          '${v.label} • ₹${v.userPrice}',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: isVSelected ? Colors.white : const Color(0xFF0F172A),
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],

                              // Bakery Weight Split Options: 100g, 250g, 500g, 1kg
                              if (isWeightSplit) ...[
                                const SizedBox(height: 10),
                                const Divider(height: 1, color: Color(0xFFF1F5F9)),
                                const SizedBox(height: 6),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: const [
                                    Text('Select Weight Variant:', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF94A3B8))),
                                    Text('Proportional Price', style: TextStyle(fontSize: 9.5, color: Color(0xFF64748B))),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: ['100g', '250g', '500g', '1kg'].map((w) {
                                    final splitP = _calculateSplitPrice(prod.userPrice, w);
                                    final isWSelected = selectedWeight == w;

                                    return Expanded(
                                      child: GestureDetector(
                                        onTap: () {
                                          setState(() {
                                            _storeSelectedWeights[prod.id] = w;
                                          });
                                        },
                                        child: Container(
                                          margin: const EdgeInsets.symmetric(horizontal: 2),
                                          padding: const EdgeInsets.symmetric(vertical: 4),
                                          decoration: BoxDecoration(
                                            color: isWSelected ? const Color(0xFF6B926A) : const Color(0xFFF8FAFC),
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(
                                              color: isWSelected ? const Color(0xFF6B926A) : const Color(0xFFE2E8F0),
                                            ),
                                          ),
                                          child: Column(
                                            children: [
                                              Text(
                                                w,
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: isWSelected ? Colors.white : const Color(0xFF0F172A),
                                                ),
                                              ),
                                              Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    '₹$splitP',
                                                    style: TextStyle(
                                                      fontSize: 9.5,
                                                      fontWeight: FontWeight.bold,
                                                      color: isWSelected ? const Color(0xFFFEF3C7) : const Color(0xFF6B926A),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 2),
                                                  Text(
                                                    '₹${_getOriginalDisplayPrice(splitP)}',
                                                    style: TextStyle(
                                                      fontSize: 8,
                                                      decoration: TextDecoration.lineThrough,
                                                      color: isWSelected ? Colors.white70 : const Color(0xFF94A3B8),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            );
          }),
      ],
    );
  }

  // Sub-Category Chip for Fresh Meat Switcher Bar
  Widget _buildMeatCategoryChip(String type, String label) {
    final isSel = _freshMeatSelectedType == type;
    return GestureDetector(
      onTap: () {
        setState(() {
          _freshMeatSelectedType = type;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSel ? const Color(0xFF6B926A) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSel ? const Color(0xFF166534) : const Color(0xFFFDE68A),
          ),
          boxShadow: isSel
              ? [
                  BoxShadow(
                    color: const Color(0xFF6B926A).withOpacity(0.25),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: isSel ? Colors.white : const Color(0xFF92400E),
          ),
        ),
      ),
    );
  }

  // Sub-Category Chip for Stationery Switcher Bar
  Widget _buildStationaryCategoryChip(String? type, String label) {
    final isSel = _stationarySelectedType == type;
    return GestureDetector(
      onTap: () {
        setState(() {
          _stationarySelectedType = type;
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSel ? const Color(0xFF0F172A) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSel ? const Color(0xFF0F172A) : const Color(0xFFCBD5E1),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: isSel ? Colors.white : const Color(0xFF475569),
          ),
        ),
      ),
    );
  }

  // Fresh Meat 4 Choices View (Chicken, Mutton, Fish, Beef)
  Widget _buildFreshMeatThreeChoiceView(StoreShopItem shop) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 100),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: GestureDetector(
            onTap: () {
              setState(() {
                _storeSelectedShopId = null;
                _freshMeatSelectedType = null;
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  Icon(Icons.arrow_back_rounded, size: 14, color: Color(0xFF0F172A)),
                  SizedBox(width: 4),
                  Text('All Stores', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                ],
              ),
            ),
          ),
        ),

        const SizedBox(height: 10),

        // Section Prompt Banner
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF6B926A), Color(0xFF166534)],
            ),
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF6B926A).withOpacity(0.25),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text('🥩', style: TextStyle(fontSize: 22)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text(
                      'Choose a Meat Category',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: Colors.white),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Tap Chicken, Mutton, Fish, or Beef to view live cuts and rates',
                      style: TextStyle(fontSize: 10.5, color: Color(0xFFFEF3C7)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // 4 Cards: Chicken, Mutton, Fish, Beef (with per-category opening/closing times)
        ...['Chicken', 'Mutton', 'Fish', 'Beef'].map((meatKey) {
          final isCatOpen = shop.isSubCategoryOpen(meatKey);
          final catHours = shop.subCategoryHoursLabel(meatKey);
          final statusText = isCatOpen ? 'OPEN • $catHours' : 'CLOSED • Available $catHours';
          final cfg = {
            'Chicken': {
              'title': 'Chicken (கோழி இறைச்சி)',
              'emoji': '🍗',
              'sub': 'Broiler Chicken, Nattu Kozhi, Kaadai (Quail), Boneless Breast & Lollipop Cuts',
              'rate': 'From ₹220 / kg • $catHours',
              'imgUrl': 'https://res.cloudinary.com/pyinpnev/image/upload/v1795526792/zippo-store/Meat/broiler_chicken.jpg',
              'color': isCatOpen ? const Color(0xFF6B926A) : const Color(0xFF64748B),
            },
            'Mutton': {
              'title': 'Mutton (ஆட்டிறைச்சி)',
              'emoji': '🥩',
              'sub': 'Velladu (Goat Meat), Semmari Aadu (Lamb Meat), Soup Bones & Eeral (Liver)',
              'rate': 'From ₹600 / kg • $catHours',
              'imgUrl': 'https://res.cloudinary.com/pyinpnev/image/upload/v1795526792/zippo-store/Meat/mutton.jpg',
              'color': isCatOpen ? const Color(0xFF92400E) : const Color(0xFF64748B),
            },
            'Fish': {
              'title': 'Fish & Seafood (மீன் வகைகள்)',
              'emoji': '🐟',
              'sub': 'Vanjaram Seer, Sankara Red Snapper, Nethili Anchovy, Ayala Mackerel & Sea Prawns',
              'rate': 'From ₹220 / kg • $catHours',
              'imgUrl': 'https://res.cloudinary.com/pyinpnev/image/upload/v1795526794/zippo-store/Meat/vanjaram_seer_fish.jpg',
              'color': isCatOpen ? const Color(0xFF0369A1) : const Color(0xFF64748B),
            },
            'Beef': {
              'title': 'Beef (மாட்டு இறைச்சி)',
              'emoji': '🥩',
              'sub': 'Boneless Cubes, Bone Curry Cut, Fresh Liver (Eeral) & Minced Keema',
              'rate': 'From ₹340 / kg • $catHours',
              'imgUrl': 'https://res.cloudinary.com/pyinpnev/image/upload/v1795526792/zippo-store/Meat/beef.jpg',
              'color': isCatOpen ? const Color(0xFF7F1D1D) : const Color(0xFF64748B),
            },
          }[meatKey]!;

          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _buildMeatChoiceLargeCard(
              title: cfg['title'] as String,
              emoji: cfg['emoji'] as String,
              tag: statusText,
              sub: cfg['sub'] as String,
              rate: cfg['rate'] as String,
              imgUrl: cfg['imgUrl'] as String,
              accentColor: cfg['color'] as Color,
              onTap: () {
                if (!isCatOpen) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('$meatKey is currently closed. Available $catHours'),
                      backgroundColor: const Color(0xFFDC2626),
                    ),
                  );
                  return;
                }
                setState(() {
                  _freshMeatSelectedType = meatKey;
                });
              },
            ),
          );
        }),
      ],
    );
  }

  Widget _buildMeatChoiceLargeCard({
    required String title,
    required String emoji,
    required String tag,
    required String sub,
    required String rate,
    required String imgUrl,
    required Color accentColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Image Stack
            Stack(
              children: [
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                  child: SizedBox(
                    height: 120,
                    width: double.infinity,
                    child: _buildSmartImage(
                      imgUrl,
                      fit: BoxFit.cover,
                      fallback: Container(color: const Color(0xFF0F172A)),
                    ),
                  ),
                ),
                Container(
                  height: 120,
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withOpacity(0.15),
                        Colors.black.withOpacity(0.75),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 10,
                  left: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: accentColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      tag,
                      style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 0.3),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 8,
                  left: 12,
                  right: 12,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: Colors.white),
                  ),
                ),
              ],
            ),

            // Card Body
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          sub,
                          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), height: 1.3),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEFCE8),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFFEF3C7)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Text('View Cuts', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF6B926A))),
                        SizedBox(width: 4),
                        Icon(Icons.arrow_forward_rounded, size: 14, color: Color(0xFF6B926A)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
  Widget _buildFloatingMenuButton() {
    final shop = _storeShops.firstWhere(
      (s) => s.shopId == _storeSelectedShopId,
      orElse: () => _storeShops.first,
    );
    final subs = shop.subCategories;

    return GestureDetector(
      onTap: () => _openSubCategoryJumpModal(shop),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF0F172A).withOpacity(0.95),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: const Color(0xFF334155)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.25),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.restaurant_menu_rounded, size: 16, color: Color(0xFFD4AF37)),
            const SizedBox(width: 6),
            const Text('MENU', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 0.5)),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: const Color(0xFF6B926A),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${subs.length}',
                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openSubCategoryJumpModal(StoreShopItem shop) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.75,
          ),
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Browse Menu Categories', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                      Text(shop.name, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    // "All Items" option at the top
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.apps_rounded, color: Color(0xFF6B926A)),
                      title: const Text('All Categories & Items', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEFCE8),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text('${shop.products.length} items', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF6B926A))),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        setState(() {
                          _freshMeatSelectedType = null;
                          _stationarySelectedType = null;
                          _shopSelectedSubCategory = null;
                          _storeSearchQuery = '';
                          _storeSearchCtrl.clear();
                        });
                        _resetShopCatalogScroll();
                      },
                    ),
                    const Divider(height: 1, color: Color(0xFFF1F5F9)),
                    ...shop.subCategories.map((sub) {
                      final count = shop.products.where((p) => p.subCategory == sub).length;
                      final isSelected = (shop.shopId == 'common-fresh-meat' && _freshMeatSelectedType == sub) ||
                          (shop.shopId == 'common-stationary' && _stationarySelectedType == sub) ||
                          (_shopSelectedSubCategory == sub);

                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          isSelected ? Icons.check_circle_rounded : Icons.subdirectory_arrow_right_rounded,
                          color: isSelected ? const Color(0xFF16A34A) : const Color(0xFF6B926A),
                        ),
                        title: Text(
                          sub,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w700,
                            color: isSelected ? const Color(0xFF0F172A) : const Color(0xFF334155),
                          ),
                        ),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: isSelected ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '$count items',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold,
                              color: isSelected ? const Color(0xFF16A34A) : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                        onTap: () {
                          Navigator.pop(ctx);
                          setState(() {
                            if (shop.shopId == 'common-fresh-meat') {
                              _freshMeatSelectedType = sub;
                            } else if (shop.shopId == 'common-stationary') {
                              _stationarySelectedType = sub;
                            } else {
                              _shopSelectedSubCategory = sub;
                            }
                            _storeSearchQuery = '';
                            _storeSearchCtrl.clear();
                          });
                          _resetShopCatalogScroll();
                        },
                      );
                    }),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // 7. Floating Bottom Cart Bar
  Widget _buildFloatingCartBar() {
    final totalQty = _storeCartTotalQty;
    final totalAmt = _storeCartItemsTotal;
    final delivery = _storeCartDeliveryFee;

    return GestureDetector(
      onTap: () => _openStoreCartSheet(),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  const Color(0xFF6B926A).withOpacity(0.92),
                  const Color(0xFF6B926A).withOpacity(0.92),
                ],
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white.withOpacity(0.35), width: 1.2),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF6B926A).withOpacity(0.32),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.shopping_bag_rounded, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$totalQty ${totalQty == 1 ? "ITEM" : "ITEMS"} ADDED',
                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 0.5),
                    ),
                    Text(
                      () {
                        final tags = <String>[];
                        if (_rainModeEnabled) tags.add('🌧️ +₹$_rainExtraFee Rain');
                        if (_peakModeEnabled) tags.add('🚦 +₹$_peakExtraFee Peak');
                        if (_isLateNightNow) tags.add('🌙 +₹$_lateNightExtraFee Night');
                        return tags.isEmpty
                            ? '₹$totalAmt + ₹$delivery Delivery'
                            : '₹$totalAmt + ₹$delivery (${tags.join(', ')})';
                      }(),
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: Colors.white),
                    ),
                    if (totalAmt < 100)
                      Text(
                        'Add ₹${100 - totalAmt} more to save ₹${_below100DeliveryFee - _standardDeliveryFee} on delivery!',
                        style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFFFEF08A)),
                      ),
                  ],
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                children: const [
                  Text('View Cart', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: Color(0xFF166534))),
                  SizedBox(width: 4),
                  Icon(Icons.arrow_forward_rounded, size: 14, color: Color(0xFF166534)),
                ],
              ),
            ),
          ],
        ),
          ),
        ),
      ),
    );
  }

  // 8. Slide-Over Bottom Sheet Cart & Checkout Drawer
  void _openStoreCartSheet() {
    final TextEditingController custNameCtrl = TextEditingController();
    final rawPhone = _primaryPhoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    final initialPhone = rawPhone.length > 10 ? rawPhone.substring(rawPhone.length - 10) : rawPhone;
    final TextEditingController custPhoneCtrl = TextEditingController(text: initialPhone);
    // Keep checkout address empty initially — never auto-populate from background GPS
    final TextEditingController custAddrCtrl = TextEditingController();
    final TextEditingController doorNoCtrl = TextEditingController();
    final TextEditingController streetCtrl = TextEditingController();
    final TextEditingController subLocalityCtrl = TextEditingController();
    final TextEditingController localityCtrl = TextEditingController();
    final TextEditingController cityCtrl = TextEditingController();
    final TextEditingController stateCtrl = TextEditingController();
    final TextEditingController pincodeCtrl = TextEditingController();
    final TextEditingController instructionsCtrl = TextEditingController();
    bool showDetailedFields = false;
    double? checkoutLat;
    double? checkoutLng;
    double? osrmDistKm;
    String? gpsErrorMsg;
    String? checkoutErrorMsg;
    List<PlaceSuggestion> storeAddrSuggestions = [];
    bool isFetchingStoreGps = false;
    bool isPlacingStoreOrder = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final cartItems = _storeCartItems.values.toList();
            final itemsTotal = _storeCartItemsTotal;
            final hasHeavy = _storeCartHasHeavy;

            // Calculate distance & fee slab from Melapalayam hub -> checkout coords (OSRM road km with Haversine fallback)
            final double? liveDistKm = (checkoutLat != null && checkoutLng != null)
                ? (osrmDistKm ??
                    LocationService.calculateRoadDistanceKm(
                      LocationService.melapalayamLat,
                      LocationService.melapalayamLng,
                      checkoutLat!,
                      checkoutLng!,
                    ))
                : null;
            final int? zoneBaseFee = LocationService.resolveZoneFeeByAddress(custAddrCtrl.text);
            final int? slabBaseFee = zoneBaseFee ??
                (liveDistKm != null ? LocationService.resolveDeliveryFeeForDistance(liveDistKm) : 24);
            final bool isOutOfCoverage = zoneBaseFee == null && liveDistKm != null && slabBaseFee == null;
            final bool isOutsideMelapalayam = (zoneBaseFee != null ? zoneBaseFee > 24 : (liveDistKm != null && liveDistKm > 3.0)) && !isOutOfCoverage;
            final int outsideAreaDiscount = (isOutsideMelapalayam && itemsTotal > 219) ? 10 : 0;
            final int effectiveBaseFee = ((slabBaseFee ?? 24) - outsideAreaDiscount).clamp(0, 9999);
            final int extraFees = (_rainModeEnabled ? _rainExtraFee : 0) +
                (_peakModeEnabled ? _peakExtraFee : 0) +
                (_isLateNightNow ? _lateNightExtraFee : 0) +
                (hasHeavy ? 15 : 0);
            final int deliveryFee = effectiveBaseFee + extraFees;
            final int grandTotal = itemsTotal + deliveryFee;

            return Container(
              height: MediaQuery.of(sheetCtx).size.height * 0.85,
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(sheetCtx).viewInsets.bottom + 16,
                top: 16,
                left: 18,
                right: 18,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFCBD5E1),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.shopping_bag_outlined, color: Color(0xFF6B926A), size: 22),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildShopNameSplit(
                          _storeCartShopName ?? 'Store Cart',
                          engStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 20),
                        onPressed: () => Navigator.pop(sheetCtx),
                      ),
                    ],
                  ),
                  const Divider(height: 18, color: Color(0xFFF1F5F9)),

                  // Delivery Fee Banner (Orders >= ₹100: ₹24, below ₹100: ₹34, +₹15 Rain Mode)
                  if (_rainModeEnabled)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFBFDBFE)),
                      ),
                      child: Row(
                        children: [
                          const Text('🌧️', style: TextStyle(fontSize: 14)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Rain Delivery +₹$_rainExtraFee is active due to rain in Melapalayam.',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF1D4ED8)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (isOutsideMelapalayam)
                    if (itemsTotal > 219)
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDF4),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFBBF7D0)),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.check_circle_rounded, size: 16, color: Color(0xFF16A34A)),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Outside-area ₹10 OFF delivery unlocked! (Orders above ₹219)',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF6B926A)),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEFCE8),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFFEF3C7)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Add ₹${220 - itemsTotal} more (above ₹219) for ₹10 OFF delivery fee',
                                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF6B926A)),
                                ),
                                Text('₹$itemsTotal / ₹220', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF94A3B8))),
                              ],
                            ),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: (itemsTotal / 220.0).clamp(0.0, 1.0),
                                minHeight: 5,
                                backgroundColor: const Color(0xFFFEF3C7),
                                valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF6B926A)),
                              ),
                            ),
                          ],
                        ),
                      )
                  else if (!isOutOfCoverage && itemsTotal >= 100)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFBBF7D0)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.check_circle_rounded, size: 16, color: Color(0xFF16A34A)),
                          const SizedBox(width: 8),
                          Text('Standard Delivery ₹$_standardDeliveryFee unlocked! (Orders ₹100+)', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF6B926A))),
                        ],
                      ),
                    )
                  else if (!isOutOfCoverage)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEFCE8),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFFEF3C7)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Add ₹${100 - itemsTotal} more for ₹$_standardDeliveryFee Delivery (now ₹$_below100DeliveryFee)', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF6B926A))),
                              Text('₹$itemsTotal / ₹100', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF94A3B8))),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: (itemsTotal / 100.0).clamp(0.0, 1.0),
                              minHeight: 5,
                              backgroundColor: const Color(0xFFFEF3C7),
                              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF6B926A)),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Cart Items List
                  Expanded(
                    child: ListView(
                      children: [
                        ...cartItems.map((item) {
                          final pName = item['productName'] as String;
                          final weight = item['weight'] as String;
                          final price = item['price'] as int;
                          final qty = item['qty'] as int;
                          final pid = item['productId'] as String;
                          final sId = item['shopId'] as String;
                          final sName = item['shopName'] as String;
                          final isHeavy = item['isHeavy'] as bool;

                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: const Color(0xFFE2E8F0)),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(pName, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                                      Row(
                                        children: [
                                          if (weight != 'std')
                                            Text('$weight • ', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF6B926A))),
                                          Text('₹$price', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                                          const SizedBox(width: 4),
                                          Text('₹${_getOriginalDisplayPrice(price)}', style: const TextStyle(fontSize: 10, decoration: TextDecoration.lineThrough, color: Color(0xFF94A3B8))),
                                          const SizedBox(width: 4),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                            decoration: BoxDecoration(color: const Color(0xFFDCFCE7), borderRadius: BorderRadius.circular(4)),
                                            child: Text('${_getDiscountPercent(price, _getOriginalDisplayPrice(price))}% OFF', style: const TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold, color: Color(0xFF6B926A))),
                                          ),
                                          if (isHeavy)
                                            const Text(' • 🏋️ Heavy', style: TextStyle(fontSize: 10, color: Color(0xFFD97706), fontWeight: FontWeight.bold)),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                Row(
                                  children: [
                                    Container(
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: const Color(0xFFCBD5E1)),
                                      ),
                                      child: Row(
                                        children: [
                                          IconButton(
                                            icon: const Icon(Icons.remove, size: 14),
                                            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                            padding: EdgeInsets.zero,
                                            onPressed: () {
                                              _updateStoreCart(
                                                shopId: sId,
                                                shopName: sName,
                                                productId: pid,
                                                productName: pName,
                                                weight: weight,
                                                price: price,
                                                isHeavy: isHeavy,
                                                delta: -1,
                                              );
                                              setModalState(() {});
                                              if (_storeCartItems.isEmpty) Navigator.pop(sheetCtx);
                                            },
                                          ),
                                          Text('$qty', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                          IconButton(
                                            icon: const Icon(Icons.add, size: 14),
                                            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                            padding: EdgeInsets.zero,
                                            onPressed: () {
                                              _updateStoreCart(
                                                shopId: sId,
                                                shopName: sName,
                                                productId: pid,
                                                productName: pName,
                                                weight: weight,
                                                price: price,
                                                isHeavy: isHeavy,
                                                delta: 1,
                                              );
                                              setModalState(() {});
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text('₹${price * qty}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                                  ],
                                ),
                              ],
                            ),
                          );
                        }),

                        // Heavy load notice
                        if (hasHeavy)
                          Container(
                            margin: const EdgeInsets.only(top: 4, bottom: 8),
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFFBEB),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFFDE68A)),
                            ),
                            child: Row(
                              children: const [
                                Text('🏋️', style: TextStyle(fontSize: 14)),
                                SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '+₹15 Heavy Bag Delivery Surcharge included for 25kg sack.',
                                    style: TextStyle(fontSize: 10.5, color: Color(0xFF92400E), fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                          ),

                        const SizedBox(height: 10),

                        // Delivery Address & Customer Contact Card
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'DELIVERY DETAILS',
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF0F172A), letterSpacing: 0.5),
                                  ),
                                  if (checkoutLat != null && checkoutLng != null)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: isOutOfCoverage ? const Color(0xFFFEE2E2) : const Color(0xFFDCFCE7),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        isOutOfCoverage
                                            ? 'Outside 10 km (${liveDistKm!.toStringAsFixed(1)} km)'
                                            : '✓ ${liveDistKm!.toStringAsFixed(2)} km • Pin Ready',
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w800,
                                          color: isOutOfCoverage ? const Color(0xFFDC2626) : const Color(0xFF6B926A),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),

                              // 1. Customer Name (UPPERCASE ONLY)
                              TextField(
                                controller: custNameCtrl,
                                textCapitalization: TextCapitalization.characters,
                                inputFormatters: [_UpperCaseTextFormatter()],
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                                decoration: InputDecoration(
                                  hintText: 'CUSTOMER FULL NAME',
                                  hintStyle: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
                                  prefixIcon: const Icon(Icons.person_outline_rounded, size: 18, color: Color(0xFF64748B)),
                                  filled: true,
                                  fillColor: Colors.white,
                                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF6B926A), width: 1.4)),
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                ),
                              ),
                              const SizedBox(height: 10),

                              // 2. Mobile Number (+91 default, 10 digits only)
                              TextField(
                                controller: custPhoneCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(10),
                                ],
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF0F172A), letterSpacing: 0.6),
                                decoration: InputDecoration(
                                  hintText: '10-Digit Mobile Number',
                                  hintStyle: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8), letterSpacing: 0),
                                  prefixIcon: Container(
                                    margin: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Text(
                                      '+91',
                                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
                                    ),
                                  ),
                                  prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
                                  filled: true,
                                  fillColor: Colors.white,
                                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF6B926A), width: 1.4)),
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                ),
                              ),
                              const SizedBox(height: 10),

                              // 3. Delivery Address with Integrated GPS Button & Melapalayam Autocomplete
                              TextField(
                                controller: custAddrCtrl,
                                maxLines: 2,
                                minLines: 1,
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
                                onChanged: (val) async {
                                  checkoutLat = null;
                                  checkoutLng = null;
                                  osrmDistKm = null;
                                  gpsErrorMsg = null;
                                  final q = val.trim();
                                  if (q.isEmpty) {
                                    setModalState(() => storeAddrSuggestions = []);
                                    return;
                                  }
                                  final matches = await LocationService.searchPlaces(q);
                                  if (modalCtx.mounted) {
                                    setModalState(() => storeAddrSuggestions = matches.take(5).toList());
                                  }
                                },
                                decoration: InputDecoration(
                                  hintText: 'Enter delivery address or tap GPS...',
                                  hintStyle: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8)),
                                  prefixIcon: const Icon(Icons.location_on_outlined, size: 18, color: Color(0xFF6B926A)),
                                  suffixIcon: GestureDetector(
                                    onTap: isFetchingStoreGps
                                        ? null
                                        : () async {
                                            setModalState(() {
                                              isFetchingStoreGps = true;
                                              gpsErrorMsg = null;
                                            });
                                            try {
                                              LocationPermission perm = await Geolocator.checkPermission();
                                              if (perm == LocationPermission.denied) {
                                                perm = await Geolocator.requestPermission();
                                              }
                                              if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
                                                if (modalCtx.mounted) {
                                                  setModalState(() {
                                                    isFetchingStoreGps = false;
                                                    gpsErrorMsg = 'Location permission denied. Please enter address manually.';
                                                  });
                                                }
                                                return;
                                              }
                                              Position? pos;
                                              try {
                                                pos = await Geolocator.getCurrentPosition(
                                                  desiredAccuracy: LocationAccuracy.high,
                                                  timeLimit: const Duration(seconds: 10),
                                                );
                                              } catch (_) {
                                                pos = await Geolocator.getLastKnownPosition();
                                              }
                                              if (pos == null) {
                                                if (modalCtx.mounted) {
                                                  setModalState(() {
                                                    isFetchingStoreGps = false;
                                                    gpsErrorMsg = 'GPS unavailable. Turn on Location Services or enter address manually.';
                                                  });
                                                }
                                                return;
                                              }
                                              final detailed = await LocationService.reverseGeocodeDetailed(pos.latitude, pos.longitude);
                                              if (modalCtx.mounted) {
                                                custAddrCtrl.text = detailed.formattedAddress;
                                                doorNoCtrl.text = detailed.doorNo;
                                                streetCtrl.text = detailed.street;
                                                subLocalityCtrl.text = detailed.subLocality;
                                                localityCtrl.text = detailed.locality;
                                                cityCtrl.text = detailed.city;
                                                stateCtrl.text = detailed.state;
                                                pincodeCtrl.text = detailed.pincode;
                                                checkoutLat = detailed.lat;
                                                checkoutLng = detailed.lng;
                                                osrmDistKm = null;
                                                setModalState(() {
                                                  isFetchingStoreGps = false;
                                                  storeAddrSuggestions = [];
                                                });
                                                LocationService.fetchOsrmRoadDistanceKm(
                                                  LocationService.melapalayamLat,
                                                  LocationService.melapalayamLng,
                                                  detailed.lat,
                                                  detailed.lng,
                                                ).then((km) {
                                                  if (modalCtx.mounted && checkoutLat == detailed.lat && checkoutLng == detailed.lng) {
                                                    setModalState(() => osrmDistKm = km);
                                                  }
                                                });
                                              }
                                            } catch (_) {
                                              if (modalCtx.mounted) {
                                                setModalState(() {
                                                  isFetchingStoreGps = false;
                                                  gpsErrorMsg = 'Could not capture GPS. You can enter address manually.';
                                                });
                                              }
                                            }
                                          },
                                    child: Container(
                                      margin: const EdgeInsets.all(6),
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE5F6DE),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: const Color(0xFFBBF7D0)),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (isFetchingStoreGps)
                                            const SizedBox(
                                              width: 12,
                                              height: 12,
                                              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF6B926A)),
                                            )
                                          else
                                            const Icon(Icons.my_location_rounded, size: 13, color: Color(0xFF6B926A)),
                                          const SizedBox(width: 4),
                                          Text(
                                            isFetchingStoreGps ? 'Wait' : 'GPS',
                                            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF6B926A)),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  filled: true,
                                  fillColor: Colors.white,
                                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF6B926A), width: 1.4)),
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                ),
                              ),

                              // Live Melapalayam Places Suggestions
                              if (storeAddrSuggestions.isNotEmpty)
                                Container(
                                  margin: const EdgeInsets.only(top: 6),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: const Color(0xFFE2E8F0)),
                                    boxShadow: [
                                      BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 8, offset: const Offset(0, 3)),
                                    ],
                                  ),
                                  child: Column(
                                    children: storeAddrSuggestions.map((s) {
                                      return InkWell(
                                        onTap: () {
                                          custAddrCtrl.text = s.fullAddress;
                                          checkoutLat = s.lat;
                                          checkoutLng = s.lng;
                                          osrmDistKm = null;
                                          setModalState(() => storeAddrSuggestions = []);
                                          LocationService.fetchOsrmRoadDistanceKm(
                                            LocationService.melapalayamLat,
                                            LocationService.melapalayamLng,
                                            s.lat,
                                            s.lng,
                                          ).then((km) {
                                            if (modalCtx.mounted && checkoutLat == s.lat && checkoutLng == s.lng) {
                                              setModalState(() => osrmDistKm = km);
                                            }
                                          });
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                          child: Row(
                                            children: [
                                              const Icon(Icons.place_rounded, size: 15, color: Color(0xFF6B926A)),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(s.displayName, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                                                    Text(s.fullAddress, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ),

                              const SizedBox(height: 8),

                              // Quick Melapalayam Area Chips
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  {'label': 'Periya Pallivasal', 'lat': 8.7052, 'lng': 77.7058},
                                  {'label': 'Hameempuram', 'lat': 8.7025, 'lng': 77.7085},
                                  {'label': 'Bazaar Main Road', 'lat': 8.7047, 'lng': 77.7058},
                                  {'label': 'Al-Ameen Nagar', 'lat': 8.7010, 'lng': 77.7030},
                                ].map((area) {
                                  return GestureDetector(
                                    onTap: () {
                                      custAddrCtrl.text = '${area['label']}, Melapalayam, Tirunelveli';
                                      localityCtrl.text = 'Melapalayam';
                                      subLocalityCtrl.text = area['label'] as String;
                                      cityCtrl.text = 'Tirunelveli';
                                      stateCtrl.text = 'Tamil Nadu';
                                      checkoutLat = area['lat'] as double;
                                      checkoutLng = area['lng'] as double;
                                      osrmDistKm = null;
                                      setModalState(() {
                                        storeAddrSuggestions = [];
                                        gpsErrorMsg = null;
                                      });
                                      LocationService.fetchOsrmRoadDistanceKm(
                                        LocationService.melapalayamLat,
                                        LocationService.melapalayamLng,
                                        checkoutLat!,
                                        checkoutLng!,
                                      ).then((km) {
                                        if (modalCtx.mounted) {
                                          setModalState(() => osrmDistKm = km);
                                        }
                                      });
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(999),
                                        border: Border.all(color: const Color(0xFFCBD5E1)),
                                      ),
                                      child: Text(
                                        area['label'] as String,
                                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF334155)),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: doorNoCtrl,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
                                decoration: InputDecoration(
                                  hintText: 'Door No. / House Name / Landmark (e.g. No 14, Near Masjid)',
                                  hintStyle: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                                  prefixIcon: const Icon(Icons.home_outlined, size: 17, color: Color(0xFF64748B)),
                                  filled: true,
                                  fillColor: Colors.white,
                                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF6B926A), width: 1.4)),
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  GestureDetector(
                                    onTap: () => setModalState(() => showDetailedFields = !showDetailedFields),
                                    child: Text(
                                      showDetailedFields ? 'Hide Extra Fields ▲' : '+ Street, Locality & Notes ▼',
                                      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF2563EB)),
                                    ),
                                  ),
                                  GestureDetector(
                                    onTap: () {
                                      custAddrCtrl.clear();
                                      doorNoCtrl.clear();
                                      streetCtrl.clear();
                                      subLocalityCtrl.clear();
                                      localityCtrl.clear();
                                      cityCtrl.clear();
                                      stateCtrl.clear();
                                      pincodeCtrl.clear();
                                      instructionsCtrl.clear();
                                      checkoutLat = null;
                                      checkoutLng = null;
                                      osrmDistKm = null;
                                      gpsErrorMsg = null;
                                      setModalState(() => storeAddrSuggestions = []);
                                    },
                                    child: const Text(
                                      'Clear Address',
                                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFFDC2626), decoration: TextDecoration.underline),
                                    ),
                                  ),
                                ],
                              ),
                              if (gpsErrorMsg != null) ...[
                                const SizedBox(height: 6),
                                Text(gpsErrorMsg!, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFFDC2626))),
                              ],
                              if (subLocalityCtrl.text.isNotEmpty || localityCtrl.text.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: const Color(0xFFE2E8F0)),
                                  ),
                                  child: Text(
                                    [
                                      if (subLocalityCtrl.text.isNotEmpty) 'Sub-locality: ${subLocalityCtrl.text}',
                                      if (localityCtrl.text.isNotEmpty) 'Locality: ${localityCtrl.text}',
                                      if (cityCtrl.text.isNotEmpty) 'City: ${cityCtrl.text}',
                                    ].join(' • '),
                                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF334155)),
                                  ),
                                ),
                              ],
                              if (showDetailedFields) ...[
                                const SizedBox(height: 8),
                                TextField(controller: streetCtrl, style: const TextStyle(fontSize: 11.5), decoration: _cleanInputDecoration('Street Name')),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Expanded(child: TextField(controller: subLocalityCtrl, style: const TextStyle(fontSize: 11.5), decoration: _cleanInputDecoration('Sub-locality'))),
                                    const SizedBox(width: 6),
                                    Expanded(child: TextField(controller: localityCtrl, style: const TextStyle(fontSize: 11.5), decoration: _cleanInputDecoration('Locality / Area'))),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Expanded(child: TextField(controller: cityCtrl, style: const TextStyle(fontSize: 11.5), decoration: _cleanInputDecoration('City / District'))),
                                    const SizedBox(width: 6),
                                    Expanded(child: TextField(controller: pincodeCtrl, keyboardType: TextInputType.number, style: const TextStyle(fontSize: 11.5), decoration: _cleanInputDecoration('PIN Code'))),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                TextField(controller: instructionsCtrl, style: const TextStyle(fontSize: 11.5), decoration: _cleanInputDecoration('Delivery Instructions (optional)')),
                              ],
                            ],
                          ),
                        ),

                        const SizedBox(height: 12),

                        // Bill Details
                        if (isOutOfCoverage)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0xFFFCA5A5)),
                            ),
                            child: Text(
                              '⚠️ Delivery unavailable: Selected location is ${liveDistKm!.toStringAsFixed(2)} km away (maximum supported radius is 10 km from Melapalayam).',
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFFB91C1C)),
                            ),
                          ),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Column(
                            children: [
                              if (liveDistKm != null && !isOutOfCoverage) ...[
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('📍 Delivery Distance', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF475569))),
                                    Text('${liveDistKm.toStringAsFixed(2)} km', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
                                  ],
                                ),
                                const SizedBox(height: 6),
                              ],
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('Item Total', style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
                                  Text('₹$itemsTotal', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    liveDistKm != null
                                        ? 'Delivery Fee (${liveDistKm.toStringAsFixed(2)} km)'
                                        : 'Delivery Fee (0–3 km)',
                                    style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                                  ),
                                  Text(
                                    '₹${slabBaseFee ?? 24}',
                                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                                  ),
                                ],
                              ),
                              if (outsideAreaDiscount > 0) ...[
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text(
                                      '🎉 Outside Area Discount (>₹219)',
                                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF6B926A)),
                                    ),
                                    Text(
                                      '-₹$outsideAreaDiscount',
                                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: Color(0xFF6B926A)),
                                    ),
                                  ],
                                ),
                              ],
                              if (_rainModeEnabled) ...[
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('🌧️ Rain Delivery', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF1D4ED8))),
                                    Text('+₹$_rainExtraFee', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF1D4ED8))),
                                  ],
                                ),
                              ],
                              if (_peakModeEnabled) ...[
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('🚦 Peak Time / Traffic Rush', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFFD97706))),
                                    Text('+₹$_peakExtraFee', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFFD97706))),
                                  ],
                                ),
                              ],
                              if (_isLateNightNow) ...[
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('🌙 Late-Night Delivery (After 10 PM)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF4338CA))),
                                    Text('+₹$_lateNightExtraFee', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF4338CA))),
                                  ],
                                ),
                              ],
                              if (hasHeavy) ...[
                                const SizedBox(height: 4),
                                const Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text('🏋️ Heavy Load Surcharge', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFFD97706))),
                                    Text('+₹15', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFFD97706))),
                                  ],
                                ),
                              ],
                              const Divider(height: 14, color: Color(0xFFE2E8F0)),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('Total Amount Payable', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
                                  Text('₹$grandTotal', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF6B926A))),
                                ],
                              ),
                              const SizedBox(height: 4),
                              const Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Payment Mode: Cash on Delivery (COD)',
                                  style: TextStyle(fontSize: 10.5, color: Color(0xFF6B926A), fontWeight: FontWeight.w800),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Inline Validation / 0-Rider Alert Banner (visible inside modal)
                  if (checkoutErrorMsg != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFFCA5A5)),
                      ),
                      child: Text(
                        checkoutErrorMsg!,
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFFB91C1C)),
                      ),
                    ),
                  ],

                  // Confirm Order Button (Asks Confirmation before placing COD order)
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF6B926A),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: (isPlacingStoreOrder || isOutOfCoverage)
                          ? null
                          : () async {
                              final name = custNameCtrl.text.trim();
                              final phone = custPhoneCtrl.text.replaceAll(RegExp(r'\D'), '');
                              final addr = custAddrCtrl.text.trim();

                              if (name.isEmpty) {
                                setModalState(() => checkoutErrorMsg = '⚠️ Please enter your Name to place the order.');
                                return;
                              }
                              if (phone.length < 10) {
                                setModalState(() => checkoutErrorMsg = '⚠️ Please enter a valid 10-digit Mobile Number.');
                                return;
                              }
                              if (addr.isEmpty) {
                                setModalState(() => checkoutErrorMsg = '⚠️ Please enter or select your Delivery Address.');
                                return;
                              }
                              setModalState(() => checkoutErrorMsg = null);

                              // Check live online rider availability
                              int onlineCount = _activeRidersCount;
                              try {
                                onlineCount = await _apiService.getActiveRidersCount();
                                if (mounted) setState(() => _activeRidersCount = onlineCount);
                              } catch (_) {}
                              if (onlineCount <= 0) {
                                if (modalCtx.mounted) {
                                  setModalState(() => checkoutErrorMsg = '🛵 No rider online right now. Wait for a rider to become available.');
                                  await showDialog<void>(
                                    context: modalCtx,
                                    builder: (dlgCtx) => AlertDialog(
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                      title: const Text('No Rider Online', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFFB91C1C))),
                                      content: const Text(
                                        'No rider online right now. Please wait for a rider to become available and try again.',
                                        style: TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
                                      ),
                                      actions: [
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F172A), foregroundColor: Colors.white),
                                          onPressed: () => Navigator.pop(dlgCtx),
                                          child: const Text('OK'),
                                        ),
                                      ],
                                    ),
                                  );
                                }
                                return;
                              }

                              final confirmed = await showDialog<bool>(
                                context: context,
                                builder: (confirmCtx) => AlertDialog(
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                                  title: const Text(
                                    'Confirm Your Order?',
                                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
                                  ),
                                  content: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Store: ${_storeCartShopName ?? 'Partner Store'}',
                                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                                      ),
                                      const SizedBox(height: 4),
                                      Text('Items: ${cartItems.length} item(s)', style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                                      Text('Address: $addr', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                                      const Divider(height: 16),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          const Text('Payable (Cash on Delivery):', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                          Text('₹$grandTotal', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF16A34A))),
                                        ],
                                      ),
                                    ],
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(confirmCtx, false),
                                      child: const Text('Edit', style: TextStyle(color: Color(0xFF64748B), fontWeight: FontWeight.bold)),
                                    ),
                                    ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(0xFF16A34A),
                                        foregroundColor: Colors.white,
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                      ),
                                      onPressed: () => Navigator.pop(confirmCtx, true),
                                      child: const Text('Confirm & Place Order', style: TextStyle(fontWeight: FontWeight.w800)),
                                    ),
                                  ],
                                ),
                              );

                              if (confirmed != true || !modalCtx.mounted) return;

                              await _submitStoreOrderToBackend(
                                sheetCtx: sheetCtx,
                                setModalState: setModalState,
                                setPlacing: (v) => isPlacingStoreOrder = v,
                                customerName: name,
                                customerPhone: '+91$phone',
                                customerAddr: addr,
                                paymentMethod: 'Cash on Delivery',
                                dropLat: checkoutLat,
                                dropLng: checkoutLng,
                                distanceKm: liveDistKm,
                                doorNo: doorNoCtrl.text.trim(),
                                street: streetCtrl.text.trim(),
                                subLocality: subLocalityCtrl.text.trim(),
                                locality: localityCtrl.text.trim(),
                                city: cityCtrl.text.trim(),
                                state: stateCtrl.text.trim(),
                                pincode: pincodeCtrl.text.trim(),
                                instructions: instructionsCtrl.text.trim(),
                              );
                            },
                      child: isPlacingStoreOrder
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.2),
                            )
                          : Text(
                              'Place COD Order • ₹$grandTotal →',
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
                            ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // Direct UPI App Payment Dialog (Opens GPay / PhonePe / Paytm via upi://pay, rotates account every 10 UPI orders)
  Future<Map<String, dynamic>?> _showDummyUpiScannerDialog({
    required int amount,
    required Map<String, dynamic> scannerInfo,
  }) async {
    final scanner = (scannerInfo['scanner'] as Map<String, dynamic>?) ??
        {
          'index': 0,
          'id': 'zippo.mpm1@dummyupi',
          'label': 'ZIPPO UPI Account #1',
          'accountTag': 'Account 1 (0–9)',
        };
    final usedInSlot = scannerInfo['usedInSlot'] ?? 0;
    final maxPerSlot = scannerInfo['maxPerSlot'] ?? 10;
    final upiId = scanner['id']?.toString() ?? 'zippo.mpm1@dummyupi';

    Future<void> launchUpiApp() async {
      final upiUri = Uri(
        scheme: 'upi',
        host: 'pay',
        queryParameters: {
          'pa': upiId,
          'pn': 'ZIPPO Express',
          'tn': 'ZIPPO Order Payment',
          'am': amount.toStringAsFixed(2),
          'cu': 'INR',
        },
      );
      try {
        final launched = await launchUrl(upiUri, mode: LaunchMode.externalApplication);
        if (!launched && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No UPI app (GPay / PhonePe / Paytm) found on this device.'),
              backgroundColor: const Color(0xFF6B926A),
            ),
          );
        }
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not open UPI app. Tap "Payment Done" after paying.'),
              backgroundColor: const Color(0xFF6B926A),
            ),
          );
        }
      }
    }

    return showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (dlgCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFDCFCE7),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF6B926A), size: 22),
            ),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Pay via UPI App',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Text(
                'ROTATING UPI • ${scanner['accountTag'] ?? 'Slot'} ($usedInSlot/$maxPerSlot)',
                style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: Color(0xFFB45309)),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: [
                  Text(
                    '₹$amount',
                    style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: Color(0xFF6B926A)),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    scanner['label']?.toString() ?? 'ZIPPO UPI Account',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'UPI ID: $upiId',
                    style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F172A),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: launchUpiApp,
                      icon: const Icon(Icons.open_in_new_rounded, size: 17),
                      label: const Text(
                        'Open GPay / PhonePe / Paytm',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Tap above to pay directly into our account, then tap "Payment Done • Place Order" below.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: Color(0xFF475569), height: 1.35),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dlgCtx, null),
            child: const Text('Cancel', style: TextStyle(color: Color(0xFF64748B), fontWeight: FontWeight.bold)),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF16A34A),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
            onPressed: () => Navigator.pop(dlgCtx, scanner),
            icon: const Icon(Icons.check_circle_rounded, size: 18),
            label: const Text('Payment Done • Place Order', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
          ),
        ],
      ),
    );
  }

  // Submit Store Order to Backend (Notifies Riders + Particular Shop)
  Future<void> _submitStoreOrderToBackend({
    required BuildContext sheetCtx,
    required StateSetter setModalState,
    required void Function(bool) setPlacing,
    required String customerName,
    required String customerPhone,
    required String customerAddr,
    required String paymentMethod,
    Map<String, dynamic>? upiDetails,
    double? dropLat,
    double? dropLng,
    double? distanceKm,
    String doorNo = '',
    String street = '',
    String subLocality = '',
    String locality = '',
    String city = '',
    String state = '',
    String pincode = '',
    String instructions = '',
  }) async {
    final shopId = _storeCartShopId;
    if (shopId == null || _storeCartItems.isEmpty) return;

    setModalState(() => setPlacing(true));

    final shop = _storeShops.firstWhere(
      (s) => s.shopId == shopId,
      orElse: () => _storeShops.first,
    );
    final fcmToken = await PreferencesService.getFcmToken();
    final itemsPayload = _storeCartItems.values.map((item) {
      return {
        'productId': item['productId'],
        'name': item['productName'],
        'weightKey': item['weight'],
        'price': item['price'],
        'qty': item['qty'],
        'isHeavy': item['isHeavy'],
      };
    }).toList();

    final resolvedLat = dropLat ?? _storeDropLat;
    final resolvedLng = dropLng ?? _storeDropLng;
    final resolvedArea = locality.isNotEmpty
        ? locality
        : (subLocality.isNotEmpty ? subLocality : 'Melapalayam');

    final payload = {
      'shopId': shopId,
      'customer': {
        'name': customerName.isNotEmpty ? customerName : 'CUSTOMER',
        'phone': customerPhone,
        'address': customerAddr,
        'doorNo': doorNo,
        'street': street,
        'subLocality': subLocality,
        'locality': locality,
        'city': city,
        'state': state,
        'pincode': pincode,
        'instructions': instructions,
        'area': resolvedArea,
        'dropCoords': {
          'lat': resolvedLat,
          'lng': resolvedLng,
        },
      },
      if (fcmToken != null && fcmToken.isNotEmpty) 'customerFcmToken': fcmToken,
      'items': itemsPayload,
      'distanceKm': distanceKm ?? shop.distanceKm,
      'paymentMethod': paymentMethod,
      if (upiDetails != null) 'upiDetails': upiDetails,
    };

    final res = await _apiService.createStoreOrder(payload);

    if (!mounted) return;
    setModalState(() => setPlacing(false));

    if (res['success'] == true && res['order'] != null) {
      final ord = res['order'] as Map<String, dynamic>;
      final orderNumber = ord['orderNumber']?.toString() ?? 'ORD-ORDER';
      final deliveryPin = ord['customerDeliveryPin']?.toString() ?? '0000';
      final sName = ord['shopName']?.toString() ?? (_storeCartShopName ?? 'Partner Store');
      final finalTotal = (ord['pricing']?['grandTotal'] as num?)?.toInt() ?? _storeCartGrandTotal;
      final orderModel = _storeOrderJsonToOrderModel(ord);

      await PreferencesService.saveOrderToStore({
        '_id': orderModel.id,
        'orderNumber': orderModel.orderNumber,
        'customerName': orderModel.customerName,
        'customerPhone': orderModel.customerPhone,
        'orderType': orderModel.orderType,
        'category': orderModel.category,
        'itemsList': orderModel.itemsList,
        'shopName': orderModel.shopName,
        'budget': orderModel.budget,
        'pickupAddress': orderModel.pickupAddress,
        'dropAddress': orderModel.dropAddress,
        'status': orderModel.status,
        'deliveryPin': orderModel.deliveryPin,
        'fare': orderModel.fare,
        'paymentMode': orderModel.paymentMode,
        'createdAt': orderModel.createdAt.toIso8601String(),
      });

      if (!mounted) return;
      Navigator.pop(sheetCtx);
      setState(() {
        _storeCartItems.clear();
        _storeCartShopId = null;
        _storeCartShopName = null;
        _activeOrder = orderModel;
        _customerActiveOrders = [orderModel, ..._customerActiveOrders.where((o) => o.id != orderModel.id)];
        _activeStoreOrderDbId = ord['_id']?.toString();
      });
      _showStoreOrderSuccessDialog(orderNumber, deliveryPin, sName, finalTotal);
    } else if (res['code'] == 'NO_RIDER_AVAILABLE') {
      _showNoRidersAvailableOrderDialog();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('⚠️ ${res['message'] ?? 'Could not place order. Check connection & online riders.'}'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  // 9. Order Success Dialog with 4-Digit Customer Delivery PIN
  void _showStoreOrderSuccessDialog(String orderId, String pin, String shopName, int total) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: const BoxDecoration(
                color: Color(0xFFDCFCE7),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.check_rounded, color: Color(0xFF16A34A), size: 36),
            ),
            const SizedBox(height: 12),
            const Text('Order Dispatched!', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
            const SizedBox(height: 4),
            Text('Sent to $shopName & online riders', style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
            const SizedBox(height: 14),

            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEFCE8),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFFEF3C7)),
              ),
              child: Column(
                children: [
                  const Text('YOUR 4-DIGIT DELIVERY PIN', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF6B926A), letterSpacing: 0.5)),
                  const SizedBox(height: 4),
                  Text(
                    pin,
                    style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: 4, color: Color(0xFF0F172A)),
                  ),
                  const SizedBox(height: 4),
                  const Text('Tell this PIN to the ZIPPO rider upon arrival', style: TextStyle(fontSize: 10, color: Color(0xFF78350F))),
                ],
              ),
            ),
            const SizedBox(height: 14),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Order ID:', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                Text(orderId, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Bill Payable (COD):', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                Text('₹$total', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: Color(0xFF16A34A))),
              ],
            ),
            const SizedBox(height: 16),

            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      side: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text(
                      'Close',
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF475569)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F172A),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      setState(() => _showTrackingModal = true);
                      _refreshActiveOrder();
                    },
                    icon: const Icon(Icons.my_location_rounded, size: 16),
                    label: const Text('Track Order →', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // Urgent Priority Toggle Card
  Widget _buildUrgentPriorityCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: const Text('⚡', style: TextStyle(fontSize: 14)),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text('Urgent Priority (அவசரம்)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF1E293B))),
                  Text('Direct dispatch, no batching (+₹15)', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                ],
              ),
            ],
          ),
          Switch(
            value: _isUrgent,
            activeColor: const Color(0xFF76C457),
            onChanged: (val) => setState(() => _isUrgent = val),
          ),
        ],
      ),
    );
  }

  // Modern Fare Engine & Action Button Bar
  Widget _buildFareEngineActionCard() {
    final fare = _calculateFare();
    final distText = _isCrossZone ? '• ~4.8 km (Cross-Zone)' : '• ~1.8 km';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F172A), Color(0xFF1E293B), Color(0xFF0F172A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFF1E293B)),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.18), blurRadius: 18, offset: const Offset(0, 6)),
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('DELIVERY CHARGE ',
                      style: TextStyle(color: Color(0xFF94A3B8), fontWeight: FontWeight.w800, fontSize: 9.5, letterSpacing: 1.2)),
                  const SizedBox(height: 2),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text('₹$fare',
                          style: const TextStyle(color: Color(0xFF76C457), fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: -0.5)),
                      const SizedBox(width: 6),
                      Text(distText,
                          style: const TextStyle(color: Color(0xFFA7DF92), fontWeight: FontWeight.bold, fontSize: 11)),
                    ],
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text('Payment Method', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 9.5)),
                  const SizedBox(height: 2),
                  Row(
                    children: const [
                      Icon(Icons.qr_code_2_rounded, size: 12, color: Color(0xFF76C457)),
                      SizedBox(width: 4),
                      Text('Cash / UPI Handover',
                          style: TextStyle(color: Color(0xFF76C457), fontWeight: FontWeight.bold, fontSize: 11)),
                    ],
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 10),
          const Divider(color: Color(0xFF1E293B), height: 1),
          const SizedBox(height: 10),

          const Text(
            'Base fee ₹30 covers up to 2 km inside Melapalayam. Zero convenience fee.',
            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 9.5),
          ),

          const SizedBox(height: 12),

          // Confirm & Place Order Action Button
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: const Color(0xFF76C457),
              borderRadius: BorderRadius.circular(9999),
              boxShadow: [
                BoxShadow(color: const Color(0xFF76C457).withOpacity(0.45), blurRadius: 18, offset: const Offset(0, 4)),
              ],
            ),
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                foregroundColor: const Color(0xFF0F172A),
                shadowColor: Colors.transparent,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
              ),
              icon: _isPlacingOrder
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0F172A)))
                  : const Icon(Icons.delivery_dining_rounded, size: 20),
              label: Text(
                _isPlacingOrder ? 'Placing Order...' : 'Confirm & Place Order  🛵',
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
              ),
              onPressed: _isPlacingOrder ? null : _placeCustomerOrder,
            ),
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------
  // 3. MODAL: ORDER TRACKING DETAIL SHEET
  // ----------------------------------------------------
  Widget _buildCustomerTrackingModal() {
    final status = _activeOrder!.status;

    return Container(
      color: Colors.white,
      child: Column(
        children: [
          // Tracking Header
          Container(
            color: const Color(0xFF0F172A),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('LIVE STATUS TRACKER',
                          style: TextStyle(color: Color(0xFF86CF69), fontWeight: FontWeight.w800, fontSize: 9, letterSpacing: 1.2)),
                      const SizedBox(height: 2),
                      Text(
                        'Order #${_activeOrder!.orderNumber}',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15),
                      ),
                      if (_activeOrder!.shopName != null && _activeOrder!.shopName!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        _buildShopNameSplit(
                          _activeOrder!.shopName!,
                          engStyle: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12),
                          tamilStyle: const TextStyle(color: Color(0xFF86CF69), fontWeight: FontWeight.w600, fontSize: 10.5),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 20),
                  onPressed: () async {
                    if (_activeOrder != null && (_activeOrder!.isDelivered || _activeOrder!.isCancelled)) {
                      await PreferencesService.clearCustomerActiveOrderId();
                      setState(() {
                        _showTrackingModal = false;
                        _activeOrder = null;
                      });
                    } else {
                      setState(() => _showTrackingModal = false);
                    }
                  },
                ),
              ],
            ),
          ),

          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Delivery PIN Card (only while trip is ongoing)
                if (!_activeOrder!.isDelivered && !_activeOrder!.isCancelled) ...[
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      ),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: const Color(0xFF76C457).withOpacity(0.4)),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withOpacity(0.12), blurRadius: 15, offset: const Offset(0, 4)),
                      ],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: const [
                            Text('DELIVERY HANDOVER PIN',
                                style: TextStyle(color: Color(0xFF86CF69), fontWeight: FontWeight.w800, fontSize: 9.5)),
                            SizedBox(height: 2),
                            Text('Share with rider only upon package receipt', style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 10)),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF76C457).withOpacity(0.2),
                            border: Border.all(color: const Color(0xFF76C457).withOpacity(0.5)),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            _activeOrder!.deliveryPin,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w900,
                              fontSize: 18,
                              color: Color(0xFF76C457),
                              letterSpacing: 2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // Delivery Completed Celebration Card
                if (_activeOrder!.isDelivered) ...[
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0F172A), Color(0xFF162A1A)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: const Color(0xFF76C457).withOpacity(0.4)),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF76C457).withOpacity(0.2),
                          blurRadius: 15,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.check_circle_rounded, color: Color(0xFF76C457), size: 48),
                        const SizedBox(height: 10),
                        const Text(
                          'Order Delivered Successfully! 🎉',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Delivery PIN verified and package handed over.\nTotal Fare: ₹${_activeOrder!.fare}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFFE5F6DE), fontSize: 11.5, height: 1.4),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFF59E0B),
                              foregroundColor: const Color(0xFF0F172A),
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                            ),
                            icon: const Icon(Icons.star_rounded, size: 18, color: Color(0xFF0F172A)),
                            label: const Text('Rate Delivery Experience ⭐',
                                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                            onPressed: () => _showOrderFeedbackDialog(_activeOrder!),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF76C457),
                              foregroundColor: const Color(0xFF0F172A),
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                            ),
                            onPressed: () async {
                              await PreferencesService.clearCustomerActiveOrderId();
                              setState(() {
                                _showTrackingModal = false;
                                _activeOrder = null;
                              });
                            },
                            child: const Text('Back to Home', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // Order Cancelled Card
                if (_activeOrder!.isCancelled) ...[
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF1F2),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: const Color(0xFFFECDD3)),
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.cancel_outlined, color: Color(0xFFE11D48), size: 40),
                        const SizedBox(height: 8),
                        const Text('Order Cancelled',
                            style: TextStyle(color: Color(0xFF9F1239), fontWeight: FontWeight.w900, fontSize: 15)),
                        const SizedBox(height: 4),
                        const Text('This order has been cancelled and closed.',
                            style: TextStyle(color: Color(0xFFE11D48), fontSize: 11)),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF9F1239),
                              side: const BorderSide(color: Color(0xFFFECDD3)),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                            ),
                            icon: const Icon(Icons.feedback_outlined, size: 16),
                            label: const Text('Give Feedback on Cancellation',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                            onPressed: () => _showOrderFeedbackDialog(_activeOrder!),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFE11D48),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                            ),
                            onPressed: () async {
                              await PreferencesService.clearCustomerActiveOrderId();
                              setState(() {
                                _showTrackingModal = false;
                                _activeOrder = null;
                              });
                            },
                            child: const Text('Return to Home', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // Milestones Stepper
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('TRIP PROGRESSION',
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 10.5, color: Color(0xFF334155), letterSpacing: 0.5)),
                      const SizedBox(height: 12),
                      _buildStepperStep(
                        isCompleted: true,
                        title: 'Order Placed',
                        subtitle: 'Broadcasted to ZIPPO Rider Pool',
                      ),
                      _buildStepperStep(
                        isCompleted: status == 'RIDER_ASSIGNED' || status == 'ITEM_PURCHASED' || status == 'ON_THE_WAY' || status == 'DELIVERED',
                        title: 'Rider Claimed & Assigned',
                        subtitle: _activeOrder!.riderName ?? 'Awaiting nearest rider claim',
                      ),
                      _buildStepperStep(
                        isCompleted: status == 'ITEM_PURCHASED' || status == 'ON_THE_WAY' || status == 'DELIVERED',
                        title: 'Item Purchased / Picked',
                        subtitle: 'At merchant or pickup point',
                      ),
                      _buildStepperStep(
                        isCompleted: status == 'DELIVERED',
                        isLast: true,
                        title: 'Delivered to Hand',
                        subtitle: 'Verified via 4-digit PIN',
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // Assigned Rider Card
                if (_activeOrder!.riderName != null) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: const Color(0xFFE5F6DE),
                                border: Border.all(color: const Color(0xFFCBEDBC)),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              alignment: Alignment.center,
                              child: const Text('🛵', style: TextStyle(fontSize: 20)),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(_activeOrder!.riderName!,
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: Color(0xFF0F172A))),
                                const Text('Hero Splendor • TN-72-AB-4021', style: TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                                const SizedBox(height: 2),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFE5F6DE),
                                    borderRadius: BorderRadius.circular(9999),
                                  ),
                                  child: const Text('Verified Partner',
                                      style: TextStyle(color: Color(0xFF3A642B), fontWeight: FontWeight.bold, fontSize: 8.5)),
                                ),
                              ],
                            ),
                          ],
                        ),
                        if (_activeOrder!.riderPhone != null)
                          GestureDetector(
                            onTap: () => launchUrl(Uri.parse('tel:${_activeOrder!.riderPhone}')),
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: const Color(0xFF76C457),
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF76C457).withOpacity(0.4),
                                    blurRadius: 10,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: const Icon(Icons.phone, color: Color(0xFF0F172A), size: 16),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // Cancellation Section
                if (!_activeOrder!.isDelivered && !_activeOrder!.isCancelled)
                  Builder(
                    builder: (_) {
                      final isStore = _activeStoreOrderDbId != null && _activeOrder!.id == _activeStoreOrderDbId;
                      final allowCancel = isStore ? _activeOrder!.status == 'ORDER_PLACED' : _activeOrder!.canCancel;
                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Order Cancellation', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF1E293B))),
                                  Text(
                                    allowCancel
                                        ? (isStore ? 'Free before a rider is assigned.' : 'Free before rider purchases item.')
                                        : (isStore ? '🔒 Locked: Rider already assigned.' : '🔒 Locked: Item bought from shop.'),
                                    style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                                  ),
                                ],
                              ),
                            ),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: allowCancel ? const Color(0xFFFFF1F2) : const Color(0xFFE2E8F0),
                                foregroundColor: allowCancel ? const Color(0xFFE11D48) : const Color(0xFF94A3B8),
                                elevation: 0,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                              ),
                              onPressed: allowCancel ? _handleCustomerCancel : null,
                              child: const Text('Cancel', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepperStep({required bool isCompleted, required String title, required String subtitle, bool isLast = false}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: isCompleted ? const Color(0xFF76C457) : const Color(0xFFE2E8F0),
                shape: BoxShape.circle,
                boxShadow: isCompleted
                    ? [
                        BoxShadow(
                          color: const Color(0xFF76C457).withOpacity(0.4),
                          blurRadius: 6,
                        ),
                      ]
                    : null,
              ),
              alignment: Alignment.center,
              child: isCompleted
                  ? const Text('✓', style: TextStyle(color: Color(0xFF0F172A), fontSize: 10, fontWeight: FontWeight.w900))
                  : const Text('', style: TextStyle(fontSize: 10)),
            ),
            if (!isLast)
              Container(
                width: 2,
                height: 24,
                color: isCompleted ? const Color(0xFF76C457) : const Color(0xFFE2E8F0),
              ),
          ],
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 11.5,
                color: isCompleted ? const Color(0xFF0F172A) : const Color(0xFF94A3B8),
              ),
            ),
            Text(subtitle, style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
          ],
        ),
      ],
    );
  }

  // ----------------------------------------------------
  // 4. VIEW B: RIDER PARTNER PORTAL
  // ----------------------------------------------------
  Widget _buildRiderView() {
    if (!_isRiderLoggedIn) {
      return _buildRiderLoginView();
    }
    return _buildRiderDashboardView();
  }

  Widget _buildRiderLoginView() {
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.all(24),
        color: const Color(0xFFF8FAFC),
        child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Image.asset(
              'assets/logo.png',
              cacheWidth: 150,
              cacheHeight: 150,
              width: 72,
              height: 72,
              fit: BoxFit.cover,
              errorBuilder: (ctx, err, stack) => Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF5DA441), Color(0xFF76C457), Color(0xFFBEF264)],
                    begin: Alignment.bottomLeft,
                    end: Alignment.topRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: const Icon(Icons.two_wheeler_rounded, size: 34, color: Color(0xFF0F172A)),
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text('Rider Partner Portal', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: Color(0xFF0F172A))),
          const Text('ZIPPO Dispatch Partner', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 10, offset: const Offset(0, 3)),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FutureBuilder<bool>(
                  future: PreferencesService.isAdminLoggedIn(),
                  builder: (context, snapshot) {
                    if (snapshot.data == true) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0F172A),
                              foregroundColor: const Color(0xFF38BDF8),
                              side: const BorderSide(color: Color(0xFF38BDF8), width: 1.2),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            icon: const Icon(Icons.shield_rounded, size: 16, color: Color(0xFF38BDF8)),
                            label: const Text('Admin Console Active (Tap to Open)',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => const AdminShellScreen()),
                              );
                            },
                          ),
                        ),
                      );
                    }
                    return const SizedBox.shrink();
                  },
                ),
                const Text('PORTAL ACCESS PASSWORD (கடவுச்சொல்)',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFF475569))),
                const SizedBox(height: 6),
                TextField(
                  controller: _riderLoginPasswordCtrl,
                  obscureText: _obscureRiderPassword,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  decoration: _cleanInputDecoration('Rider Passcode or Admin Key').copyWith(
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscureRiderPassword ? Icons.visibility_off_rounded : Icons.visibility_rounded,
                        size: 18,
                        color: const Color(0xFF64748B),
                      ),
                      onPressed: () => setState(() => _obscureRiderPassword = !_obscureRiderPassword),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF76C457),
                      foregroundColor: const Color(0xFF0F172A),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shadowColor: const Color(0xFF76C457).withOpacity(0.45),
                    ),
                    onPressed: _isRiderLoading ? null : _loginRider,
                    child: _isRiderLoading
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0F172A)))
                        : const Text('Access Dispatch Portal', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                  ),
                ),
                const SizedBox(height: 10),
                Center(
                  child: TextButton.icon(
                    onPressed: () => setState(() => _currentViewMode = 'customer'),
                    icon: const Icon(Icons.arrow_back, size: 14, color: Color(0xFF64748B)),
                    label: const Text('Back to Customer App',
                        style: TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
  }

  Widget _buildRiderDashboardView() {
    return Column(
      children: [
        // Top Curved Header (Collapses smoothly when scrolling orders bottom-to-top)
        AnimatedCrossFade(
          duration: const Duration(milliseconds: 240),
          sizeCurve: Curves.easeOutCubic,
          crossFadeState: _isRiderHeaderCompact
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          secondChild: Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF0F172A), Color(0xFF1E293B), Color(0xFF162A1A)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: [
                BoxShadow(
                  color: Color(0x28000000),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            padding: EdgeInsets.fromLTRB(14, MediaQuery.of(context).padding.top + 10, 14, 10),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => setState(() {
                    _isRiderHeaderCompact = false;
                    _currentViewMode = 'customer';
                  }),
                  child: Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.arrow_back, color: Colors.white, size: 17),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _loggedInRider?.name ?? 'Rider Partner',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14.5),
                      ),
                      Text(
                        'Orders: $_todayOrdersCount • Cash ₹$_todayCashTotal • UPI ₹$_todayUpiTotal',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 10.5, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => _toggleRiderOnline(!_isRiderOnline),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: _isRiderOnline ? const Color(0xFF76C457).withOpacity(0.22) : Colors.redAccent.withOpacity(0.22),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: _isRiderOnline ? const Color(0xFF76C457) : Colors.redAccent),
                    ),
                    child: Text(
                      _isRiderOnline ? '● ONLINE' : '● OFFLINE',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        color: _isRiderOnline ? const Color(0xFFA7DF92) : const Color(0xFFFCA5A5),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          firstChild: Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF0F172A), Color(0xFF1E293B), Color(0xFF162A1A)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
            boxShadow: [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 18,
                offset: Offset(0, 8),
              ),
            ],
          ),
          padding: EdgeInsets.fromLTRB(16, MediaQuery.of(context).padding.top + 26, 16, 20),
          child: Column(
            children: [
              // Top Navigation Row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  GestureDetector(
                    onTap: () => setState(() => _currentViewMode = 'customer'),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.12),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.arrow_back, color: Colors.white, size: 18),
                    ),
                  ),
                  const Text(
                    'Rider Profile',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      letterSpacing: 0.3,
                    ),
                  ),
                  Row(
                    children: [
                      // Rider Notification Bell Icon with dynamic active fill color
                      GestureDetector(
                        onTap: () async {
                          await PreferencesService.markNotificationsAsRead();
                          final notifs = await PreferencesService.getInAppNotifications();
                          if (mounted) {
                            setState(() {
                              _inAppNotifications = notifs;
                              _showNotificationDrawer = !_showNotificationDrawer;
                            });
                          }
                        },
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: _hasUnreadNotifications
                                ? const Color(0xFF22C55E).withOpacity(0.22)
                                : Colors.white.withOpacity(0.12),
                            border: Border.all(
                              color: _hasUnreadNotifications
                                  ? const Color(0xFF22C55E)
                                  : Colors.white24,
                              width: _hasUnreadNotifications ? 1.5 : 1.0,
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _hasUnreadNotifications
                                ? Icons.notifications_active_rounded
                                : Icons.notifications_none_rounded,
                            color: _hasUnreadNotifications
                                ? const Color(0xFF22C55E)
                                : const Color(0xFF94A3B8),
                            size: 17,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        icon: const Icon(Icons.refresh_rounded, color: Colors.white70, size: 20),
                        tooltip: 'Refresh Pool',
                        onPressed: () {
                          _fetchRiderPool();
                _syncRiderCompletedTrips();
                          _fetchRiderActiveOrder();
                          if (_loggedInRider != null) {
                            _apiService.getRiderProfile(_loggedInRider!.id).then((r) {
                              if (mounted) setState(() => _loggedInRider = r);
                            }).catchError((_) {});
                          }
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.logout_rounded, color: Colors.redAccent, size: 20),
                        tooltip: 'Logout',
                        onPressed: _logoutRider,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Center Avatar
              Stack(
                alignment: Alignment.bottomRight,
                children: [
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xFF76C457).withOpacity(0.4), width: 2),
                    ),
                    child: CircleAvatar(
                      radius: 34,
                      backgroundColor: const Color(0xFF76C457),
                      child: const Icon(Icons.two_wheeler_rounded, size: 36, color: Color(0xFF0F172A)),
                    ),
                  ),
                  Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: _isRiderOnline ? const Color(0xFF76C457) : Colors.redAccent,
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xFF0F172A), width: 2),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Rider Name & Subtitle
              Text(
                _loggedInRider?.name ?? 'Peer Mohamed',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                  letterSpacing: 0.2,
                ),
              ),
              const SizedBox(height: 2),
              const Text(
                'Delivery Partner • ZIPPO Hub',
                style: TextStyle(
                  color: Color(0xFFA7DF92),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 16),

              // 4 Quick Metrics / Info Cards (Real-time data based on today's deliveries)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildRiderHeaderBadge(
                    icon: Icons.inventory_2_outlined,
                    title: 'Today Orders',
                    subtitle: '$_todayOrdersCount',
                    iconColor: const Color(0xFF76C457),
                  ),
                  _buildRiderHeaderBadge(
                    icon: Icons.payments_outlined,
                    title: 'Today Cash',
                    subtitle: '₹$_todayCashTotal',
                    iconColor: const Color(0xFF38BDF8),
                  ),
                  _buildRiderHeaderBadge(
                    icon: Icons.qr_code_2_rounded,
                    title: 'Today UPI',
                    subtitle: '₹$_todayUpiTotal',
                    iconColor: const Color(0xFFA78BFA),
                  ),
                  GestureDetector(
                    onTap: () => _toggleRiderOnline(!_isRiderOnline),
                    child: _buildRiderHeaderBadge(
                      icon: _isRiderOnline ? Icons.power_settings_new_rounded : Icons.power_off_rounded,
                      title: 'Duty',
                      subtitle: _isRiderOnline ? 'ONLINE' : 'OFFLINE',
                      iconColor: _isRiderOnline ? const Color(0xFF76C457) : Colors.redAccent,
                      highlight: true,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        ),

        // Bottom Section: 2 Segmented Tabs (Tactile Pill Slider Track)
        Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A).withOpacity(0.55),
            border: Border.all(color: const Color(0xFF334155).withOpacity(0.7)),
            borderRadius: BorderRadius.circular(9999),
          ),
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _riderTab = 'active'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: _riderTab == 'active' ? const Color(0xFF76C457) : Colors.transparent,
                      borderRadius: BorderRadius.circular(9999),
                      boxShadow: _riderTab == 'active'
                          ? [
                              BoxShadow(
                                color: const Color(0xFF76C457).withOpacity(0.45),
                                blurRadius: 16,
                                offset: const Offset(0, 3),
                              ),
                            ]
                          : null,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.electric_moped_outlined,
                          size: 16,
                          color: _riderTab == 'active' ? const Color(0xFF0F172A) : const Color(0xFFCBD5E1),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Active Orders',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                            color: _riderTab == 'active' ? const Color(0xFF0F172A) : const Color(0xFFCBD5E1),
                          ),
                        ),
                        if (_riderPoolOrders.isNotEmpty && _riderActiveTrip == null) ...[
                          const SizedBox(width: 5),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                              color: _riderTab == 'active' ? const Color(0xFF0F172A) : const Color(0xFF76C457),
                              borderRadius: BorderRadius.circular(9999),
                            ),
                            child: Text(
                              '${_riderPoolOrders.length}',
                              style: TextStyle(
                                fontSize: 10,
                                color: _riderTab == 'active' ? const Color(0xFF76C457) : const Color(0xFF0F172A),
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () { setState(() => _riderTab = 'completed'); _syncRiderCompletedTrips(); },
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: _riderTab == 'completed' ? const Color(0xFF76C457) : Colors.transparent,
                      borderRadius: BorderRadius.circular(9999),
                      boxShadow: _riderTab == 'completed'
                          ? [
                              BoxShadow(
                                color: const Color(0xFF76C457).withOpacity(0.45),
                                blurRadius: 16,
                                offset: const Offset(0, 3),
                              ),
                            ]
                          : null,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.task_alt_rounded,
                          size: 16,
                          color: _riderTab == 'completed' ? const Color(0xFF0F172A) : const Color(0xFFCBD5E1),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Completed Orders',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w900,
                            color: _riderTab == 'completed' ? const Color(0xFF0F172A) : const Color(0xFFCBD5E1),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // Tab Content Feed (Collapses Rider header when scrolling down, expands when scrolling up)
        Expanded(
          child: NotificationListener<UserScrollNotification>(
            onNotification: (notification) {
              if (notification.direction == ScrollDirection.reverse && !_isRiderHeaderCompact) {
                setState(() => _isRiderHeaderCompact = true);
              } else if (notification.direction == ScrollDirection.forward && _isRiderHeaderCompact) {
                setState(() => _isRiderHeaderCompact = false);
              }
              return false;
            },
            child: _riderTab == 'active'
                ? _buildRiderActiveOrdersTab()
                : _buildRiderCompletedOrdersTab(),
          ),
        ),
      ],
    );
  }

  Widget _buildRiderHeaderBadge({
    required IconData icon,
    required String title,
    required String subtitle,
    Color? iconColor,
    bool highlight = false,
  }) {
    return Container(
      width: 78,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      decoration: BoxDecoration(
        color: highlight
            ? (iconColor ?? const Color(0xFF76C457)).withOpacity(0.18)
            : Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: highlight
              ? (iconColor ?? const Color(0xFF76C457)).withOpacity(0.4)
              : Colors.white.withOpacity(0.12),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: iconColor ?? Colors.white),
          const SizedBox(height: 4),
          Text(
            title,
            style: const TextStyle(fontSize: 9.5, color: Color(0xFFCBD5E1), fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 10.5, color: Colors.white, fontWeight: FontWeight.w900),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildRiderActiveOrdersTab() {
    final hasAnyActive = _riderActiveTrips.isNotEmpty || _riderActiveStoreOrders.isNotEmpty;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (_riderActiveTrips.isNotEmpty) ...[
          ..._riderActiveTrips.map((trip) => Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: _buildRiderActiveTripCard(targetTrip: trip),
              )),
        ],

        if (_riderActiveStoreOrders.isNotEmpty) ...[
          ..._riderActiveStoreOrders.map((so) => Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: _buildRiderActiveStoreOrderCard(so),
              )),
        ],

        if (!_isRiderOnline && !hasAnyActive)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              children: [
                const Icon(Icons.power_off_rounded, color: Colors.redAccent, size: 36),
                const SizedBox(height: 10),
                const Text('You are currently OFFLINE',
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: Color(0xFF0F172A))),
                const SizedBox(height: 4),
                const Text(
                  'Toggle the Duty switch in the header card above to go ONLINE and receive live orders.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF76C457),
                    foregroundColor: const Color(0xFF0F172A),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                    shadowColor: const Color(0xFF76C457).withOpacity(0.45),
                  ),
                  icon: const Icon(Icons.power_settings_new_rounded, size: 16),
                  label: const Text('Go Online Now', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                  onPressed: () => _toggleRiderOnline(true),
                ),
              ],
            ),
          )
        else if (_isRiderOnline) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Order Pool (ZIPPO)',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: Color(0xFF0F172A)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFE5F6DE),
                  borderRadius: BorderRadius.circular(9999),
                ),
                child: Text(
                  '${_riderPoolOrders.length + _riderStorePoolOrders.length} Open',
                  style: const TextStyle(color: Color(0xFF3A642B), fontWeight: FontWeight.w900, fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_riderPoolOrders.isEmpty && _riderStorePoolOrders.isEmpty && !hasAnyActive)
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: const [
                  Icon(Icons.inbox_outlined, size: 40, color: Color(0xFF94A3B8)),
                  SizedBox(height: 10),
                  Text('No orders in pool right now',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF334155))),
                  SizedBox(height: 4),
                  Text('Keep duty ONLINE. New customer requests will appear here instantly.',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                ],
              ),
            )
          else ...[
            ..._riderStorePoolOrders.map((so) => _buildRiderStorePoolCard(so)),
            ..._riderPoolOrders.map((order) => _buildRiderPoolOrderCard(order)),
          ],
        ],
      ],
    );
  }

  Widget _buildRiderStorePoolCard(Map<String, dynamic> so) {
    final items = (so['items'] as List?) ?? [];
    final itemsText = items.map((i) => _formatStoreItemLabel(i, stripTamil: true)).join(', ');
    final grandTotal = so['pricing']?['grandTotal'] ?? 0;
    final shopAmt = so['pricing']?['shopItemsTotal'] ?? so['pricing']?['itemsTotal'] ?? 0;
    final paymentMethod = so['paymentMethod']?.toString() ?? 'Cash on Delivery';
    final isUpi = paymentMethod.toUpperCase().contains('UPI');
    final shopName = _stripTamil(so['shopName']?.toString() ?? 'Partner Shop');
    final dropAddr = _stripTamil(so['customer']?['address']?.toString() ?? 'Melapalayam');
    final createdAt = DateTime.tryParse(so['createdAt']?.toString() ?? '');

    return InkWell(
      onTap: () => _showStoreOrderFullDetailsSheet(so),
      borderRadius: BorderRadius.circular(24),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 10, offset: const Offset(0, 3)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(9999),
                  ),
                  child: Text(
                    '#${so['orderNumber']}',
                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFF1D4ED8)),
                  ),
                ),
                Text(
                  isUpi ? 'Shop: ₹$shopAmt • UPI PAID' : 'Shop: ₹$shopAmt • Collect: ₹$grandTotal',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: Color(0xFF3A642B)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(Icons.shopping_bag_outlined, size: 13, color: Color(0xFF64748B)),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    'Buy For Me ($shopName)',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF0284C7)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (createdAt != null)
                  Text(
                    _formatFullDateTime(createdAt),
                    style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8), fontWeight: FontWeight.w600),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              itemsText,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: Color(0xFF0F172A)),
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.trip_origin_rounded, size: 12, color: Color(0xFF0284C7)),
                const SizedBox(width: 5),
                Expanded(
                  child: Text('From: $shopName',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.location_on_rounded, size: 12, color: Color(0xFF76C457)),
                const SizedBox(width: 5),
                Expanded(
                  child: Text('To: $dropAddr',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: const [
                Text(
                  'Tap card for full order checklist & details ▼',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF0284C7)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF76C457),
                  foregroundColor: const Color(0xFF0F172A),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                ),
                icon: const Icon(Icons.lock_open_rounded, size: 15),
                label: const Text('Accept & Pick Order', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                onPressed: () async {
                  if (_loggedInRider == null) return;
                  final res = await _apiService.claimStoreOrder(
                    so['_id'].toString(),
                    _loggedInRider!.id,
                    riderName: _loggedInRider!.name,
                    riderPhone: _loggedInRider!.phone,
                  );
                  if (!mounted) return;
                  if (res['success'] == true) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('✅ Order accepted! Customer & Shop notified.'),
                        backgroundColor: Color(0xFF16A34A),
                      ),
                    );
                    _fetchRiderPool();
                _syncRiderCompletedTrips();
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('⚠️ ${res['message']}'), backgroundColor: Colors.redAccent),
                    );
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRiderActiveStoreOrderCard(Map<String, dynamic> so) {
    final status = so['status']?.toString() ?? 'ASSIGNED';
    final isPicked = status == 'PICKED_UP';
    final pickupPin = so['shopPickupPin']?.toString() ?? '----';
    final custPhone = so['customer']?['phone']?.toString() ?? '';
    final grandTotal = so['pricing']?['grandTotal'] ?? 0;
    final shopAmt = so['pricing']?['shopItemsTotal'] ?? so['pricing']?['itemsTotal'] ?? 0;
    final paymentMethod = so['paymentMethod']?.toString() ?? 'Cash on Delivery';
    final isUpi = paymentMethod.toUpperCase().contains('UPI');
    final shopName = _stripTamil(so['shopName']?.toString() ?? 'Partner Shop');
    final custAddr = _stripTamil(so['customer']?['address']?.toString() ?? '');
    final items = (so['items'] as List?) ?? [];

    return InkWell(
      onTap: () => _showStoreOrderFullDetailsSheet(so),
      borderRadius: BorderRadius.circular(24),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xFF76C457), width: 1.5),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF76C457).withOpacity(0.12),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Row
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isPicked ? 'PICKED UP • OUT FOR DELIVERY' : 'PICKED ORDER IN PROGRESS',
                      style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFF3A642B)),
                    ),
                    const SizedBox(height: 2),
                    Text('#${so['orderNumber']}',
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: Color(0xFF0F172A))),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE5F6DE),
                    borderRadius: BorderRadius.circular(9999),
                  ),
                  child: Text(
                    isUpi ? 'Shop: ₹$shopAmt • UPI ✓' : 'Shop: ₹$shopAmt • Collect: ₹$grandTotal',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF3A642B)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Items Details Checklist (Pick & Deliver style)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.checklist_rounded, size: 15, color: Color(0xFF475569)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Buy For Me ($shopName)',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF334155)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ...items.map((item) {
                    final itemName = _stripTamil(item['name']?.toString() ?? '');
                    final qty = item['qty'] ?? 1;
                    final userItemTotal = item['total'] ?? ((item['price'] ?? 0) * qty);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(
                        children: [
                          const Icon(Icons.check_circle, size: 13, color: Color(0xFF76C457)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text('${qty}x $itemName',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                          ),
                          Text('₹$userItemTotal',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF334155))),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Pick & Deliver Style Pickup & Delivery Address Card with Direction Icon
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.trip_origin_rounded, color: Color(0xFF0284C7), size: 15),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('PICKUP / SHOP SPOT',
                                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF0284C7))),
                            Text(shopName,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Divider(color: Color(0xFFF1F5F9), height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.location_on_rounded, color: Color(0xFF76C457), size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('DELIVERY DESTINATION',
                                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF3A642B))),
                            Text(
                              custAddr,
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          minimumSize: const Size(0, 30),
                        ),
                        icon: const Icon(Icons.turn_right_rounded, size: 13),
                        label: const Text('Maps', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                        onPressed: () => _launchGoogleMapsForStoreOrder(so),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Call Customer Box (Pick & Deliver style)
            if (custPhone.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFBFDBFE)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: const [
                        Icon(Icons.phone_in_talk_rounded, color: Color(0xFF2563EB), size: 16),
                        SizedBox(width: 6),
                        Text(
                          'Call Customer to Confirm Order',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF1E40AF)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Call before picking up product to confirm item availability, price, or ask any enquiry.',
                      style: TextStyle(fontSize: 10, color: Color(0xFF475569)),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                        icon: const Icon(Icons.call_rounded, size: 15),
                        label: Text('Call Customer ($custPhone)', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                        onPressed: () => launchUrl(Uri.parse('tel:$custPhone')),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],

            if (!isPicked && (so['shopId']?.toString() ?? '').startsWith('common-'))
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFF59E0B),
                    foregroundColor: const Color(0xFF0F172A),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: const Icon(Icons.shopping_bag_rounded, size: 16),
                  label: const Text('Mark Item Picked (Any Shop) →', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                  onPressed: () async {
                    final res = await _apiService.markStoreOrderPickedByRider(so['_id'].toString());
                    if (!mounted) return;
                    if (res['success'] == true) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('📦 Item Picked! Proceed to Customer Delivery.'), backgroundColor: Color(0xFF16A34A)),
                      );
                      _fetchRiderPool();
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('⚠️ ${res['message']}'), backgroundColor: Colors.redAccent),
                      );
                    }
                  },
                ),
              )
            else if (!isPicked)
              Column(
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFF59E0B)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Show Shop Pickup PIN:', style: TextStyle(fontSize: 12, color: Color(0xFF92400E), fontWeight: FontWeight.w800)),
                        Text(pickupPin, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFF6B926A), letterSpacing: 3)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFB45309),
                        side: const BorderSide(color: Color(0xFFF59E0B)),
                        backgroundColor: const Color(0xFFFFFBEB),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      icon: const Icon(Icons.fast_forward_rounded, size: 16),
                      label: const Text('Bypass Shop PIN & Mark Picked →', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                      onPressed: () async {
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (dlgCtx) => AlertDialog(
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                            title: const Text(
                              'Bypass Shop Pickup PIN?',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                            ),
                            content: Text(
                              'Confirm you have already collected all items from $shopName and the shop could not verify PIN ($pickupPin).',
                              style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dlgCtx, false),
                                child: const Text('Cancel'),
                              ),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFF59E0B),
                                  foregroundColor: const Color(0xFF0F172A),
                                ),
                                onPressed: () => Navigator.pop(dlgCtx, true),
                                child: const Text('Confirm & Pick', style: TextStyle(fontWeight: FontWeight.w900)),
                              ),
                            ],
                          ),
                        );
                        if (confirmed != true || !mounted) return;
                        final res = await _apiService.markStoreOrderPickedByRider(so['_id'].toString());
                        if (!mounted) return;
                        if (res['success'] == true) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('📦 PIN Bypassed • Item Picked! Proceed to Customer Delivery.'), backgroundColor: Color(0xFF16A34A)),
                          );
                          _fetchRiderPool();
                        } else {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('⚠️ ${res['message']}'), backgroundColor: Colors.redAccent),
                          );
                        }
                      },
                    ),
                  ),
                ],
              )
            else
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF22C55E),
                    foregroundColor: const Color(0xFF0F172A),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: const Icon(Icons.check_circle_rounded, size: 16),
                  label: const Text('Complete Delivery (Enter Customer PIN)', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                  onPressed: () => _openCompleteStoreOrderDialog(so['_id'].toString()),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _showStoreOrderFullDetailsSheet(Map<String, dynamic> so) {
    final items = (so['items'] as List?) ?? [];
    final pricing = (so['pricing'] as Map<String, dynamic>?) ?? {};
    final cust = (so['customer'] as Map<String, dynamic>?) ?? {};
    final custPhone = cust['phone']?.toString() ?? '';
    final shopName = _stripTamil(so['shopName']?.toString() ?? 'Partner Shop');
    final addr = _stripTamil(cust['address']?.toString() ?? 'Melapalayam');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.82),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(999)),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Order #${so['orderNumber']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: const Color(0xFFFEFCE8), borderRadius: BorderRadius.circular(10)),
                    child: Text(so['status']?.toString() ?? 'PLACED', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF6B926A))),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text('Shop: $shopName', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF334155))),
              Text('Payment: ${so['paymentMethod'] ?? 'Cash on Delivery'}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF6B926A))),
              const Divider(height: 20),
              const Text('CUSTOMER DETAILS', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: Color(0xFF64748B))),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${cust['name'] ?? 'Customer'} ($custPhone)', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                        const SizedBox(height: 2),
                        Text(addr, style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                      ],
                    ),
                  ),
                  if (custPhone.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.call_rounded, color: Color(0xFF16A34A)),
                      onPressed: () => launchUrl(Uri.parse('tel:$custPhone')),
                    ),
                  IconButton(
                    icon: const Icon(Icons.directions_rounded, color: Color(0xFF2563EB)),
                    tooltip: 'Open Directions',
                    onPressed: () => _launchGoogleMapsForStoreOrder(so),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (custPhone.isNotEmpty) ...[
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                        icon: const Icon(Icons.call_rounded, size: 14),
                        label: const Text('Call Customer', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                        onPressed: () => launchUrl(Uri.parse('tel:$custPhone')),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F172A),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                      icon: const Icon(Icons.turn_right_rounded, size: 14),
                      label: const Text('Direction (Maps)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                      onPressed: () => _launchGoogleMapsForStoreOrder(so),
                    ),
                  ),
                ],
              ),
              const Divider(height: 20),
              const Text('ORDER ITEMS', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: Color(0xFF64748B))),
              const SizedBox(height: 6),
              ...items.map((i) {
                final itemLabel = _formatStoreItemLabel(i, stripTamil: true);
                final qty = i['qty'] ?? 1;
                final userItemTotal = i['total'] ?? ((i['price'] ?? 0) * qty);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(child: Text(itemLabel, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)))),
                      Text('₹$userItemTotal', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                    ],
                  ),
                );
              }),
              const Divider(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Shop Amount (Shop Price)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF475569))),
                  Text('₹${pricing['shopItemsTotal'] ?? pricing['itemsTotal'] ?? 0}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Collect from User', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
                  Text('₹${pricing['grandTotal'] ?? 0}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF6B926A))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openCompleteStoreOrderDialog(String orderId) {
    final pinCtrl = TextEditingController();
    String? selectedPayment; // Must be explicitly chosen by rider: 'Cash' or 'UPI'
    String? paymentError;

    showDialog(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (dlgCtx, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Complete Delivery & Payment', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '1. Select Payment Method Collected *',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
              ),
              const SizedBox(height: 8),
              Row(
                children: ['Cash', 'UPI'].map((mode) {
                  final isSel = selectedPayment == mode;
                  return Expanded(
                    child: GestureDetector(
                      onTap: () => setDlgState(() {
                        selectedPayment = mode;
                        paymentError = null;
                      }),
                      child: Container(
                        margin: EdgeInsets.only(right: mode == 'Cash' ? 8 : 0),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(
                          color: isSel ? const Color(0xFF16A34A) : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSel
                                ? const Color(0xFF6B926A)
                                : (paymentError != null ? Colors.redAccent : const Color(0xFFCBD5E1)),
                            width: isSel ? 1.8 : 1.2,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              mode == 'Cash' ? Icons.payments_outlined : Icons.qr_code_2_rounded,
                              size: 16,
                              color: isSel ? Colors.white : const Color(0xFF334155),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              mode,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                                color: isSel ? Colors.white : const Color(0xFF0F172A),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              if (paymentError != null) ...[
                const SizedBox(height: 6),
                Text(paymentError!, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFDC2626))),
              ],
              const SizedBox(height: 14),
              const Text(
                '2. Customer 4-Digit Delivery PIN',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: pinCtrl,
                keyboardType: TextInputType.number,
                maxLength: 4,
                decoration: const InputDecoration(hintText: '4-digit PIN from customer', counterText: ''),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dlgCtx), child: const Text('Cancel')),
            TextButton(
              onPressed: () async {
                if (selectedPayment == null) {
                  setDlgState(() => paymentError = 'Please select Cash or UPI before completing delivery.');
                  return;
                }
                final res = await _apiService.completeStoreOrder(
                  orderId,
                  bypass: true,
                  paymentMethod: selectedPayment,
                  riderId: _loggedInRider?.id,
                );
                if (!mounted) return;
                if (res['success'] == true) {
                  Navigator.pop(dlgCtx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('✅ Delivered ($selectedPayment)!'), backgroundColor: const Color(0xFF16A34A)),
                  );
                  _fetchRiderPool();
                  _syncRiderCompletedTrips();
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('⚠️ ${res['message']}'), backgroundColor: Colors.redAccent),
                  );
                }
              },
              child: const Text('Bypass PIN', style: TextStyle(color: Color(0xFF6B926A), fontWeight: FontWeight.w800)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF16A34A), foregroundColor: Colors.white),
              onPressed: () async {
                if (selectedPayment == null) {
                  setDlgState(() => paymentError = 'Please select Cash or UPI before completing delivery.');
                  return;
                }
                final res = await _apiService.completeStoreOrder(
                  orderId,
                  deliveryPin: pinCtrl.text.trim(),
                  paymentMethod: selectedPayment,
                  riderId: _loggedInRider?.id,
                );
                if (!mounted) return;
                if (res['success'] == true) {
                  Navigator.pop(dlgCtx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('✅ Store order delivered ($selectedPayment)!'), backgroundColor: const Color(0xFF16A34A)),
                  );
                  _fetchRiderPool();
                  _syncRiderCompletedTrips();
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('⚠️ ${res['message']}'), backgroundColor: Colors.redAccent),
                  );
                }
              },
              child: const Text('Verify & Deliver'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRiderPoolOrderCard(OrderModel order) {
    final isBuy = order.orderType == 'BUY_FOR_ME';
    final itemsSummary = order.itemsList.isNotEmpty ? order.itemsList.join(', ') : order.category;

    return InkWell(
      onTap: () => _showOrderFullDetailsModal(order: order),
      borderRadius: BorderRadius.circular(24),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: order.isUrgent ? const Color(0xFFF59E0B) : const Color(0xFFE2E8F0),
            width: order.isUrgent ? 1.5 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(9999),
                      ),
                      child: Text(
                        '#${order.orderNumber}',
                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFF1D4ED8)),
                      ),
                    ),
                    if (order.isUrgent) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(9999),
                        ),
                        child: const Text('⚡ URGENT',
                            style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFF92400E))),
                      ),
                    ],
                  ],
                ),
                Text(
                  'Fee: ₹${order.fare}',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF3A642B)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // Category & Placed time
            Row(
              children: [
                Icon(
                  isBuy ? Icons.shopping_bag_outlined : Icons.inventory_2_outlined,
                  size: 13,
                  color: const Color(0xFF64748B),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    isBuy
                        ? 'Buy For Me (${(order.shopName != null && order.shopName!.isNotEmpty) ? order.shopName : order.category})'
                        : 'Pick and Deliver (${order.category})',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF0284C7)),
                  ),
                ),
                Text(
                  _formatFullDateTime(order.createdAt),
                  style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8), fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              itemsSummary,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: Color(0xFF0F172A)),
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.trip_origin_rounded, size: 12, color: Color(0xFF0284C7)),
                const SizedBox(width: 5),
                Expanded(
                  child: Text('From: ${order.pickupAddress}',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.location_on_rounded, size: 12, color: Color(0xFF76C457)),
                const SizedBox(width: 5),
                Expanded(
                  child: Text('To: ${order.dropAddress}',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: const [
                Text(
                  'Tap card for full order checklist & details ▼',
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF0284C7)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF76C457),
                  foregroundColor: const Color(0xFF0F172A),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shadowColor: const Color(0xFF76C457).withOpacity(0.45),
                ),
                icon: const Icon(Icons.lock_open_rounded, size: 15),
                label: const Text('Accept & Pick Order', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                onPressed: () => _atomicClaimOrder(order),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRiderActiveTripCard({OrderModel? targetTrip}) {
    final trip = targetTrip ?? _riderActiveTrip!;
    final isAssigned = trip.status == 'RIDER_ASSIGNED';
    final isPurchased = trip.status == 'ITEM_PURCHASED';
    final isOnWay = trip.status == 'ON_THE_WAY';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFF76C457), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF76C457).withOpacity(0.12),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('PICKED ORDER IN PROGRESS',
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFF3A642B))),
                  const SizedBox(height: 2),
                  Text('#${trip.orderNumber}',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: Color(0xFF0F172A))),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFE5F6DE),
                  borderRadius: BorderRadius.circular(9999),
                ),
                child: Text(
                  'Fee: ₹${trip.fare}',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: Color(0xFF3A642B)),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Items Details Checklist
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.checklist_rounded, size: 15, color: Color(0xFF475569)),
                    const SizedBox(width: 6),
                    Text(
                      trip.orderType == 'PICKUP_DROP'
                          ? 'Package (${trip.category})'
                          : 'Buy For Me (${trip.shopName ?? "Market"})',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF334155)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ...trip.itemsList.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.check_circle, size: 13, color: Color(0xFF76C457)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(item,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Pickup & Drop Landmark Cards
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.trip_origin_rounded, color: Color(0xFF0284C7), size: 15),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('PICKUP / SHOP SPOT',
                              style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF0284C7))),
                          Text(trip.pickupAddress,
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF1E293B))),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(color: Color(0xFFF1F5F9), height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.location_on_rounded, color: Color(0xFF76C457), size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('DELIVERY DESTINATION',
                              style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF3A642B))),
                          Text(trip.dropAddress,
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF1E293B))),
                        ],
                      ),
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        minimumSize: const Size(0, 30),
                      ),
                      icon: const Icon(Icons.turn_right_rounded, size: 12),
                      label: const Text('Maps', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                      onPressed: () => _launchGoogleMaps(trip.dropAddress),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Direct Call to Confirm Box (Before Picking / For Inquiry)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFBFDBFE)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.phone_in_talk_rounded, color: Color(0xFF2563EB), size: 16),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'Call Customer to Confirm Order',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF1E40AF)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                const Text(
                  'Call before picking up product to confirm item availability, price, or ask any enquiry.',
                  style: TextStyle(fontSize: 10, color: Color(0xFF475569)),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    icon: const Icon(Icons.phone, size: 14),
                    label: Text(
                      'Call Customer (${trip.customerPhone})',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5),
                    ),
                    onPressed: () => launchUrl(Uri.parse('tel:${trip.customerPhone}')),
                  ),
                ),
                if (trip.pickupPhone != null && trip.pickupPhone != trip.customerPhone) ...[
                  const SizedBox(height: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF2563EB),
                      side: const BorderSide(color: Color(0xFF93C5FD)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                    ),
                    icon: const Icon(Icons.phone, size: 12),
                    label: Text('Call Pickup Contact (${trip.pickupPhone})',
                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                    onPressed: () => launchUrl(Uri.parse('tel:${trip.pickupPhone}')),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Milestone Progression Actions
          if (isAssigned)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFF59E0B),
                  foregroundColor: const Color(0xFF0F172A),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                icon: const Icon(Icons.shopping_bag_outlined, size: 16),
                label: const Text('Mark Item Purchased / Picked', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                onPressed: () => _riderUpdateMilestone('ITEM_PURCHASED', targetTrip: trip),
              ),
            ),

          if (isPurchased)
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF76C457),
                  foregroundColor: const Color(0xFF0F172A),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shadowColor: const Color(0xFF76C457).withOpacity(0.45),
                ),
                icon: const Icon(Icons.two_wheeler_rounded, size: 16),
                label: const Text('Heading to Customer Door', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                onPressed: () => _riderUpdateMilestone('ON_THE_WAY', targetTrip: trip),
              ),
            ),

          if (isOnWay) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFCBD5E1)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Step 1: Enter Customer 4-Digit Delivery PIN',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF1E293B)),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _riderOtpCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 4,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, letterSpacing: 8),
                    decoration: _cleanInputDecoration('----').copyWith(counterText: ''),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Step 2: Select Payment Method Collected:',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF1E293B)),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _closingPaymentMode = 'Cash'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: _closingPaymentMode == 'Cash' ? const Color(0xFF76C457) : Colors.white,
                              borderRadius: BorderRadius.circular(9999),
                              border: Border.all(
                                color: _closingPaymentMode == 'Cash' ? const Color(0xFF76C457) : const Color(0xFFCBD5E1),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '💵 Cash Handover',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: _closingPaymentMode == 'Cash' ? const Color(0xFF0F172A) : const Color(0xFF334155),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() => _closingPaymentMode = 'UPI'),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: _closingPaymentMode == 'UPI' ? const Color(0xFF2563EB) : Colors.white,
                              borderRadius: BorderRadius.circular(9999),
                              border: Border.all(
                                color: _closingPaymentMode == 'UPI' ? const Color(0xFF2563EB) : const Color(0xFFCBD5E1),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '📱 UPI Received',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: _closingPaymentMode == 'UPI' ? Colors.white : const Color(0xFF334155),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF76C457),
                        foregroundColor: const Color(0xFF0F172A),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shadowColor: const Color(0xFF76C457).withOpacity(0.45),
                      ),
                      icon: const Icon(Icons.verified, size: 16),
                      label: const Text(
                        'Verify PIN & Close Order',
                        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5),
                      ),
                      onPressed: () => _riderVerifyPin(isBypass: false, targetTrip: trip),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Center(
                    child: TextButton(
                      onPressed: () => _riderVerifyPin(isBypass: true, targetTrip: trip),
                      child: const Text(
                        'Customer phone unavailable? Emergency Bypass PIN',
                        style: TextStyle(fontSize: 10, color: Color(0xFF64748B), decoration: TextDecoration.underline),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Center(
                    child: TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
                      icon: const Icon(Icons.cancel_outlined, size: 14),
                      label: const Text(
                        'Issue with order? Cancel & Move to Completed',
                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold),
                      ),
                      onPressed: () => _showRiderCancelTripDialog(),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRiderCompletedOrdersTab() {
    if (_riderCompletedTrips.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: const [
              Icon(Icons.history_toggle_off_rounded, size: 48, color: Color(0xFF94A3B8)),
              SizedBox(height: 12),
              Text(
                'No completed orders yet',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF334155)),
              ),
              SizedBox(height: 4),
              Text(
                'Claim and complete orders from the pool to view your daily delivery summary here.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
              ),
            ],
          ),
        ),
      );
    }

    final grouped = _groupTripsByDate(_riderCompletedTrips);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        for (final entry in grouped.entries) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.calendar_today_rounded, size: 13, color: Color(0xFF64748B)),
                const SizedBox(width: 6),
                Text(
                  entry.key,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: Color(0xFF475569),
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(child: Divider(color: const Color(0xFFCBD5E1).withOpacity(0.5))),
              ],
            ),
          ),
          ...entry.value.map(
            (trip) => InkWell(
              onTap: () {
                if (trip['isStoreOrder'] == true && trip['rawStoreOrder'] is Map) {
                  _showStoreOrderFullDetailsSheet(Map<String, dynamic>.from(trip['rawStoreOrder'] as Map));
                } else {
                  _showOrderFullDetailsModal(trip: trip);
                }
              },
              borderRadius: BorderRadius.circular(24),
              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.03),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Text(
                              '#${trip['orderNumber']}',
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: Color(0xFF0F172A)),
                            ),
                            const SizedBox(width: 8),
                            Builder(
                              builder: (ctx) {
                                final status = (trip['status'] ?? 'DELIVERED').toString().toUpperCase();
                                final isCancelled = status == 'CANCELLED' || trip['isCancelled'] == true;
                                final isPending = status == 'PENDING' || status == 'ON_THE_WAY' || status == 'RIDER_ASSIGNED';

                                final badgeColor = isCancelled
                                    ? const Color(0xFFFEE2E2)
                                    : isPending
                                        ? const Color(0xFFFEF3C7)
                                        : const Color(0xFFE5F6DE);
                                final badgeTextColor = isCancelled
                                    ? const Color(0xFFDC2626)
                                    : isPending
                                        ? const Color(0xFFD97706)
                                        : const Color(0xFF3A642B);
                                final badgeText = isCancelled
                                    ? '❌ CANCELLED'
                                    : isPending
                                        ? '⏳ PENDING'
                                        : '✅ DELIVERED';

                                return Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: badgeColor,
                                    borderRadius: BorderRadius.circular(9999),
                                  ),
                                  child: Text(
                                    badgeText,
                                    style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.bold, color: badgeTextColor),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                        Builder(
                          builder: (ctx) {
                            final status = (trip['status'] ?? 'DELIVERED').toString().toUpperCase();
                            final isCancelled = status == 'CANCELLED' || trip['isCancelled'] == true;

                            return Text(
                              isCancelled ? '₹0 (Cancelled)' : '+₹${trip['fare']}',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w900,
                                color: isCancelled ? const Color(0xFFDC2626) : const Color(0xFF3A642B),
                                decoration: isCancelled ? TextDecoration.lineThrough : null,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          (trip['orderType'] == 'BUY_FOR_ME' || (trip['shopName'] != null && trip['shopName'].toString().isNotEmpty))
                              ? Icons.shopping_bag_outlined
                              : Icons.inventory_2_outlined,
                          size: 13,
                          color: const Color(0xFF0284C7),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            (trip['orderType'] == 'BUY_FOR_ME' || (trip['shopName'] != null && trip['shopName'].toString().isNotEmpty))
                                ? 'Buy For Me (${(trip['shopName'] != null && trip['shopName'].toString().isNotEmpty) ? trip['shopName'] : (trip['category'] ?? 'Market')})'
                                : 'Pick and Deliver (${trip['category'] ?? 'Custom'})',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11, color: Color(0xFF0284C7)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Delivered: ${trip['items'] ?? (trip['itemsList'] is List ? (trip['itemsList'] as List).join(", ") : 'Market Order')}',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: Color(0xFF1E293B)),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(Icons.location_on_outlined, size: 12, color: Color(0xFF64748B)),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Drop: ${trip['drop'] ?? trip['dropAddress'] ?? 'Melapalayam'}',
                            style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _formatFullDateTime(trip['completedAt'] ?? trip['createdAt']),
                          style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                        ),
                        Builder(
                          builder: (ctx) {
                            final status = (trip['status'] ?? 'DELIVERED').toString().toUpperCase();
                            final isCancelled = status == 'CANCELLED' || trip['isCancelled'] == true;
                            final isPending = status == 'PENDING' || status == 'ON_THE_WAY' || status == 'RIDER_ASSIGNED';

                            if (isCancelled) {
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF2F2),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: const Color(0xFFFECACA)),
                                ),
                                child: Text(
                                  trip['reason'] != null ? '⚠️ ${trip['reason']}' : '⚠️ Order Cancelled',
                                  style: const TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFFDC2626),
                                  ),
                                ),
                              );
                            }

                            if (isPending) {
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: const Color(0xFFFDE68A)),
                                ),
                                child: const Text(
                                  '⏳ In Progress',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFFD97706),
                                  ),
                                ),
                              );
                            }

                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: trip['paymentMode'] == 'UPI'
                                    ? const Color(0xFFEFF6FF)
                                    : const Color(0xFFFEF3C7),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: trip['paymentMode'] == 'UPI'
                                      ? const Color(0xFFBFDBFE)
                                      : const Color(0xFFFDE68A),
                                ),
                              ),
                              child: Text(
                                trip['paymentMode'] == 'UPI' ? '📱 UPI Received' : '💵 Cash Handover',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                  color: trip['paymentMode'] == 'UPI'
                                      ? const Color(0xFF1D4ED8)
                                      : const Color(0xFFB45309),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: const [
                        Text(
                          'Tap to view complete delivery details ▼',
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF0284C7)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  // ----------------------------------------------------
  // 5. VIEW C: STATE INSPECTOR & PRIVACY AUDITOR
  // ----------------------------------------------------
  Widget _buildStateInspectorView() {
    final storageDump = {
      'mpm_guest_phone': _primaryPhoneCtrl.text.trim(),
      'mpm_active_order_id': _activeOrder?.orderNumber ?? 'None',
      'privacy_rule': 'No other user orders stored or queryable by this device',
    };

    final orderJson = _activeOrder != null
        ? {
            'orderId': '#${_activeOrder!.orderNumber}',
            'status': _activeOrder!.status,
            'customerPhone': _activeOrder!.customerPhone,
            'fare': '₹${_activeOrder!.fare}',
            'deliveryPin': _activeOrder!.deliveryPin,
            'pickup': _activeOrder!.pickupAddress,
            'drop': _activeOrder!.dropAddress,
            'riderAssigned': _activeOrder!.riderName ?? 'None',
          }
        : {'status': 'No active order document in memory'};

    final encoder = const JsonEncoder.withIndent('  ');

    return Container(
      color: const Color(0xFF0F172A), // slate-900
      padding: const EdgeInsets.all(16),
      child: ListView(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: const [
              Row(
                children: [
                  Icon(Icons.terminal_rounded, color: Color(0xFF34D399), size: 16),
                  SizedBox(width: 6),
                  Text('LOCAL STATE & PRIVACY INSPECTOR',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 0.8)),
                ],
              ),
              Text('Free Tier M0 Audit', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 9.5)),
            ],
          ),
          const SizedBox(height: 12),

          // LocalStorage Card
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF020617),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF1E293B)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('📱 DEVICE LOCALSTORAGE (Guest Device):',
                    style: TextStyle(color: Color(0xFF34D399), fontWeight: FontWeight.bold, fontSize: 10)),
                const SizedBox(height: 6),
                Text(
                  encoder.convert(storageDump),
                  style: const TextStyle(fontFamily: 'monospace', color: Color(0xFFCBD5E1), fontSize: 10),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Privacy Card
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF020617),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF1E293B)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text('🔒 ISOLATION AUDIT (Why others cannot see this):',
                    style: TextStyle(color: Color(0xFF10B981), fontWeight: FontWeight.bold, fontSize: 10)),
                SizedBox(height: 6),
                Text(
                  'Orders are NOT listed via an open GET /orders endpoint. Each guest phone queries strictly by its locally held orderId. Riders query available pool behind authentication.',
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 10.5, height: 1.4),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Active Document Card
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF020617),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF1E293B)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('📦 ACTIVE ORDER RECORD (MongoDB Document):',
                    style: TextStyle(color: Color(0xFFF59E0B), fontWeight: FontWeight.bold, fontSize: 10)),
                const SizedBox(height: 6),
                Text(
                  encoder.convert(orderJson),
                  style: const TextStyle(fontFamily: 'monospace', color: Color(0xFFCBD5E1), fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _cleanInputDecoration(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFF059669))),
    );
  }
}


// ─────────────────────────────────────────────────────────────────────────────
// MODERN 270° ANIMATED CALL & ORDER BUTTON
// Features: Animated pulsing call icon with curved 270° circular outline & text
// ─────────────────────────────────────────────────────────────────────────────
class Modern270CallOrderButton extends StatefulWidget {
  final VoidCallback onTap;
  const Modern270CallOrderButton({Key? key, required this.onTap}) : super(key: key);

  @override
  State<Modern270CallOrderButton> createState() => _Modern270CallOrderButtonState();
}

class _Modern270CallOrderButtonState extends State<Modern270CallOrderButton>
    with SingleTickerProviderStateMixin {
  late AnimationController _animCtrl;
  late Animation<double> _scaleAnimation;
  late Animation<double> _glowAnimation;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1700),
    )..repeat(reverse: true);

    _scaleAnimation = Tween<double>(begin: 0.94, end: 1.05).animate(
      CurvedAnimation(parent: _animCtrl, curve: Curves.easeInOut),
    );

    _glowAnimation = Tween<double>(begin: 4.0, end: 12.0).animate(
      CurvedAnimation(parent: _animCtrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animCtrl,
      builder: (context, child) {
        return Transform.scale(
          scale: _scaleAnimation.value,
          child: GestureDetector(
            onTap: widget.onTap,
            child: SizedBox(
              width: 82,
              height: 82,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // 270° Circular Outline with Curved Text (Not horizontal or vertical)
                  CustomPaint(
                    size: const Size(82, 82),
                    painter: _Circle270TextOutlinePainter(
                      glowRadius: _glowAnimation.value,
                    ),
                  ),

                  // Center Modern Phone Icon Button with Gradient and Glow
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        colors: [Color(0xFF6B926A), Color(0xFF76C457)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF6B926A).withOpacity(0.45),
                          blurRadius: _glowAnimation.value,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.phone_in_talk_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Circle270TextOutlinePainter extends CustomPainter {
  final double glowRadius;

  _Circle270TextOutlinePainter({required this.glowRadius});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const radius = 35.0;

    // 270 degrees sweep angle in radians (1.5 * pi)
    // Starts at -135 degrees (-0.75 * pi) and sweeps 270 degrees to +135 degrees (+0.75 * pi)
    // Leaves bottom 90 degrees open!
    const startAngle = -math.pi * 0.75;
    const sweepAngle = math.pi * 1.5; // Exactly 270 degrees circular outline

    // 2. Draw Curved "★ CALL TO ORDER ★" Text along the 270° Circular Outline (green line removed)
    const text = '★ CALL TO ORDER ★';
    const textStyle = TextStyle(
      color: Color(0xFF0F172A),
      fontSize: 7.8,
      fontWeight: FontWeight.w900,
      letterSpacing: 0.5,
    );

    final angleStep = sweepAngle / (text.length + 1);

    for (int i = 0; i < text.length; i++) {
      final charAngle = startAngle + (i + 1) * angleStep;
      final x = center.dx + radius * math.cos(charAngle);
      final y = center.dy + radius * math.sin(charAngle);

      final textSpan = TextSpan(text: text[i], style: textStyle);
      final textPainter = TextPainter(
        text: textSpan,
        textDirection: TextDirection.ltr,
      )..layout();

      canvas.save();
      // Move to character position along the 270° circle
      canvas.translate(x, y);
      // Rotate upright along the circular curve tangent
      canvas.rotate(charAngle + math.pi / 2);
      textPainter.paint(
        canvas,
        Offset(-textPainter.width / 2, -textPainter.height / 2),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _Circle270TextOutlinePainter oldDelegate) {
    return oldDelegate.glowRadius != glowRadius;
  }
}

class _UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}

class _BlinkingLiveDot extends StatefulWidget {
  final bool isActive;
  final double size;

  const _BlinkingLiveDot({
    required this.isActive,
    this.size = 8,
  });

  @override
  State<_BlinkingLiveDot> createState() => _BlinkingLiveDotState();
}

class _BlinkingLiveDotState extends State<_BlinkingLiveDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _pulse;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _pulse = CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isActive) {
      return Container(
        width: widget.size,
        height: widget.size,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: Color(0xFF94A3B8),
        ),
      );
    }
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        final alpha = 0.45 + (_pulse.value * 0.55);
        return Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF22C55E).withValues(alpha: alpha),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF4ADE80).withValues(alpha: 0.75 * _pulse.value),
                blurRadius: 6 + (4 * _pulse.value),
                spreadRadius: 1.5 * _pulse.value,
              ),
            ],
          ),
        );
      },
    );
  }
}


class _ZigzagRibbonClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path();
    path.moveTo(0, 0);
    path.lineTo(size.width, 0);
    path.lineTo(size.width, size.height - 4);
    const toothWidth = 7.0;
    const toothHeight = 4.0;
    double x = size.width;
    bool goingUp = true;
    while (x > 0) {
      x = (x - toothWidth).clamp(0.0, size.width);
      path.lineTo(x, goingUp ? size.height : size.height - toothHeight);
      goingUp = !goingUp;
    }
    path.lineTo(0, 0);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}
