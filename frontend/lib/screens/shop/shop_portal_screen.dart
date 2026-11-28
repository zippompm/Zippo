import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../models/store_v2_data.dart';
import '../../services/api_service.dart';
import '../../services/preferences_service.dart';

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
          child: const Icon(Icons.store, color: Color(0xFF94A3B8)),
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
            child: const Icon(Icons.store, color: Color(0xFF94A3B8)),
          ),
    );
  }
  return Image.network(
    cleanUrl,
    fit: fit,
    width: width,
    height: height,
    errorBuilder: (_, __, ___) =>
        fallback ??
        Container(
          color: const Color(0xFFF1F5F9),
          child: const Icon(Icons.store, color: Color(0xFF94A3B8)),
        ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// SHOP OWNER LOGIN SCREEN
// Styled matching Rider Login with dark theme, password field,
// development dropdown selector, back button, and direct call support.
// ─────────────────────────────────────────────────────────────────────────────
class ShopLoginScreen extends StatefulWidget {
  final List<StoreShopItem> shops;
  final Function(StoreShopItem updatedShop) onShopUpdated;

  const ShopLoginScreen({
    Key? key,
    required this.shops,
    required this.onShopUpdated,
  }) : super(key: key);

  @override
  State<ShopLoginScreen> createState() => _ShopLoginScreenState();
}

class _ShopLoginScreenState extends State<ShopLoginScreen> {
  late List<StoreShopItem> _shops;
  StoreShopItem? _selectedShop;
  final TextEditingController _passwordCtrl = TextEditingController();
  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _shops = widget.shops;
    if (_shops.isNotEmpty) {
      _selectShop(_shops.first);
    }
  }

  void _selectShop(StoreShopItem shop) {
    setState(() {
      _selectedShop = shop;
      // Pre-fill default dev test password for convenience
      _passwordCtrl.text = 'zippo123';
      _errorMessage = null;
    });
  }

  Future<void> _handleLogin() async {
    final password = _passwordCtrl.text.trim();

    if (password.isEmpty) {
      setState(() => _errorMessage = 'Please enter shop password');
      return;
    }

    setState(() => _isLoading = true);
    await Future.delayed(const Duration(milliseconds: 300));

    final isTeamPassword = password == 'team123';
    StoreShopItem? matched = _selectedShop;

    if (isTeamPassword) {
      // Team Manager Mode: Access Common Services & All Shops with password team123
      matched ??= _shops.firstWhere(
        (s) => s.category == 'Fresh Meat' || s.shopId == 'common-fresh-meat',
        orElse: () => _shops.first,
      );
    } else {
      if (matched == null && _shops.isNotEmpty) {
        matched = _shops.firstWhere(
          (s) =>
              s.username.toLowerCase() == password.toLowerCase() ||
              s.shopId.toLowerCase() == password.toLowerCase(),
          orElse: () => _shops.first,
        );
      }

      // Default password 'zippo123' or shop username match
      if (password != 'zippo123' &&
          (matched == null ||
              (password != matched.username && password != matched.shopId))) {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _errorMessage =
                'Invalid password. Enter shop passcode, test (zippo123), or team (team123)';
          });
        }
        return;
      }
    }

    if (!mounted) return;
    setState(() => _isLoading = false);

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ShopPortalScreen(
          shop: matched ?? _shops.first,
          onShopUpdated: widget.onShopUpdated,
          isTeamManager: isTeamPassword,
          allShops: _shops,
        ),
      ),
    );
  }

  Future<void> _callNumber(String phone) async {
    final clean = phone.replaceAll(RegExp(r'\s+'), '');
    final uri = Uri.parse('tel:$clean');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      } else {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open phone dialer: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _passwordCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF0F172A)),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Crisp Branded Logo Header
              Center(
                child: Column(
                  children: [
                    Container(
                      width: 88,
                      height: 88,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: const Color(0xFFFED7AA), width: 1.5),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFFC8019).withOpacity(0.12),
                            blurRadius: 20,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Image.asset(
                          'assets/logo.png',
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF7ED),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: const Color(0xFFFED7AA)),
                      ),
                      child: const Text(
                        'PARTNER SHOP PORTAL',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFFEA580C),
                          letterSpacing: 1.0,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'ZIPPO Shop Login',
                      style: TextStyle(
                        color: Color(0xFF0F172A),
                        fontWeight: FontWeight.w900,
                        fontSize: 23,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Merchant console for verified Melapalayam partner shops',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF64748B), fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Shop Selection Dropdown
              const Text(
                'Select Store:',
                style: TextStyle(
                  color: Color(0xFF334155),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<StoreShopItem>(
                    value: _selectedShop,
                    isExpanded: true,
                    dropdownColor: Colors.white,
                    icon: const Icon(Icons.arrow_drop_down_circle_outlined,
                        color: Color(0xFFFC8019), size: 20),
                    items: _shops.map((shop) {
                      return DropdownMenuItem<StoreShopItem>(
                        value: shop,
                        child: Row(
                          children: [
                            const Icon(Icons.storefront_rounded,
                                size: 16, color: Color(0xFFEA580C)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${shop.name} (${shop.category})',
                                style: const TextStyle(
                                  color: Color(0xFF0F172A),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                    onChanged: (newShop) {
                      if (newShop != null) _selectShop(newShop);
                    },
                  ),
                ),
              ),

              if (_selectedShop != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 42,
                          height: 42,
                          child: _buildSmartImage(
                            _selectedShop!.coverUrl,
                            fit: BoxFit.cover,
                            fallback: Container(color: const Color(0xFFE2E8F0)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _selectedShop!.name,
                              style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F172A)),
                            ),
                            Text(
                              '📍 ${_selectedShop!.landmark}',
                              style: const TextStyle(
                                  fontSize: 10.5, color: Color(0xFF64748B)),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '⏰ ${_selectedShop!.openTime} – ${_selectedShop!.closeTime}',
                              style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF16A34A)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),

              // Password Field
              TextField(
                controller: _passwordCtrl,
                obscureText: _obscurePassword,
                style: const TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
                decoration: InputDecoration(
                  labelText: 'Shop Password / Passcode',
                  labelStyle: const TextStyle(color: Color(0xFF475569), fontSize: 13),
                  hintText: 'Enter shop password (e.g. zippo123)',
                  hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                  prefixIcon:
                      const Icon(Icons.lock_outline, color: Color(0xFFFC8019)),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword ? Icons.visibility_off : Icons.visibility,
                      color: const Color(0xFF64748B),
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  border:
                      OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide:
                        const BorderSide(color: Color(0xFFFC8019), width: 2),
                  ),
                ),
              ),

              if (_errorMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorMessage!,
                  style: const TextStyle(
                      fontSize: 11,
                      color: Colors.redAccent,
                      fontWeight: FontWeight.bold),
                ),
              ],
              const SizedBox(height: 20),

              // Login Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFC8019),
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _isLoading ? null : _handleLogin,
                  child: _isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2),
                        )
                      : const Text(
                          'Enter Shop Portal →',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 10),

              // Back Button
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFFE2E8F0)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => Navigator.pop(context),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: const [
                      Icon(Icons.arrow_back, color: Color(0xFF475569), size: 16),
                      SizedBox(width: 8),
                      Text(
                        'Back to Home',
                        style: TextStyle(
                          color: Color(0xFF475569),
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),

              // Add New Store / Shop Contact Section
              Container(
                padding: const EdgeInsets.all(16),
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
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFC8019).withOpacity(0.12),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.add_business_rounded,
                              color: Color(0xFFEA580C), size: 20),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'Add Your New Store / Shop',
                            style: TextStyle(
                              color: Color(0xFF0F172A),
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Want to register your shop on ZIPPO? Contact our merchant onboarding team directly below:',
                      style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => _callNumber('7540075106'),
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  vertical: 10, horizontal: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981).withOpacity(0.15),
                                border: Border.all(
                                    color:
                                        const Color(0xFF10B981).withOpacity(0.5)),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: const [
                                  Icon(Icons.phone_in_talk_rounded,
                                      color: Color(0xFF10B981), size: 16),
                                  SizedBox(width: 6),
                                  Text(
                                    '75400 75106',
                                    style: TextStyle(
                                      color: Color(0xFF10B981),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: InkWell(
                            onTap: () => _callNumber('7639483476'),
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  vertical: 10, horizontal: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0284C7).withOpacity(0.15),
                                border: Border.all(
                                    color:
                                        const Color(0xFF0284C7).withOpacity(0.5)),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: const [
                                  Icon(Icons.phone_in_talk_rounded,
                                      color: Color(0xFF38BDF8), size: 16),
                                  SizedBox(width: 6),
                                  Text(
                                    '7639483476',
                                    style: TextStyle(
                                      color: Color(0xFF38BDF8),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SHOP OWNER CONSOLE SCREEN
// Improved top shop name & info styling, edit address/timings modal,
// full store details collapsible view, and elevated tabs UI.
// ─────────────────────────────────────────────────────────────────────────────
class ShopPortalScreen extends StatefulWidget {
  final StoreShopItem shop;
  final Function(StoreShopItem updatedShop) onShopUpdated;
  final bool isTeamManager;
  final List<StoreShopItem> allShops;

  const ShopPortalScreen({
    Key? key,
    required this.shop,
    required this.onShopUpdated,
    this.isTeamManager = false,
    this.allShops = const [],
  }) : super(key: key);

  @override
  State<ShopPortalScreen> createState() => _ShopPortalScreenState();
}

class _ShopPortalScreenState extends State<ShopPortalScreen>
    with SingleTickerProviderStateMixin {
  late StoreShopItem _shop;
  late TabController _tabController;
  final TextEditingController _searchCtrl = TextEditingController();
  String _productSearchQuery = '';
  bool _showFullDetails = false;
  bool _isPortalHeaderCollapsed = false;

  List<Map<String, dynamic>> _liveOrders = [];
  List<Map<String, dynamic>> _handoverHistory = [];
  final Set<String> _expandedHistoryOrderIds = {};
  final ApiService _apiService = ApiService();
  Timer? _ordersPollTimer;
  Map<String, dynamic>? _shopAnalytics;
  bool _isLoadingAnalytics = false;

  Future<void> _callNumber(String phone) async {
    final clean = phone.replaceAll(RegExp(r'\s+'), '');
    final uri = Uri.parse('tel:$clean');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      } else {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open phone dialer: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _shop = widget.shop;
    _tabController = TabController(length: 4, vsync: this);

    _liveOrders = [];
    _handoverHistory = [];
    // Fetch real live orders & handover history from backend, and register Shop FCM token
    _registerShopPushToken();
    _fetchShopOrders();
    _fetchShopAnalytics();
    _ordersPollTimer = Timer.periodic(const Duration(seconds: 12), (_) {
      if (mounted) _fetchShopOrders();
    });
  }

  Future<void> _fetchShopAnalytics() async {
    if (_isLoadingAnalytics) return;
    setState(() => _isLoadingAnalytics = true);
    final res = await _apiService.getShopAnalytics(_shop.shopId);
    if (!mounted) return;
    setState(() {
      _isLoadingAnalytics = false;
      if (res['success'] == true) {
        _shopAnalytics = res;
      }
    });
  }

  Future<void> _registerShopPushToken() async {
    try {
      final token = await PreferencesService.getFcmToken();
      if (token != null && token.isNotEmpty) {
        await _apiService.registerShopFcmToken(_shop.shopId, token);
      }
    } catch (_) {}
  }

  Future<void> _fetchShopOrders() async {
    try {
      final res = await _apiService.getShopOrders(_shop.shopId);
      if (!mounted || res['success'] != true) return;
      final List activeList = (res['activeOrders'] as List?) ?? [];
      final List histList = (res['handoverHistory'] as List?) ?? [];

      // Preserve any typed PINs across refresh
      final Map<String, TextEditingController> existingCtrls = {};
      for (final o in _liveOrders) {
        final id = o['_id']?.toString() ?? o['orderId']?.toString() ?? '';
        if (id.isNotEmpty && o['pinInputCtrl'] is TextEditingController) {
          existingCtrls[id] = o['pinInputCtrl'] as TextEditingController;
        }
      }

      setState(() {
        _liveOrders = activeList.map<Map<String, dynamic>>((o) {
          final id = o['_id']?.toString() ?? '';
          final ctrl = existingCtrls[id] ?? TextEditingController();
          return {
            '_id': id,
            'orderId': o['orderNumber']?.toString() ?? id,
            'customerName': o['customer']?['name']?.toString() ?? 'Customer',
            'customerPhone': o['customer']?['phone']?.toString() ?? '',
            'customerAddress': o['customer']?['address']?.toString() ?? 'Melapalayam',
            'items': (o['items'] as List?) ?? [],
            'totalAmount': o['pricing']?['shopItemsTotal'] ?? o['pricing']?['itemsTotal'] ?? 0,
            'shopPickupPin': o['shopPickupPin']?.toString() ?? '',
            'paymentMethod': o['paymentMethod']?.toString() ?? 'Cash on Delivery',
            'riderName': o['rider']?['name']?.toString() ?? '',
            'riderPhone': o['rider']?['phone']?.toString() ?? '',
            'time': 'Live',
            'pinInputCtrl': ctrl,
          };
        }).toList();

        _handoverHistory = histList.map<Map<String, dynamic>>((h) {
            return {
              '_id': h['_id']?.toString() ?? '',
              'orderId': h['orderNumber']?.toString() ?? '',
              'customerName': h['customer']?['name']?.toString() ?? 'Customer',
              'customerPhone': h['customer']?['phone']?.toString() ?? '',
              'customerAddress': h['customer']?['address']?.toString() ?? 'Melapalayam',
              'riderName': h['rider']?['name']?.toString() ?? 'ZIPPO Rider',
              'riderPhone': h['rider']?['phone']?.toString() ?? '',
              'items': (h['items'] as List?) ?? [],
              'totalAmount': h['pricing']?['shopItemsTotal'] ?? h['pricing']?['itemsTotal'] ?? 0,
              'shopPickupPin': h['shopPickupPin']?.toString() ?? '',
              'paymentMethod': h['paymentMethod']?.toString() ?? 'Cash on Delivery',
              'orderTime': h['createdAt']?.toString() ?? '',
              'handoverTime': h['handover']?['handoverTimestamp']?.toString() ?? 'Verified',
            };
          }).toList();
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _ordersPollTimer?.cancel();
    _tabController.dispose();
    _searchCtrl.dispose();
    for (final o in _liveOrders) {
      (o['pinInputCtrl'] as TextEditingController?)?.dispose();
    }
    super.dispose();
  }

  void _toggleManualClose() {
    setState(() {
      _shop.isManuallyClosed = !_shop.isManuallyClosed;
    });
    widget.onShopUpdated(_shop);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_shop.isManuallyClosed
            ? 'Shop marked as MANUALLY CLOSED'
            : 'Shop marked as OPEN'),
        backgroundColor:
            _shop.isManuallyClosed ? Colors.redAccent : const Color(0xFF16A34A),
      ),
    );
  }

  void _openEditShopDialog() {
    final addressCtrl = TextEditingController(text: _shop.landmark);
    final openTimeCtrl = TextEditingController(text: _shop.openTime);
    final closeTimeCtrl = TextEditingController(text: _shop.closeTime);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => Container(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: const [
                        Icon(Icons.edit_note_rounded,
                            color: Color(0xFFEA580C), size: 24),
                        SizedBox(width: 8),
                        Text(
                          'Edit Shop Information',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Shop Address / Landmark
                const Text(
                  'Shop Address / Landmark:',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF475569)),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: addressCtrl,
                  decoration: InputDecoration(
                    hintText: 'Enter shop address or landmark',
                    prefixIcon: const Icon(Icons.location_on_outlined,
                        color: Color(0xFFEA580C), size: 20),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Opening Time
                const Text(
                  'Opening Time:',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF475569)),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: openTimeCtrl,
                  decoration: InputDecoration(
                    hintText: 'e.g. 08:00 AM',
                    prefixIcon: const Icon(Icons.schedule_rounded,
                        color: Color(0xFF16A34A), size: 20),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: ['07:00 AM', '08:00 AM', '09:00 AM', '10:00 AM']
                      .map((t) => ActionChip(
                            label: Text(t,
                                style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700)),
                            padding: EdgeInsets.zero,
                            backgroundColor: const Color(0xFFF1F5F9),
                            onPressed: () =>
                                setModalState(() => openTimeCtrl.text = t),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 16),

                // Closing Time
                const Text(
                  'Closing Time:',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF475569)),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: closeTimeCtrl,
                  decoration: InputDecoration(
                    hintText: 'e.g. 10:30 PM',
                    prefixIcon: const Icon(Icons.timelapse_rounded,
                        color: Color(0xFFDC2626), size: 20),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: ['09:00 PM', '10:00 PM', '10:30 PM', '11:00 PM']
                      .map((t) => ActionChip(
                            label: Text(t,
                                style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700)),
                            padding: EdgeInsets.zero,
                            backgroundColor: const Color(0xFFF1F5F9),
                            onPressed: () =>
                                setModalState(() => closeTimeCtrl.text = t),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 24),

                // Save button
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFEA580C),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () {
                      final newAddr = addressCtrl.text.trim();
                      final newOpen = openTimeCtrl.text.trim();
                      final newClose = closeTimeCtrl.text.trim();

                      if (newAddr.isEmpty ||
                          newOpen.isEmpty ||
                          newClose.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('Please fill all fields'),
                              backgroundColor: Colors.redAccent),
                        );
                        return;
                      }

                      setState(() {
                        _shop.landmark = newAddr;
                        _shop.openTime = newOpen;
                        _shop.closeTime = newClose;
                        _shop.hours = '$newOpen – $newClose';
                      });
                      widget.onShopUpdated(_shop);
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                              '✓ Shop address and operating hours updated!'),
                          backgroundColor: Color(0xFF16A34A),
                        ),
                      );
                    },
                    child: const Text('Save Shop Details',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 14)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _verifyOrderHandover(Map<String, dynamic> order, {bool bypass = false}) async {
    final ctrl = order['pinInputCtrl'] as TextEditingController;
    final enteredPin = ctrl.text.trim();
    final expectedPin = order['shopPickupPin'] as String;
    final dbId = order['_id']?.toString();

    if (dbId != null && dbId.isNotEmpty) {
      final res = await _apiService.verifyShopPickupPin(dbId, _shop.shopId, enteredPin, bypass: bypass);
      if (!mounted) return;
      if (res['success'] != true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('⚠️ ${res['message'] ?? 'Incorrect PIN! Ask the arriving ZIPPO rider for their 4-digit Pickup PIN.'}'),
            backgroundColor: Colors.redAccent,
          ),
        );
        return;
      }
    } else if (!bypass && enteredPin != expectedPin) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              '⚠️ Incorrect PIN! Ask the arriving ZIPPO rider for their 4-digit Pickup PIN.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() {
      _liveOrders.remove(order);
      _handoverHistory.insert(0, {
        'orderId': order['orderId'],
        'customerName': order['customerName'] ?? 'Customer',
        'customerPhone': order['customerPhone'] ?? '9842104512',
        'customerAddress': order['customerAddress'] ?? 'Bazaar Street, Melapalayam',
        'riderName': (order['riderName'] != null && (order['riderName'] as String).isNotEmpty)
            ? order['riderName']
            : 'ZIPPO Rider',
        'riderPhone': order['riderPhone'] ?? '',
        'items': order['items'] ?? [],
        'totalAmount': order['totalAmount'] ?? 0,
        'shopPickupPin': order['shopPickupPin'] ?? '',
        'paymentMethod': order['paymentMethod'] ?? 'Cash on Delivery',
        'orderTime': order['time'] ?? 'Just now',
        'handoverTime':
            '${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')}',
      });
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
            '✓ Order #${order['orderId']} Handover Verified! Closed on shop side & customer notified.'),
        backgroundColor: const Color(0xFF16A34A),
      ),
    );
  }

  void _toggleStock(StoreProduct product) {
    setState(() {
      product.inStock = !product.inStock;
    });
    widget.onShopUpdated(_shop);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
            '${product.name} is now ${product.inStock ? "IN STOCK" : "OUT OF STOCK"}'),
        backgroundColor:
            product.inStock ? const Color(0xFF16A34A) : Colors.redAccent,
        duration: const Duration(seconds: 1),
      ),
    );
  }

  void _editPriceDialog(StoreProduct product) {
    final TextEditingController priceCtrl =
        TextEditingController(text: product.price.toString());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Edit Price: ${product.name}',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Enter new price (₹):',
                style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
            const SizedBox(height: 6),
            TextField(
              controller: priceCtrl,
              keyboardType: TextInputType.number,
              autofocus: true,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                prefixText: '₹ ',
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
            if (product.weightSplit) ...[
              const SizedBox(height: 8),
              const Text(
                  '💡 Bakery Item: Editing 1kg base price auto-recalculates 100g, 250g, and 500g split rates.',
                  style: TextStyle(fontSize: 10, color: Color(0xFFEA580C))),
            ],
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFC8019),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              final val = int.tryParse(priceCtrl.text.trim());
              if (val != null && val > 0) {
                setState(() {
                  final idx =
                      _shop.products.indexWhere((p) => p.id == product.id);
                  if (idx != -1) {
                    _shop.products[idx] = StoreProduct(
                      id: product.id,
                      name: product.name,
                      subCategory: product.subCategory,
                      desc: product.desc,
                      unitLabel: product.unitLabel,
                      price: val,
                      weightSplit: product.weightSplit,
                      isHeavy: product.isHeavy,
                      inStock: product.inStock,
                      imgUrl: product.imgUrl,
                    );
                  }
                });
                widget.onShopUpdated(_shop);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                      content: Text('Price updated to ₹$val!'),
                      backgroundColor: const Color(0xFF16A34A)),
                );
              }
            },
            child: const Text('Save Price'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF0F172A)),
          onPressed: () => Navigator.pop(context),
        ),
        title: Row(
          children: [
            const Icon(Icons.storefront_rounded,
                color: Color(0xFFEA580C), size: 20),
            const SizedBox(width: 8),
            const Text(
              'Merchant Console',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: Color(0xFF0F172A),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.bar_chart_rounded, color: Color(0xFFEA580C)),
            tooltip: 'Subscription Plans & Analytics',
            onPressed: _showSubscriptionPlansDialog,
          ),
          IconButton(
            icon: const Icon(Icons.logout_rounded, color: Color(0xFFDC2626)),
            tooltip: 'Sign Out',
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
      body: Column(
        children: [
          // ── Team Manager Console Bar (when logged in with password team123) ──
          if (widget.isTeamManager && widget.allShops.isNotEmpty)
            Container(
              margin: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF334155)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.admin_panel_settings_rounded,
                      color: Color(0xFFFC8019), size: 20),
                  const SizedBox(width: 8),
                  const Text(
                    'TEAM CONSOLE:',
                    style: TextStyle(
                        color: Color(0xFFFC8019),
                        fontSize: 11,
                        fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<StoreShopItem>(
                        value: widget.allShops.firstWhere(
                          (s) => s.shopId == _shop.shopId,
                          orElse: () => widget.allShops.first,
                        ),
                        isExpanded: true,
                        dropdownColor: const Color(0xFF1E293B),
                        items: widget.allShops.map((s) {
                          return DropdownMenuItem(
                            value: s,
                            child: Text(
                              '${s.name} (${s.category})',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold),
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }).toList(),
                        onChanged: (newShop) {
                          if (newShop != null) {
                            setState(() {
                              _shop = newShop;
                            });
                            _registerShopPushToken();
                            _fetchShopOrders();
                            _fetchShopAnalytics();
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // ── Top Shop Name & Details Header Card (Collapses smoothly on scroll) ──
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 240),
            sizeCurve: Curves.easeOutCubic,
            crossFadeState: _isPortalHeaderCollapsed
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            firstChild: _buildShopHeaderCard(),
            secondChild: _buildCompactShopHeaderStrip(),
          ),

          // ── 3-Day Subscription Expiry Warning Banner ─────────────────────
          if (_shop.isSubscribed &&
              _shop.subscriptionDaysLeft != null &&
              _shop.subscriptionDaysLeft! <= 3)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(14, 4, 14, 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFF59E0B)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.hourglass_bottom_rounded, color: Color(0xFFD97706), size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _shop.subscriptionDaysLeft == 0
                          ? '⏳ Your ${_shop.subscriptionPlan} subscription expires today! Renew to keep Top Placement & Analytics.'
                          : '⏳ Your ${_shop.subscriptionPlan} subscription ends in ${_shop.subscriptionDaysLeft} day(s)! Renew with ZIPPO.',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF92400E)),
                    ),
                  ),
                  TextButton(
                    onPressed: _showSubscriptionPlansDialog,
                    style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 28)),
                    child: const Text('Renew', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFFEA580C))),
                  ),
                ],
              ),
            ),

          // ── 4 Tabs: Live Orders, Catalog, History, Analytics ──────────────
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.04),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: TabBar(
              controller: _tabController,
              labelColor: const Color(0xFFEA580C),
              unselectedLabelColor: const Color(0xFF64748B),
              indicatorColor: const Color(0xFFFC8019),
              indicatorWeight: 3,
              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              labelStyle:
                  const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
              tabs: [
                Tab(text: 'Orders (${_liveOrders.length})'),
                Tab(text: 'Catalog (${_shop.products.length})'),
                Tab(text: 'History (${_handoverHistory.length})'),
                Tab(text: _shop.hasVipAnalytics ? '📊 Analytics' : 'Analytics 🔒'),
              ],
            ),
          ),

          // ── Tab Views (Scroll bottom-to-top collapses header for full catalog view) ──
          Expanded(
            child: NotificationListener<UserScrollNotification>(
              onNotification: (notification) {
                if (notification.metrics.axis == Axis.vertical) {
                  if (notification.direction == ScrollDirection.reverse) {
                    if (!_isPortalHeaderCollapsed) {
                      setState(() => _isPortalHeaderCollapsed = true);
                    }
                  } else if (notification.direction == ScrollDirection.forward) {
                    if (_isPortalHeaderCollapsed) {
                      setState(() => _isPortalHeaderCollapsed = false);
                    }
                  }
                }
                return false;
              },
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildLiveOrdersTab(),
                  _buildCatalogStockTab(),
                  _buildHandoverHistoryTab(),
                  _buildShopAnalyticsTab(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Strip Tamil script on Shop Portal side
  String _cleanDisplayTitle(String text, {int maxLen = 22}) {
    final noTamil = text
        .replaceAll(RegExp(r'\s*\([^\)]*[\u0B80-\u0BFF]+[^\)]*\)'), '')
        .replaceAll(RegExp(r'[\u0B80-\u0BFF]+'), '')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
    return noTamil.isNotEmpty ? noTamil : text;
  }

  // ── Compact Collapsed Header Strip (Shown when scrolling bottom-to-top) ──
  Widget _buildCompactShopHeaderStrip() {
    final isOpen = _shop.isOpenNow;
    return GestureDetector(
      onTap: () => setState(() => _isPortalHeaderCollapsed = false),
      child: Container(
        margin: const EdgeInsets.fromLTRB(14, 6, 14, 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
          ),
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.1),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 28,
                height: 28,
                child: _buildSmartImage(
                  _shop.coverUrl,
                  fit: BoxFit.cover,
                  fallback: Container(
                    color: const Color(0xFF334155),
                    child: const Icon(Icons.store, color: Colors.white, size: 16),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _cleanDisplayTitle(_shop.name, maxLen: 22),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: isOpen
                    ? const Color(0xFF22C55E).withOpacity(0.2)
                    : const Color(0xFFEF4444).withOpacity(0.2),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isOpen ? const Color(0xFF22C55E) : const Color(0xFFEF4444),
                ),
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
            const SizedBox(width: 6),
            const Icon(Icons.keyboard_arrow_down_rounded,
                color: Color(0xFF94A3B8), size: 18),
          ],
        ),
      ),
    );
  }

  // ── Header Card with Improved UI Style & Full Details Accordion ────────────
  Widget _buildShopHeaderCard() {
    final isOpen = _shop.isOpenNow;

    return Container(
      margin: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Row: Shop Image, Name, Category, Edit Icon
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  width: 54,
                  height: 54,
                  child: _buildSmartImage(
                    _shop.coverUrl,
                    fit: BoxFit.cover,
                    fallback: Container(
                      color: const Color(0xFFF1F5F9),
                      child: const Icon(Icons.store, color: Color(0xFF94A3B8)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _cleanDisplayTitle(_shop.name, maxLen: 20),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF0F172A),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 4),
                        // Edit button for address, open time, close time
                        Material(
                          color: const Color(0xFFFFF7ED),
                          borderRadius: BorderRadius.circular(8),
                          child: InkWell(
                            onTap: _openEditShopDialog,
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: const [
                                  Icon(Icons.edit_note_rounded,
                                      size: 15, color: Color(0xFFEA580C)),
                                  SizedBox(width: 3),
                                  Text(
                                    'Edit',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFEA580C),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            _shop.category,
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF475569),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.star,
                                  size: 10, color: Color(0xFFD97706)),
                              const SizedBox(width: 2),
                              Text(
                                _shop.rating,
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFFB45309),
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
            ],
          ),
          const SizedBox(height: 10),

          // Necessary Details Bar: Address, Timings, Open/Closed switch
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: isOpen
                  ? const Color(0xFFF0FDF4)
                  : const Color(0xFFFFF1F2),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isOpen
                    ? const Color(0xFFBBF7D0)
                    : const Color(0xFFFECDD3),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            size: 13,
                            color: isOpen
                                ? const Color(0xFF15803D)
                                : const Color(0xFFBE123C),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              _shop.landmark,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: isOpen
                                    ? const Color(0xFF15803D)
                                    : const Color(0xFFBE123C),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          const Icon(Icons.access_time_rounded,
                              size: 12, color: Color(0xFF64748B)),
                          const SizedBox(width: 4),
                          Text(
                            'Hours: ${_shop.openTime} – ${_shop.closeTime}',
                            style: const TextStyle(
                                fontSize: 10, color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _shop.isManuallyClosed ? 'Closed' : 'Open',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: _shop.isManuallyClosed
                            ? Colors.red
                            : const Color(0xFF16A34A),
                      ),
                    ),
                    Switch(
                      value: !_shop.isManuallyClosed,
                      activeColor: const Color(0xFF16A34A),
                      onChanged: (_) => _toggleManualClose(),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Tap for Full Details toggle button
          InkWell(
            onTap: () => setState(() => _showFullDetails = !_showFullDetails),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.info_outline_rounded,
                          size: 13, color: Color(0xFF64748B)),
                      const SizedBox(width: 6),
                      Text(
                        _showFullDetails
                            ? 'Hide Full Store Details'
                            : 'Tap to view full store details',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                  Icon(
                    _showFullDetails
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: const Color(0xFF64748B),
                  ),
                ],
              ),
            ),
          ),

          // Expandable Full Details Content
          if (_showFullDetails) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _detailRow('Shop ID', _shop.shopId),
                  _detailRow('Username', '@${_shop.username}'),
                  _detailRow('Phone Contact', _shop.phone),
                  _detailRow('Catalog Items',
                      '${_shop.products.length} products (${_shop.products.where((p) => p.inStock).length} in stock)'),
                  _detailRow('Delivery Zone',
                      'Melapalayam (${_shop.distanceKm} km base)'),
                  _detailRow('Pickup Rule',
                      'Dual 4-digit pickup PIN required for handover'),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 95,
            child: Text(
              '$label:',
              style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF64748B)),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A)),
            ),
          ),
        ],
      ),
    );
  }

  // ── TAB 1: Live Orders ────────────────────────────────────────────────────
  Widget _buildLiveOrdersTab() {
    if (_liveOrders.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Icon(Icons.inbox_rounded, size: 48, color: Color(0xFFCBD5E1)),
              SizedBox(height: 10),
              Text(
                'No live orders waiting to be packed',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF475569)),
              ),
              SizedBox(height: 4),
              Text(
                'Incoming customer store orders will appear here automatically.',
                style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: _liveOrders.length,
      itemBuilder: (ctx, idx) {
        final ord = _liveOrders[idx];
        final items = ord['items'] as List<dynamic>;
        final pinCtrl = ord['pinInputCtrl'] as TextEditingController;

        return InkWell(
          onTap: () => _showShopOrderDetailsModal(ord),
          borderRadius: BorderRadius.circular(18),
          child: Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFFED7AA)),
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
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF7ED),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFFEDD5)),
                      ),
                      child: Text('ORDER #${ord['orderId']}',
                          style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFFEA580C))),
                    ),
                    Text('₹${ord['totalAmount']}',
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF0F172A))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Customer: ${ord['customerName']} (${ord['customerPhone']})',
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A)),
                      ),
                    ),
                    const Text('Tap details →', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFFEA580C))),
                  ],
                ),
                const SizedBox(height: 8),

                // Items to pack list
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('ITEMS TO PACK:',
                          style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF64748B),
                              letterSpacing: 0.5)),
                      const SizedBox(height: 4),
                      ...items.map((i) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text('• ${i['qty']}x ${_cleanDisplayTitle(i['name']?.toString() ?? '')}',
                                    style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF334155))),
                              ),
                              Text(
                                '₹${((i['shopPrice'] ?? i['price'] ?? 0) as num) * (i['qty'] as num)}',
                                style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF0F172A)),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ],
                  ),
                ),
              const SizedBox(height: 12),

              // 4-Digit Pickup PIN Verification Card
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('4-Digit Pickup PIN for Rider:',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF92400E))),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFF59E0B)),
                          ),
                          child: Text(ord['shopPickupPin'] as String,
                              style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 2,
                                  color: Color(0xFF92400E))),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                        'Verify this PIN from the arriving ZIPPO rider upon arrival before handing over parcel:',
                        style:
                            TextStyle(fontSize: 10, color: Color(0xFFB45309))),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: pinCtrl,
                            keyboardType: TextInputType.number,
                            maxLength: 4,
                            style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 3),
                            decoration: InputDecoration(
                              counterText: '',
                              hintText: 'PIN',
                              filled: true,
                              fillColor: Colors.white,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 8),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide:
                                    const BorderSide(color: Color(0xFFFDE68A)),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 12),
                          ),
                          onPressed: () => _verifyOrderHandover(ord),
                          child: const Text('Verify & Handover →',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11.5)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () => _verifyOrderHandover(ord, bypass: true),
                        icon: const Icon(Icons.skip_next_rounded, size: 15, color: Color(0xFFEA580C)),
                        label: const Text('Bypass PIN & Handover', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFFEA580C))),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        );
      },
    );
  }

  void _showShopOrderDetailsModal(Map<String, dynamic> ord) {
    final items = (ord['items'] as List<dynamic>?) ?? [];
    final custPhone = ord['customerPhone']?.toString() ?? '';
    final riderPhone = ord['riderPhone']?.toString() ?? '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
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
                  Text('Order #${ord['orderId']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
                  Text('₹${ord['totalAmount']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFFEA580C))),
                ],
              ),
              const SizedBox(height: 4),
              Text('Payment: ${ord['paymentMethod'] ?? 'Cash on Delivery'}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF15803D))),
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
                        Text('${ord['customerName']} ($custPhone)', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                        Text('${ord['customerAddress'] ?? 'Melapalayam'}', style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                      ],
                    ),
                  ),
                  if (custPhone.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.call_rounded, color: Color(0xFF16A34A)),
                      onPressed: () => _callNumber(custPhone),
                    ),
                ],
              ),
              if ((ord['riderName']?.toString() ?? '').isNotEmpty) ...[
                const Divider(height: 20),
                const Text('ASSIGNED RIDER', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: Color(0xFF64748B))),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('${ord['riderName']} ($riderPhone)', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                    if (riderPhone.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.call_rounded, color: Color(0xFF2563EB)),
                        onPressed: () => _callNumber(riderPhone),
                      ),
                  ],
                ),
              ],
              const Divider(height: 20),
              const Text('ITEMIZED ORDER LIST', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: Color(0xFF64748B))),
              const SizedBox(height: 6),
              ...items.map((i) {
                final qty = i['qty'] ?? 1;
                final price = i['shopPrice'] ?? i['price'] ?? 0;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '${qty}x ${_cleanDisplayTitle(i['name']?.toString() ?? '')}',
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF0F172A)),
                        ),
                      ),
                      Text('₹${(price as num) * (qty as num)}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                    ],
                  ),
                );
              }),
              const Divider(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Shop Pickup PIN:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF92400E))),
                  Text('${ord['shopPickupPin'] ?? '----'}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFFEA580C), letterSpacing: 2)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── TAB 2: Catalog & Stock Manager ────────────────────────────────────────
  Widget _buildCatalogStockTab() {
    var prods = _shop.products;
    if (_productSearchQuery.isNotEmpty) {
      prods = prods
          .where((p) =>
              p.name.toLowerCase().contains(_productSearchQuery) ||
              p.subCategory.toLowerCase().contains(_productSearchQuery))
          .toList();
    }

    // Group by sub-category
    final Map<String, List<StoreProduct>> grouped = {};
    for (final p in prods) {
      final sub = p.subCategory.isNotEmpty ? p.subCategory : 'General';
      grouped.putIfAbsent(sub, () => []).add(p);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        // Scrollable Search Bar
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.03),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: TextField(
            controller: _searchCtrl,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            decoration: InputDecoration(
              hintText: 'Filter items in your shop catalog...',
              hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
              prefixIcon: const Icon(Icons.search_rounded, size: 18, color: Color(0xFF64748B)),
              filled: true,
              fillColor: Colors.white,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xFFFC8019), width: 1.5),
              ),
            ),
            onChanged: (val) =>
                setState(() => _productSearchQuery = val.trim().toLowerCase()),
          ),
        ),

        ...grouped.entries.map((entry) {
              final subCat = entry.key;
              final items = entry.value;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Container(
                            width: 5,
                            height: 5,
                            decoration: const BoxDecoration(
                                color: Color(0xFFFC8019),
                                shape: BoxShape.circle)),
                        const SizedBox(width: 6),
                        Text(
                          subCat.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF475569),
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text('(${items.length})',
                            style: const TextStyle(
                                fontSize: 10.5, color: Color(0xFF94A3B8))),
                      ],
                    ),
                  ),
                  ...items.map((prod) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox(
                              width: 52,
                              height: 52,
                              child: _buildSmartImage(
                                prod.imgUrl,
                                fit: BoxFit.cover,
                                fallback: Container(color: Colors.grey[200]),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _cleanDisplayTitle(prod.name),
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                Row(
                                  children: [
                                    GestureDetector(
                                      onTap: () => _editPriceDialog(prod),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFFF7ED),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border: Border.all(
                                              color: const Color(0xFFFFEDD5)),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              '₹${prod.price}',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w900,
                                                color: Color(0xFFEA580C),
                                              ),
                                            ),
                                            const SizedBox(width: 3),
                                            const Icon(Icons.edit,
                                                size: 11,
                                                color: Color(0xFFEA580C)),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    if (prod.weightSplit)
                                      const Text(
                                        'Weight-Split',
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          color: Color(0xFF64748B),
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),

                          // In Stock / Out of Stock Switch
                          Column(
                            children: [
                              Text(
                                prod.inStock ? 'In Stock' : 'Out',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                  color: prod.inStock
                                      ? const Color(0xFF16A34A)
                                      : Colors.red,
                                ),
                              ),
                              Switch(
                                value: prod.inStock,
                                activeColor: const Color(0xFF16A34A),
                                onChanged: (_) => _toggleStock(prod),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                  const SizedBox(height: 8),
                ],
              );
            }).toList(),
      ],
    );
  }

  // ── TAB 3: Handover History ───────────────────────────────────────────────
  Widget _buildHandoverHistoryTab() {
    if (_handoverHistory.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Icon(Icons.history_rounded, size: 48, color: Color(0xFFCBD5E1)),
              SizedBox(height: 10),
              Text(
                'No completed handovers yet',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF475569)),
              ),
              SizedBox(height: 4),
              Text(
                'When a rider picks up an order using their 4-digit PIN, it logs here.',
                style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: _handoverHistory.length,
      itemBuilder: (ctx, idx) {
        final h = _handoverHistory[idx];
        return _buildHistoryCard(h);
      },
    );
  }

  Widget _buildHistoryCard(Map<String, dynamic> h) {
    final orderId = h['orderId'] as String;
    final isExpanded = _expandedHistoryOrderIds.contains(orderId);
    final items = (h['items'] as List<dynamic>?) ?? [];

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isExpanded ? const Color(0xFFFED7AA) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Summary Header: Necessary Details (Always Visible) ───────────
          InkWell(
            onTap: () {
              setState(() {
                if (isExpanded) {
                  _expandedHistoryOrderIds.remove(orderId);
                } else {
                  _expandedHistoryOrderIds.add(orderId);
                }
              });
            },
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF7ED),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFFEDD5)),
                        ),
                        child: Text(
                          'ORDER #$orderId',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFFEA580C),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDF4),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFBBF7D0)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: const [
                            Icon(Icons.check_circle_rounded,
                                size: 12, color: Color(0xFF16A34A)),
                            SizedBox(width: 4),
                            Text(
                              'HANDED OVER',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF15803D),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Necessary Details: Rider name, Time, Amount, Item count
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.delivery_dining_rounded,
                                    size: 15, color: Color(0xFF0284C7)),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    h['riderName'] as String,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF0F172A),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                const Icon(Icons.access_time_rounded,
                                    size: 12, color: Color(0xFF64748B)),
                                const SizedBox(width: 4),
                                Text(
                                  'Handed over at ${h['handoverTime']}',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    color: Color(0xFF64748B),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '₹${h['totalAmount']}',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          Text(
                            '${items.length} item${items.length == 1 ? '' : 's'}',
                            style: const TextStyle(
                              fontSize: 10,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Tap for Full Details Bar
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.info_outline_rounded,
                                size: 13, color: Color(0xFF64748B)),
                            const SizedBox(width: 6),
                            Text(
                              isExpanded
                                  ? 'Hide Full Details'
                                  : 'Tap to view full order details',
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF475569),
                              ),
                            ),
                          ],
                        ),
                        Icon(
                          isExpanded
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          size: 16,
                          color: const Color(0xFF64748B),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ── Full Details Expanded Body ───────────────────────────────────
          if (isExpanded) ...[
            const Divider(height: 1, color: Color(0xFFE2E8F0)),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Packed Items Breakdown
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
                        const Text(
                          'PACKED ITEMS BREAKDOWN:',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF64748B),
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ...items.map((i) {
                          final qty = (i['qty'] as num?)?.toInt() ?? 1;
                          final price = (i['price'] as num?)?.toInt() ?? 0;
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2.5),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    '• ${qty}x ${i['name']}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF334155),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Text(
                                  '₹${price * qty}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                        const Divider(height: 12, color: Color(0xFFE2E8F0)),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Total Order Value:',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF475569),
                              ),
                            ),
                            Text(
                              '₹${h['totalAmount']}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFFEA580C),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // 2. Customer Information Card
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'CUSTOMER INFORMATION:',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF64748B),
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '👤 ${h['customerName'] ?? "Customer"}',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            if (h['customerPhone'] != null)
                              InkWell(
                                onTap: () => _callNumber(h['customerPhone']),
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF10B981)
                                        .withOpacity(0.15),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                        color: const Color(0xFF10B981)
                                            .withOpacity(0.5)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.phone,
                                          size: 11,
                                          color: Color(0xFF10B981)),
                                      const SizedBox(width: 3),
                                      Text(
                                        'Call ${h['customerPhone']}',
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF10B981),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (h['customerAddress'] != null) ...[
                          const SizedBox(height: 3),
                          Text(
                            '📍 ${h['customerAddress']}',
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // 3. Assigned Rider Card
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'ASSIGNED DISPATCH RIDER:',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF64748B),
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '🚴 ${h['riderName']}',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            if (h['riderPhone'] != null)
                              InkWell(
                                onTap: () => _callNumber(h['riderPhone']),
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0284C7)
                                        .withOpacity(0.15),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                        color: const Color(0xFF0284C7)
                                            .withOpacity(0.5)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.phone,
                                          size: 11,
                                          color: Color(0xFF0284C7)),
                                      const SizedBox(width: 3),
                                      Text(
                                        'Call Rider',
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF0284C7),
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
                  ),
                  const SizedBox(height: 10),

                  // 4. Verification & Settlement Details
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'VERIFIED PICKUP PIN:',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF92400E),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(6),
                                border:
                                    Border.all(color: const Color(0xFFF59E0B)),
                              ),
                              child: Text(
                                '${h['shopPickupPin'] ?? "4821"} ✓',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.5,
                                  color: Color(0xFF92400E),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Payment: ${h['paymentMethod'] ?? "Cash on Delivery (Verified)"}',
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF78350F),
                          ),
                        ),
                      ],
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

  void _showSubscriptionPlansDialog() {
    final plan = _shop.subscriptionPlan;
    final daysLeft = _shop.subscriptionDaysLeft;

    final plans = [
      {
        'key': 'TOP_PRIORITY',
        'title': 'Top Priority',
        'price': '₹299',
        'isActive': plan == 'TOP_PRIORITY' || plan == 'STANDARD',
        'features': const [
          'Top search ranking in category',
          'Added to Popular shop list',
          '3 Offer Push alerts / month',
          'Priority badge in listings',
        ],
      },
      {
        'key': 'VIP',
        'title': 'VIP Combo',
        'price': '₹499',
        'isActive': plan == 'VIP',
        'features': const [
          'Everything in Top Priority',
          '3 Offer Push alerts / month',
          '7-Day Sales & Orders charts',
          'Top-selling items breakdown',
          'Category Market Share %',
          'Save ₹99/mo • Best Value',
        ],
      },
      {
        'key': 'ANALYTICS',
        'title': 'Analytics Only',
        'price': '₹299',
        'isActive': plan == 'ANALYTICS',
        'features': const [
          '7-Day Visual Sales charts',
          'Daily orders breakdown',
          'Top-selling items insights',
          'Category Market Share %',
        ],
      },
    ];

    int currentPage = 1;
    final pageCtrl = PageController(viewportFraction: 0.76, initialPage: currentPage);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 460),
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFEAF7F0), Color(0xFFF7FBF9)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.18),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header Row
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Pricing Plans',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF0F172A),
                              letterSpacing: -0.4,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _shop.isSubscribed
                                ? 'Active: $plan (${daysLeft ?? 30}d left) • Swipe left/right'
                                : 'Choose the perfect plan for your shop',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: _shop.isSubscribed
                                  ? const Color(0xFF15803D)
                                  : const Color(0xFF475569),
                            ),
                          ),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: () => Navigator.pop(ctx),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: const Icon(Icons.close_rounded, size: 18, color: Color(0xFF334155)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Horizontal Swipeable Sage-Green Cards Carousel
                SizedBox(
                  height: 332,
                  child: PageView.builder(
                    controller: pageCtrl,
                    itemCount: plans.length,
                    onPageChanged: (idx) => setDialogState(() => currentPage = idx),
                    itemBuilder: (context, idx) {
                      final p = plans[idx];
                      final isFocused = idx == currentPage;
                      final isActivePlan = p['isActive'] == true;
                      final features = p['features'] as List<String>;

                      return GestureDetector(
                        onTap: () {
                          if (!isFocused) {
                            pageCtrl.animateToPage(
                              idx,
                              duration: const Duration(milliseconds: 280),
                              curve: Curves.easeOutCubic,
                            );
                          }
                        },
                        child: AnimatedScale(
                          scale: isFocused ? 1.0 : 0.90,
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 240),
                            margin: EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: isFocused ? 0 : 14,
                            ),
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                            decoration: BoxDecoration(
                              color: isFocused
                                  ? const Color(0xFF6B926A)
                                  : const Color(0xFF84A483),
                              borderRadius: BorderRadius.circular(18),
                              border: isActivePlan
                                  ? Border.all(color: Colors.white, width: 2)
                                  : null,
                              boxShadow: isFocused
                                  ? [
                                      BoxShadow(
                                        color: const Color(0xFF1E3A2F).withOpacity(0.24),
                                        blurRadius: 18,
                                        offset: const Offset(0, 8),
                                      ),
                                    ]
                                  : [],
                            ),
                            child: Column(
                              children: [
                                Text(
                                  p['title'] as String,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Container(height: 1, color: Colors.white.withOpacity(0.55)),
                                const SizedBox(height: 12),
                                Text(
                                  p['price'] as String,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 36,
                                    fontWeight: FontWeight.w900,
                                    height: 1.0,
                                    letterSpacing: -1,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '/month',
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.88),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Expanded(
                                  child: SingleChildScrollView(
                                    physics: const BouncingScrollPhysics(),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: features
                                          .map(
                                            (f) => Padding(
                                              padding: const EdgeInsets.only(bottom: 6),
                                              child: Row(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  const Padding(
                                                    padding: EdgeInsets.only(top: 1.5),
                                                    child: Icon(
                                                      Icons.check_circle_rounded,
                                                      size: 13,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 7),
                                                  Expanded(
                                                    child: Text(
                                                      f,
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 11,
                                                        fontWeight: FontWeight.w500,
                                                        height: 1.25,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                SizedBox(
                                  width: double.infinity,
                                  height: 36,
                                  child: ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.white,
                                      foregroundColor: const Color(0xFF1E293B),
                                      elevation: 0,
                                      shape: const StadiumBorder(),
                                    ),
                                    onPressed: () {
                                      Navigator.pop(ctx);
                                      _callNumber('7540075106');
                                    },
                                    child: Text(
                                      isActivePlan ? 'Active Plan' : 'Get Started',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),

                const SizedBox(height: 12),

                // Carousel Page Indicator Dots
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(plans.length, (idx) {
                    final active = idx == currentPage;
                    return GestureDetector(
                      onTap: () => pageCtrl.animateToPage(
                        idx,
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                      ),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: active ? 22 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: active
                              ? const Color(0xFF5A8259)
                              : const Color(0xFFCBD5E1),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() => pageCtrl.dispose());
  }

  Widget _buildShopAnalyticsTab() {
    final subData = _shopAnalytics?['subscription'] as Map<String, dynamic>?;
    final serverPlan = subData?['plan']?.toString();
    final isVip = serverPlan == 'VIP' || serverPlan == 'ANALYTICS' || _shop.hasVipAnalytics;

    final marketShare = (_shopAnalytics?['categoryMarketShare'] as Map<String, dynamic>?) ??
        {
          'category': _shop.category,
          'yourSharePct': 30,
          'otherSharePct': 70,
        };
    final shareCat = marketShare['category']?.toString() ?? _shop.category;
    final yourPct = ((marketShare['yourSharePct'] as num?)?.toInt() ?? 30).clamp(0, 100);
    final otherPct = (100 - yourPct).clamp(0, 100);

    final summary = (_shopAnalytics?['summary'] as Map<String, dynamic>?) ??
        const {
          'totalOrders': 48,
          'deliveredOrders': 45,
          'cancelledOrders': 2,
          'shopRevenue': 12840,
          'avgOrderValue': 268,
        };
    final isDummy = _shopAnalytics == null || _shopAnalytics?['isDummy'] == true;
    final daily = (_shopAnalytics?['dailySeries'] as List<dynamic>?) ??
        const [
          {'label': 'Mon', 'orders': 5, 'revenue': 1320},
          {'label': 'Tue', 'orders': 7, 'revenue': 1890},
          {'label': 'Wed', 'orders': 6, 'revenue': 1540},
          {'label': 'Thu', 'orders': 8, 'revenue': 2150},
          {'label': 'Fri', 'orders': 10, 'revenue': 2760},
          {'label': 'Sat', 'orders': 7, 'revenue': 1940},
          {'label': 'Sun', 'orders': 5, 'revenue': 1240},
        ];
    final topProducts = (_shopAnalytics?['topProducts'] as List<dynamic>?) ??
        [
          {'name': _shop.products.isNotEmpty ? _shop.products[0].name : 'Special Combo', 'qty': 24, 'revenue': 4320},
          {'name': _shop.products.length > 1 ? _shop.products[1].name : 'Popular Pack', 'qty': 18, 'revenue': 3240},
          {'name': _shop.products.length > 2 ? _shop.products[2].name : 'Family Pack', 'qty': 14, 'revenue': 2940},
        ];

    int maxDailyOrders = 1;
    for (final d in daily) {
      final c = (d['orders'] as num?)?.toInt() ?? 0;
      if (c > maxDailyOrders) maxDailyOrders = c;
    }
    int maxProdQty = 1;
    for (final p in topProducts) {
      final q = (p['qty'] as num?)?.toInt() ?? 0;
      if (q > maxProdQty) maxProdQty = q;
    }

    final totalOrders = (summary['totalOrders'] as num?)?.toInt() ?? 0;
    final deliveredOrders = (summary['deliveredOrders'] as num?)?.toInt() ?? 0;
    final shopRevenue = (summary['shopRevenue'] as num?)?.toInt() ?? 0;
    final avgOrder = (summary['avgOrderValue'] as num?)?.toInt() ?? 0;

    final chartContent = SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isDummy && isVip)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: const Text(
                    '📊 Showing Sample Dummy Data for testing — live data will appear automatically as orders arrive!',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF1D4ED8)),
                  ),
                ),
              // KPI Grid (2x2 on mobile, 4-in-row on wide desktop)
              LayoutBuilder(
                builder: (ctx, constraints) {
                  final isWide = constraints.maxWidth >= 600;
                  final cards = [
                    _analyticsKpiCard('Total Orders', '$totalOrders', Icons.shopping_bag_rounded, const Color(0xFFEA580C)),
                    _analyticsKpiCard('Shop Revenue', '₹$shopRevenue', Icons.currency_rupee_rounded, const Color(0xFF16A34A)),
                    _analyticsKpiCard('Avg Order', '₹$avgOrder', Icons.trending_up_rounded, const Color(0xFF2563EB)),
                    _analyticsKpiCard('Delivered', '$deliveredOrders / $totalOrders', Icons.verified_rounded, const Color(0xFF7E22CE)),
                  ];
                  if (isWide) {
                    return Row(
                      children: cards
                          .map((c) => Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 5), child: c)))
                          .toList(),
                    );
                  }
                  return Column(
                    children: [
                      Row(children: [Expanded(child: cards[0]), const SizedBox(width: 10), Expanded(child: cards[1])]),
                      const SizedBox(height: 10),
                      Row(children: [Expanded(child: cards[2]), const SizedBox(width: 10), Expanded(child: cards[3])]),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),

              // 7-Day Visual Bar Chart
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('7-Day Orders Chart', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
                    const SizedBox(height: 2),
                    const Text('Easy visual view of your daily order volume', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 150,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: daily.map((d) {
                          final cnt = (d['orders'] as num?)?.toInt() ?? 0;
                          final ratio = (cnt / maxDailyOrders).clamp(0.08, 1.0);
                          return Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Text('$cnt', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
                                const SizedBox(height: 4),
                                Flexible(
                                  child: FractionallySizedBox(
                                    heightFactor: ratio,
                                    widthFactor: 0.56,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(
                                          colors: [Color(0xFFFC8019), Color(0xFFEA580C)],
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                        ),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text('${d['label']}', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF64748B))),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Anonymous Category Market Share Card (Your Shop % vs Other Category Stores %)
              Container(
                padding: const EdgeInsets.all(16),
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
                        Text(
                          '$shareCat Category Market Share',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
                        ),
                        const Text(
                          '100% Total',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF64748B)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Out of all $shareCat orders on ZIPPO, your shop captured $yourPct% and remaining $otherPct% went to other stores in this category.',
                      style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569), height: 1.35),
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: SizedBox(
                        height: 14,
                        child: Row(
                          children: [
                            if (yourPct > 0)
                              Expanded(
                                flex: yourPct,
                                child: Container(color: const Color(0xFFEA580C)),
                              ),
                            if (otherPct > 0)
                              Expanded(
                                flex: otherPct,
                                child: Container(color: const Color(0xFFCBD5E1)),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(width: 10, height: 10, decoration: const BoxDecoration(color: Color(0xFFEA580C), shape: BoxShape.circle)),
                            const SizedBox(width: 6),
                            Text('Your Shop: $yourPct%', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFFEA580C))),
                          ],
                        ),
                        Row(
                          children: [
                            Container(width: 10, height: 10, decoration: const BoxDecoration(color: Color(0xFFCBD5E1), shape: BoxShape.circle)),
                            const SizedBox(width: 6),
                            Text('Other Stores: $otherPct%', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Color(0xFF64748B))),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Top Selling Items Bar List
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Top Selling Items', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
                    const SizedBox(height: 12),
                    ...topProducts.map((p) {
                      final qty = (p['qty'] as num?)?.toInt() ?? 0;
                      final rev = (p['revenue'] as num?)?.toInt() ?? 0;
                      final pct = (qty / maxProdQty).clamp(0.1, 1.0);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text('${p['name']}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)), overflow: TextOverflow.ellipsis),
                                ),
                                Text('$qty sold • ₹$rev', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: Color(0xFF16A34A))),
                              ],
                            ),
                            const SizedBox(height: 5),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: pct,
                                minHeight: 8,
                                backgroundColor: const Color(0xFFF1F5F9),
                                valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFFC8019)),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (isVip) return chartContent;

    // Locked view: Blurred visual charts behind frosted VIP Unlock Card
    return Stack(
      children: [
        IgnorePointer(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 5.5, sigmaY: 5.5),
            child: Opacity(opacity: 0.55, child: chartContent),
          ),
        ),
        Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                  constraints: const BoxConstraints(maxWidth: 400),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        const Color(0xFF6B926A).withOpacity(0.86),
                        const Color(0xFF4F754E).withOpacity(0.90),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: Colors.white.withOpacity(0.45), width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF1E3A2F).withOpacity(0.22),
                        blurRadius: 24,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.18),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white.withOpacity(0.35)),
                        ),
                        child: const Icon(Icons.lock_rounded, color: Colors.white, size: 26),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Shop Analytics Locked',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: -0.2),
                      ),
                      const SizedBox(height: 8),
                      Container(height: 1, width: 110, color: Colors.white.withOpacity(0.45)),
                      const SizedBox(height: 10),
                      Text(
                        'Unlock Analytics Only (₹299/mo) or VIP Combo (₹499/mo) to view 7-day sales charts, top items & category market share.\n\nOr choose Top Priority (₹299/mo) for Search Top, Popular List & 3 Offer Push alerts.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11.5, color: Colors.white.withOpacity(0.92), height: 1.4),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 42,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF1E293B),
                            elevation: 0,
                            shape: const StadiumBorder(),
                          ),
                          icon: const Icon(Icons.workspace_premium_rounded, size: 18, color: Color(0xFF4F754E)),
                          label: const Text('View Plans (₹299 / ₹499)', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                          onPressed: _showSubscriptionPlansDialog,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _analyticsKpiCard(String title, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE2E8F0).withOpacity(0.9), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withOpacity(0.05),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF64748B))),
              Icon(icon, size: 16, color: color),
            ],
          ),
          const SizedBox(height: 6),
          Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: color)),
        ],
      ),
    );
  }
}
