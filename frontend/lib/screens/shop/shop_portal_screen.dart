import 'package:flutter/material.dart';
import '../../models/store_v2_data.dart';

// ─────────────────────────────────────────────────────────────────────────────
// SHOP OWNER LOGIN SCREEN (SEPARATE SCREEN WITH ALL-STORES TESTING DROPDOWN)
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
  final TextEditingController _usernameCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  bool _obscurePassword = true;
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
      _usernameCtrl.text = shop.username;
      _passwordCtrl.text = 'zippo123';
      _errorMessage = null;
    });
  }

  void _handleLogin() {
    final username = _usernameCtrl.text.trim().toLowerCase();
    final password = _passwordCtrl.text.trim();

    if (username.isEmpty || password.isEmpty) {
      setState(() => _errorMessage = 'Please enter username and password');
      return;
    }

    final matched = _shops.firstWhere(
      (s) => s.username.toLowerCase() == username || s.shopId == username,
      orElse: () => _selectedShop ?? _shops.first,
    );

    if (password != 'zippo123') {
      setState(() => _errorMessage = 'Invalid password. Default testing password is: zippo123');
      return;
    }

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ShopPortalScreen(
          shop: matched,
          onShopUpdated: widget.onShopUpdated,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF0F172A)),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Shop Owner Login',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Hero Banner
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFEA580C), Color(0xFFFC8019)],
                ),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFFC8019).withOpacity(0.3),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.storefront_rounded, color: Colors.white, size: 28),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          'ZIPPO Storefront Portal',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: Colors.white),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Manage live orders, verify 4-digit pickup PINs, and update product stock.',
                          style: TextStyle(fontSize: 11, color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Testing Dropdown Section (Requested by User)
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
                    children: const [
                      Icon(Icons.tune_rounded, size: 16, color: Color(0xFFFC8019)),
                      SizedBox(width: 6),
                      Text(
                        'SELECT STORE (TESTING & DEMO SETUP)',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF334155), letterSpacing: 0.5),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Choose any of the 14 Melapalayam partner shops below to test credentials & catalog:',
                    style: TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 12),

                  // Dropdown of all 14 shops
                  DropdownButtonFormField<StoreShopItem>(
                    value: _selectedShop,
                    isExpanded: true,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: const Color(0xFFF8FAFC),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFCBD5E1))),
                    ),
                    items: _shops.map((shop) {
                      return DropdownMenuItem<StoreShopItem>(
                        value: shop,
                        child: Text(
                          '${shop.name} (${shop.category})',
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).toList(),
                    onChanged: (newShop) {
                      if (newShop != null) _selectShop(newShop);
                    },
                  ),

                  if (_selectedShop != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: Image.network(
                                _selectedShop!.coverUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(color: Colors.grey[300]),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(_selectedShop!.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                                Text('📍 ${_selectedShop!.landmark}', style: const TextStyle(fontSize: 10, color: Color(0xFF64748B))),
                                Text('⏰ ${_selectedShop!.openTime} – ${_selectedShop!.closeTime}', style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Color(0xFF15803D))),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),

            // Credentials Fields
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
                  const Text('Shop Username:', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF475569))),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _usernameCtrl,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.person_outline_rounded, size: 20),
                      filled: true,
                      fillColor: const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFCBD5E1))),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                  ),
                  const SizedBox(height: 12),

                  const Text('Password:', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF475569))),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _passwordCtrl,
                    obscureText: _obscurePassword,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.lock_outline_rounded, size: 20),
                      suffixIcon: IconButton(
                        icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility, size: 18),
                        onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                      ),
                      filled: true,
                      fillColor: const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFCBD5E1))),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                  ),

                  if (_errorMessage != null) ...[
                    const SizedBox(height: 10),
                    Text(_errorMessage!, style: const TextStyle(fontSize: 11, color: Colors.redAccent, fontWeight: FontWeight.bold)),
                  ],

                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFC8019),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: _handleLogin,
                      child: const Text('Sign In to Shop Console →', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5)),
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
}

// ─────────────────────────────────────────────────────────────────────────────
// SHOP OWNER CONSOLE SCREEN (DEDICATED FULL SCREEN PORTAL)
// ─────────────────────────────────────────────────────────────────────────────
class ShopPortalScreen extends StatefulWidget {
  final StoreShopItem shop;
  final Function(StoreShopItem updatedShop) onShopUpdated;

  const ShopPortalScreen({
    Key? key,
    required this.shop,
    required this.onShopUpdated,
  }) : super(key: key);

  @override
  State<ShopPortalScreen> createState() => _ShopPortalScreenState();
}

class _ShopPortalScreenState extends State<ShopPortalScreen> with SingleTickerProviderStateMixin {
  late StoreShopItem _shop;
  late TabController _tabController;
  final TextEditingController _openTimeCtrl = TextEditingController();
  final TextEditingController _closeTimeCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  String _productSearchQuery = '';

  // Mock active live orders for shop testing
  List<Map<String, dynamic>> _liveOrders = [];
  List<Map<String, dynamic>> _handoverHistory = [];

  @override
  void initState() {
    super.initState();
    _shop = widget.shop;
    _openTimeCtrl.text = _shop.openTime;
    _closeTimeCtrl.text = _shop.closeTime;
    _tabController = TabController(length: 3, vsync: this);

    // Seed mock live order for testing PIN verification
    _liveOrders = [
      {
        'orderId': 'ZIP-STR-84021',
        'customerName': 'Mohamed Haneef',
        'customerPhone': '9842104512',
        'items': [
          {'name': _shop.products.first.name, 'qty': 2, 'price': _shop.products.first.price},
          if (_shop.products.length > 1)
            {'name': _shop.products[1].name, 'qty': 1, 'price': _shop.products[1].price},
        ],
        'totalAmount': (_shop.products.first.price * 2) + (_shop.products.length > 1 ? _shop.products[1].price : 0),
        'shopPickupPin': '4821',
        'time': 'Just now',
        'pinInputCtrl': TextEditingController(),
      },
    ];
  }

  @override
  void dispose() {
    _tabController.dispose();
    _openTimeCtrl.dispose();
    _closeTimeCtrl.dispose();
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
        content: Text(_shop.isManuallyClosed ? 'Shop marked as MANUALLY CLOSED' : 'Shop marked as OPEN'),
        backgroundColor: _shop.isManuallyClosed ? Colors.redAccent : const Color(0xFF16A34A),
      ),
    );
  }

  void _saveTimings() {
    setState(() {
      // Keep state in memory
    });
    widget.onShopUpdated(_shop);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Shop operating hours updated!'), backgroundColor: Color(0xFF16A34A)),
    );
  }

  void _verifyOrderHandover(Map<String, dynamic> order) {
    final ctrl = order['pinInputCtrl'] as TextEditingController;
    final enteredPin = ctrl.text.trim();
    final expectedPin = order['shopPickupPin'] as String;

    if (enteredPin != expectedPin) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⚠️ Incorrect PIN! Ask the arriving ZIPPO rider for their 4-digit Pickup PIN.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() {
      _liveOrders.remove(order);
      _handoverHistory.insert(0, {
        'orderId': order['orderId'],
        'customerName': order['customerName'],
        'riderName': 'Rider Karthik (ZIPPO #04)',
        'riderPhone': '9842188990',
        'items': order['items'],
        'totalAmount': order['totalAmount'],
        'handoverTime': '${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')}',
      });
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('✓ Order #${order['orderId']} Handover Verified! Moved to Handover History.'),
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
        content: Text('${product.name} is now ${product.inStock ? "IN STOCK" : "OUT OF STOCK"}'),
        backgroundColor: product.inStock ? const Color(0xFF16A34A) : Colors.redAccent,
        duration: const Duration(seconds: 1),
      ),
    );
  }

  void _editPriceDialog(StoreProduct product) {
    final TextEditingController priceCtrl = TextEditingController(text: product.price.toString());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Edit Price: ${product.name}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Enter new price (₹):', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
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
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            if (product.weightSplit) ...[
              const SizedBox(height: 8),
              const Text('💡 Bakery Item: Editing 1kg base price auto-recalculates 100g, 250g, and 500g split rates.', style: TextStyle(fontSize: 10, color: Color(0xFFEA580C))),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFC8019),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              final val = int.tryParse(priceCtrl.text.trim());
              if (val != null && val > 0) {
                setState(() {
                  // Mutate price
                  final idx = _shop.products.indexWhere((p) => p.id == product.id);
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
                  SnackBar(content: Text('Price updated to ₹$val!'), backgroundColor: const Color(0xFF16A34A)),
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
    final isOpen = _shop.isOpenNow;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF0F172A)),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_shop.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
            Text('📍 ${_shop.landmark}', style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B))),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout_rounded, color: Color(0xFFDC2626)),
            tooltip: 'Sign Out',
            onPressed: () => Navigator.pop(context),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(105),
          child: Column(
            children: [
              // Shop Timing & Open/Close Toggle Header Strip
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: isOpen ? const Color(0xFFF0FDF4) : const Color(0xFFFFF1F2),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: isOpen ? const Color(0xFFBBF7D0) : const Color(0xFFFECDD3)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: isOpen ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isOpen ? 'STORE OPEN (ACCEPTING ORDERS)' : 'STORE CLOSED',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                color: isOpen ? const Color(0xFF15803D) : const Color(0xFFBE123C),
                              ),
                            ),
                            Text('Hours: ${_shop.openTime} – ${_shop.closeTime}', style: const TextStyle(fontSize: 9.5, color: Color(0xFF64748B))),
                          ],
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Text(
                          _shop.isManuallyClosed ? 'Closed' : 'Open',
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: _shop.isManuallyClosed ? Colors.red : Colors.green),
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

              // 3 Tabs: Live Orders, Catalog & Stock, Handover History
              TabBar(
                controller: _tabController,
                labelColor: const Color(0xFFEA580C),
                unselectedLabelColor: const Color(0xFF64748B),
                indicatorColor: const Color(0xFFFC8019),
                indicatorWeight: 3,
                labelStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                tabs: [
                  Tab(text: 'Live Orders (${_liveOrders.length})'),
                  Tab(text: 'Catalog & Stock (${_shop.products.length})'),
                  Tab(text: 'History (${_handoverHistory.length})'),
                ],
              ),
            ],
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // ── TAB 1: LIVE ORDERS WITH PICKUP PIN VERIFY ──────────────────────
          _buildLiveOrdersTab(),

          // ── TAB 2: CATALOG & STOCK MANAGER ────────────────────────────────
          _buildCatalogStockTab(),

          // ── TAB 3: HANDOVER HISTORY ────────────────────────────────────────
          _buildHandoverHistoryTab(),
        ],
      ),
    );
  }

  // TAB 1: Live Orders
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
              Text('No live orders waiting to be packed', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF475569))),
              SizedBox(height: 4),
              Text('Incoming customer store orders will appear here automatically.', style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)), textAlign: TextAlign.center),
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

        return Container(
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
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF7ED),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFFFEDD5)),
                    ),
                    child: Text('ORDER #${ord['orderId']}', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: Color(0xFFEA580C))),
                  ),
                  Text('₹${ord['totalAmount']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
                ],
              ),
              const SizedBox(height: 8),
              Text('Customer: ${ord['customerName']} (${ord['customerPhone']})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
              const SizedBox(height: 8),

              // Items to Pack list
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('ITEMS TO PACK:', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: Color(0xFF64748B), letterSpacing: 0.5)),
                    const SizedBox(height: 4),
                    ...items.map((i) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('• ${i['qty']}x ${i['name']}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF334155))),
                            Text('₹${(i['price'] as int) * (i['qty'] as int)}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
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
                        const Text('4-Digit Pickup PIN for Rider:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF92400E))),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFF59E0B)),
                          ),
                          child: Text(ord['shopPickupPin'] as String, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: 2, color: Color(0xFF92400E))),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text('Verify this PIN from the assigned rider upon arrival before handing over parcel:', style: TextStyle(fontSize: 10, color: Color(0xFFB45309))),
                    const SizedBox(height: 8),

                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: pinCtrl,
                            keyboardType: TextInputType.number,
                            maxLength: 4,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, letterSpacing: 3),
                            decoration: InputDecoration(
                              counterText: '',
                              hintText: 'PIN',
                              filled: true,
                              fillColor: Colors.white,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFFDE68A))),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF16A34A),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          ),
                          onPressed: () => _verifyOrderHandover(ord),
                          child: const Text('Verify & Handover →', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5)),
                        ),
                      ],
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

  // TAB 2: Catalog & Stock Manager
  Widget _buildCatalogStockTab() {
    var prods = _shop.products;
    if (_productSearchQuery.isNotEmpty) {
      prods = prods.where((p) => p.name.toLowerCase().contains(_productSearchQuery) || p.subCategory.toLowerCase().contains(_productSearchQuery)).toList();
    }

    // Group by sub-category
    final Map<String, List<StoreProduct>> grouped = {};
    for (final p in prods) {
      final sub = p.subCategory.isNotEmpty ? p.subCategory : 'General';
      grouped.putIfAbsent(sub, () => []).add(p);
    }

    return Column(
      children: [
        // Search bar
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: TextField(
            controller: _searchCtrl,
            style: const TextStyle(fontSize: 12.5),
            decoration: InputDecoration(
              hintText: 'Filter items in your shop...',
              prefixIcon: const Icon(Icons.search, size: 18),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
            ),
            onChanged: (val) => setState(() => _productSearchQuery = val.trim().toLowerCase()),
          ),
        ),

        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: grouped.entries.map((entry) {
              final subCat = entry.key;
              final items = entry.value;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Container(width: 5, height: 5, decoration: const BoxDecoration(color: Color(0xFFFC8019), shape: BoxShape.circle)),
                        const SizedBox(width: 6),
                        Text(subCat.toUpperCase(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF475569), letterSpacing: 0.5)),
                        const SizedBox(width: 6),
                        Text('(${items.length})', style: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8))),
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
                              child: Image.network(
                                prod.imgUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(color: Colors.grey[200]),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(prod.name, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A))),
                                Row(
                                  children: [
                                    GestureDetector(
                                      onTap: () => _editPriceDialog(prod),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFFF7ED),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: const Color(0xFFFFEDD5)),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text('₹${prod.price}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Color(0xFFEA580C))),
                                            const SizedBox(width: 3),
                                            const Icon(Icons.edit, size: 11, color: Color(0xFFEA580C)),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    if (prod.weightSplit)
                                      const Text('Weight-Split', style: TextStyle(fontSize: 9.5, color: Color(0xFF64748B), fontWeight: FontWeight.bold)),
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
                                  color: prod.inStock ? const Color(0xFF16A34A) : Colors.red,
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
          ),
        ),
      ],
    );
  }

  // TAB 3: Handover History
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
              Text('No completed handovers yet', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF475569))),
              SizedBox(height: 4),
              Text('When a rider picks up an order using their 4-digit PIN, it logs here.', style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)), textAlign: TextAlign.center),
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
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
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
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Order #${h['orderId']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                  Text('Handed over at ${h['handoverTime']}', style: const TextStyle(fontSize: 10, color: Color(0xFF15803D), fontWeight: FontWeight.bold)),
                ],
              ),
              const SizedBox(height: 4),
              Text('Rider: ${h['riderName']} • ${h['riderPhone']}', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
              const SizedBox(height: 4),
              Text('Bill Amount: ₹${h['totalAmount']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
            ],
          ),
        );
      },
    );
  }
}
