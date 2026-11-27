import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/api_service.dart';

class AdminDashboardScreen extends StatefulWidget {
  final Function(int targetTab)? onSwitchTab;
  const AdminDashboardScreen({Key? key, this.onSwitchTab}) : super(key: key);

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  final ApiService _apiService = ApiService();
  bool _isLoading = true;
  String? _error;
  Map<String, dynamic>? _dashboardData;
  Timer? _refreshTimer;
  bool _rainMode = false;
  bool _peakMode = false;
  bool _settingsLoaded = false;
  bool _isSavingSettings = false;
  final TextEditingController _rainExtraCtrl = TextEditingController(text: '15');
  final TextEditingController _peakExtraCtrl = TextEditingController(text: '10');
  final TextEditingController _lateNightExtraCtrl = TextEditingController(text: '10');
  final TextEditingController _stdFeeCtrl = TextEditingController(text: '24');
  final TextEditingController _below100FeeCtrl = TextEditingController(text: '34');

  @override
  void initState() {
    super.initState();
    _fetchStats();
    _fetchAppSettings();
    _refreshTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _fetchStats(isSilent: true);
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _rainExtraCtrl.dispose();
    _peakExtraCtrl.dispose();
    _lateNightExtraCtrl.dispose();
    _stdFeeCtrl.dispose();
    _below100FeeCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchAppSettings() async {
    final s = await _apiService.getAppSettingsAdmin();
    if (!mounted || s.isEmpty) return;
    setState(() {
      _rainMode = s['rainMode'] == true;
      _peakMode = s['peakMode'] == true;
      _rainExtraCtrl.text = '${s['rainExtraFee'] ?? 15}';
      _peakExtraCtrl.text = '${s['peakExtraFee'] ?? 10}';
      _lateNightExtraCtrl.text = '${s['lateNightExtraFee'] ?? 10}';
      _stdFeeCtrl.text = '${s['standardDeliveryFee'] ?? 24}';
      _below100FeeCtrl.text = '${s['below100DeliveryFee'] ?? 34}';
      _settingsLoaded = true;
    });
  }

  Future<void> _saveAppSettings({bool? overrideRainMode, bool? overridePeakMode}) async {
    final nextRain = overrideRainMode ?? _rainMode;
    final nextPeak = overridePeakMode ?? _peakMode;
    setState(() {
      _rainMode = nextRain;
      _peakMode = nextPeak;
      _isSavingSettings = true;
    });
    final res = await _apiService.updateAppSettingsAdmin(
      rainMode: nextRain,
      rainExtraFee: int.tryParse(_rainExtraCtrl.text.trim()) ?? 15,
      peakMode: nextPeak,
      peakExtraFee: int.tryParse(_peakExtraCtrl.text.trim()) ?? 10,
      lateNightExtraFee: int.tryParse(_lateNightExtraCtrl.text.trim()) ?? 10,
      standardDeliveryFee: int.tryParse(_stdFeeCtrl.text.trim()) ?? 24,
      below100DeliveryFee: int.tryParse(_below100FeeCtrl.text.trim()) ?? 34,
    );
    if (!mounted) return;
    setState(() => _isSavingSettings = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res['success'] == true
              ? (nextRain ? '🌧️ Rain Mode ON & Delivery fees saved!' : '✅ Delivery & Rain settings saved!')
              : '⚠️ ${res['message'] ?? 'Failed to save settings'}',
        ),
        backgroundColor: res['success'] == true ? const Color(0xFF059669) : Colors.redAccent,
      ),
    );
  }

  Future<void> _fetchStats({bool isSilent = false}) async {
    if (!isSilent) setState(() => _isLoading = true);
    try {
      final data = await _apiService.getAdminDashboard();
      if (mounted) {
        setState(() {
          _dashboardData = data;
          _isLoading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          if (_dashboardData == null) {
            _error = e.toString().replaceAll('Exception: ', '');
          }
        });
      }
    }
  }

  Future<void> _callPhone(String phone) async {
    final clean = phone.replaceAll(RegExp(r'\D'), '');
    final url = Uri.parse('tel:$clean');
    if (await canLaunchUrl(url)) {
      await launchUrl(url);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading && _dashboardData == null) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF0284C7)),
      );
    }

    if (_error != null && _dashboardData == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline_rounded, size: 48, color: Colors.redAccent),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF475569))),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: () => _fetchStats(),
                icon: const Icon(Icons.refresh),
                label: const Text('Try Again'),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7)),
              ),
            ],
          ),
        ),
      );
    }

    final stats = _dashboardData?['stats'] as Map<String, dynamic>? ?? {};
    final riders = (_dashboardData?['riders'] as List<dynamic>?) ?? [];
    final feedbacks = (_dashboardData?['feedbacks'] as List<dynamic>?) ?? [];

    final liveCount = stats['liveOrdersCount'] ?? 0;
    final totalOrders = stats['totalOrders'] ?? 0;
    final deliveredCount = stats['deliveredOrdersCount'] ?? 0;
    final totalRevenue = stats['totalRevenue'] ?? 0;
    final onlineRiders = stats['onlineRidersCount'] ?? 0;
    final totalRiders = stats['totalRiders'] ?? riders.length;
    final todayOrders = stats['todayOrdersCount'] ?? 0;
    final todayRevenue = stats['todayRevenue'] ?? 0;

    return RefreshIndicator(
      onRefresh: () => _fetchStats(),
      color: const Color(0xFF0284C7),
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        children: [
          // Banner: Live Status Overview
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFF334155)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.08),
                  blurRadius: 15,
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
                    Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF10B981).withOpacity(0.6),
                                blurRadius: 6,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'SYSTEM MONITORING LIVE',
                          style: TextStyle(
                            color: Color(0xFF38BDF8),
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh, color: Colors.white70, size: 18),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () => _fetchStats(),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text(
                  'ZIPPO Dispatch Command',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Real-time overview of active deliveries, riders on duty, and system performance.',
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 4 Grid Metric Cards
          Row(
            children: [
              Expanded(
                child: _buildMetricCard(
                  title: 'Live Orders',
                  value: '$liveCount',
                  subtitle: 'In dispatch progress',
                  icon: Icons.delivery_dining_rounded,
                  accentColor: const Color(0xFFF59E0B),
                  onTap: () => widget.onSwitchTab?.call(1),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildMetricCard(
                  title: 'Delivered',
                  value: '$deliveredCount',
                  subtitle: 'Completed trips',
                  icon: Icons.check_circle_rounded,
                  accentColor: const Color(0xFF10B981),
                  onTap: () => widget.onSwitchTab?.call(2),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildMetricCard(
                  title: 'Active Riders',
                  value: '$onlineRiders / $totalRiders',
                  subtitle: onlineRiders == 0 ? 'All riders offline' : '$onlineRiders online on duty',
                  icon: Icons.two_wheeler_rounded,
                  accentColor: const Color(0xFF0284C7),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildMetricCard(
                  title: 'Total Revenue',
                  value: '₹$totalRevenue',
                  subtitle: 'Delivered volume',
                  icon: Icons.account_balance_wallet_rounded,
                  accentColor: const Color(0xFF8B5CF6),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Rain Mode & Delivery Fee Controls (Mobile Quick Toggle)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _rainMode ? const Color(0xFFEFF6FF) : Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: _rainMode ? const Color(0xFF93C5FD) : const Color(0xFFE2E8F0),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.03),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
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
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: _rainMode ? const Color(0xFFDBEAFE) : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            _rainMode ? Icons.thunderstorm_rounded : Icons.wb_sunny_rounded,
                            color: _rainMode ? const Color(0xFF1D4ED8) : const Color(0xFFF59E0B),
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Rain Mode & Delivery Fees',
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
                            ),
                            Text(
                              _rainMode
                                  ? 'Rain surcharge (+₹${_rainExtraCtrl.text}) active on checkout'
                                  : (_settingsLoaded ? 'Normal weather delivery pricing' : 'Syncing settings...'),
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: _rainMode ? const Color(0xFF1D4ED8) : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Switch(
                      value: _rainMode,
                      activeColor: const Color(0xFF1D4ED8),
                      onChanged: _isSavingSettings ? null : (val) => _saveAppSettings(overrideRainMode: val),
                    ),
                  ],
                ),
                const Divider(height: 18, color: Color(0xFFE2E8F0)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: _peakMode ? const Color(0xFFFEF3C7) : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.traffic_rounded,
                            color: _peakMode ? const Color(0xFFD97706) : const Color(0xFF64748B),
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Peak Time / Traffic Rush',
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
                            ),
                            Text(
                              _peakMode
                                  ? 'Traffic/rush surcharge (+₹${_peakExtraCtrl.text}) active'
                                  : 'Tap to add +₹${_peakExtraCtrl.text} traffic/rush fee',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: _peakMode ? const Color(0xFFD97706) : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Switch(
                      value: _peakMode,
                      activeColor: const Color(0xFFD97706),
                      onChanged: _isSavingSettings ? null : (val) => _saveAppSettings(overridePeakMode: val),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _rainExtraCtrl,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                        decoration: InputDecoration(
                          labelText: 'Rain +₹',
                          labelStyle: const TextStyle(fontSize: 10.5),
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: TextField(
                        controller: _peakExtraCtrl,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                        decoration: InputDecoration(
                          labelText: 'Peak +₹',
                          labelStyle: const TextStyle(fontSize: 10.5),
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: TextField(
                        controller: _lateNightExtraCtrl,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                        decoration: InputDecoration(
                          labelText: '10PM +₹',
                          labelStyle: const TextStyle(fontSize: 10.5),
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _stdFeeCtrl,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                        decoration: InputDecoration(
                          labelText: 'Std >=₹100',
                          labelStyle: const TextStyle(fontSize: 10.5),
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _below100FeeCtrl,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                        decoration: InputDecoration(
                          labelText: 'Below ₹100',
                          labelStyle: const TextStyle(fontSize: 10.5),
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _rainMode ? const Color(0xFF1D4ED8) : const Color(0xFF0F172A),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                    icon: _isSavingSettings
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.save_rounded, size: 16),
                    label: Text(
                      _isSavingSettings ? 'Saving...' : 'Save Delivery & Rain Fee',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                    onPressed: _isSavingSettings ? null : () => _saveAppSettings(),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Cash vs UPI Collections Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFECFDF5),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.payments_rounded, size: 18, color: Color(0xFF059669)),
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          "Revenue & Collections Breakdown",
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: Color(0xFF0F172A)),
                        ),
                      ],
                    ),
                    Text(
                      '₹$totalRevenue',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: Color(0xFF059669)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Text('💵', style: TextStyle(fontSize: 13)),
                                SizedBox(width: 6),
                                Text(
                                  'Cash Handover',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF92400E)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '₹${stats['cashRevenue'] ?? 0}',
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF78350F)),
                            ),
                            Text(
                              "Today: ₹${stats['todayCashRevenue'] ?? 0}",
                              style: const TextStyle(fontSize: 10, color: Color(0xFFB45309), fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFBFDBFE)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Text('📱', style: TextStyle(fontSize: 13)),
                                SizedBox(width: 6),
                                Text(
                                  'UPI Received',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF1E40AF)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '₹${stats['upiRevenue'] ?? 0}',
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF1E3A8A)),
                            ),
                            Text(
                              "Today: ₹${stats['todayUpiRevenue'] ?? 0}",
                              style: const TextStyle(fontSize: 10, color: Color(0xFF2563EB), fontWeight: FontWeight.w600),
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
          const SizedBox(height: 18),

          // Today's Performance Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.today_rounded, size: 18, color: Color(0xFF2563EB)),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      "Today's Activity",
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: Color(0xFF0F172A)),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _buildSubMetric("Today's Orders", "$todayOrders", const Color(0xFF0F172A)),
                    Container(width: 1, height: 32, color: const Color(0xFFE2E8F0)),
                    _buildSubMetric("Today's Revenue", "₹$todayRevenue", const Color(0xFF10B981)),
                    Container(width: 1, height: 32, color: const Color(0xFFE2E8F0)),
                    _buildSubMetric("All-Time Total", "$totalOrders", const Color(0xFF64748B)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Quick Navigation Shortcuts
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => widget.onSwitchTab?.call(1),
                  icon: const Icon(Icons.radar_rounded, size: 18, color: Color(0xFFF59E0B)),
                  label: const Text('Live Orders Map', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    side: const BorderSide(color: Color(0xFFFDE68A)),
                    backgroundColor: const Color(0xFFFEFCE8),
                    foregroundColor: const Color(0xFF92400E),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => widget.onSwitchTab?.call(2),
                  icon: const Icon(Icons.history_rounded, size: 18, color: Color(0xFF10B981)),
                  label: const Text('Rider History', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    side: const BorderSide(color: Color(0xFFA7F3D0)),
                    backgroundColor: const Color(0xFFECFDF5),
                    foregroundColor: const Color(0xFF065F46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => widget.onSwitchTab?.call(3),
              icon: const Icon(Icons.campaign_rounded, size: 20, color: Color(0xFF0284C7)),
              label: const Text('Push Broadcast Desk (Updates, Offers & 15-Min Alerts)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
                side: const BorderSide(color: Color(0xFFBAE6FD)),
                backgroundColor: const Color(0xFFF0F9FF),
                foregroundColor: const Color(0xFF0369A1),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
          const SizedBox(height: 24),

          // Fleet Status (Riders on Duty)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Rider Fleet Status',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
              ),
              Text(
                '${riders.length} registered',
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B), fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 10),

          if (riders.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Text('No riders registered yet.', style: TextStyle(color: Color(0xFF64748B))),
            )
          else
            ...riders.map((r) {
              final isOnline = r['isOnline'] == true;
              final name = r['name'] ?? 'Rider';
              final phone = r['phone'] ?? '';
              final totalDeliveries = r['totalDeliveries'] ?? 0;
              final totalEarnings = r['totalEarnings'] ?? 0;
              final activeTrip = r['activeTrip'] as Map<String, dynamic>?;

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isOnline ? const Color(0xFFBBEF6D).withOpacity(0.7) : const Color(0xFFE2E8F0),
                    width: isOnline ? 1.5 : 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.02),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Stack(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: isOnline ? const Color(0xFFECFDF5) : const Color(0xFFF1F5F9),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.two_wheeler_rounded,
                            color: isOnline ? const Color(0xFF059669) : const Color(0xFF94A3B8),
                            size: 22,
                          ),
                        ),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: isOnline ? const Color(0xFF10B981) : const Color(0xFF94A3B8),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                name,
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: Color(0xFF0F172A)),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: isOnline ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  isOnline ? 'ONLINE' : 'OFFLINE',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w900,
                                    color: isOnline ? const Color(0xFF15803D) : const Color(0xFF64748B),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            phone,
                            style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w500),
                          ),
                          const SizedBox(height: 4),
                          if (activeTrip != null)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFFBEB),
                                border: Border.all(color: const Color(0xFFFDE68A)),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.sync_rounded, size: 12, color: Color(0xFFD97706)),
                                  const SizedBox(width: 4),
                                  Text(
                                    'On Trip #${activeTrip['orderNumber']} (${activeTrip['status']})',
                                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF92400E)),
                                  ),
                                ],
                              ),
                            )
                          else
                            Text(
                              'Deliveries: $totalDeliveries  •  Earnings: ₹$totalEarnings',
                              style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8)),
                            ),
                        ],
                      ),
                    ),
                    if (phone.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.phone_rounded, color: Color(0xFF0284C7), size: 20),
                        onPressed: () => _callPhone(phone),
                        tooltip: 'Call Rider',
                      ),
                  ],
                ),
              );
            }).toList(),

          const SizedBox(height: 24),

          // Customer Ratings & Feedback Section with Full Details
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: const [
                  Text('⭐', style: TextStyle(fontSize: 16)),
                  SizedBox(width: 6),
                  Text(
                    'Customer Ratings & Feedback',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.star_rounded, size: 14, color: Color(0xFFD97706)),
                    const SizedBox(width: 4),
                    Text(
                      '${stats['averageRating'] ?? 5.0}★ (${feedbacks.length})',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFF92400E)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          if (feedbacks.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Text(
                'No customer feedback received yet.',
                style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
              ),
            )
          else
            ...feedbacks.map((f) {
              final rating = (f['rating'] as num?)?.toInt() ?? 5;
              final comment = f['comment'] ?? 'No comment';
              final orderNum = f['orderNumber'] ?? 'MPM-ORD';
              final customerPhone = f['customerPhone'] ?? '';
              final riderName = f['riderName'] ?? 'Rider';
              final riderPhone = f['riderPhone'] ?? '';
              final orderStatus = (f['orderStatus'] ?? 'DELIVERED').toString().toUpperCase();
              final isDelivered = orderStatus == 'DELIVERED';

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isDelivered ? const Color(0xFFE2E8F0) : const Color(0xFFFECDD3),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.02),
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
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: isDelivered ? const Color(0xFFECFDF5) : const Color(0xFFFFF1F2),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isDelivered ? const Color(0xFFA7F3D0) : const Color(0xFFFECDD3),
                                ),
                              ),
                              child: Text(
                                isDelivered ? '✅ DELIVERED' : '❌ CANCELLED',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: isDelivered ? const Color(0xFF065F46) : const Color(0xFF9F1239),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '#$orderNum',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ],
                        ),
                        // Star Rating Display
                        Row(
                          children: List.generate(5, (i) {
                            return Icon(
                              i < rating ? Icons.star_rounded : Icons.star_outline_rounded,
                              size: 16,
                              color: i < rating ? const Color(0xFFF59E0B) : const Color(0xFFCBD5E1),
                            );
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // Comment text
                    Text(
                      '"$comment"',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF1E293B),
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Divider(height: 1, color: Color(0xFFF1F5F9)),
                    const SizedBox(height: 8),
                    // Full Details: Customer & Rider Phone + Calling
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Customer: ${customerPhone.isNotEmpty ? customerPhone : "Guest"}',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Rider: $riderName ${riderPhone.isNotEmpty ? "($riderPhone)" : ""}',
                                style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        ),
                        Row(
                          children: [
                            if (customerPhone.isNotEmpty)
                              IconButton(
                                icon: const Icon(Icons.phone_rounded, color: Color(0xFF10B981), size: 18),
                                tooltip: 'Call Customer ($customerPhone)',
                                constraints: const BoxConstraints(),
                                padding: const EdgeInsets.all(6),
                                onPressed: () => _callPhone(customerPhone),
                              ),
                            if (riderPhone.isNotEmpty)
                              IconButton(
                                icon: const Icon(Icons.two_wheeler_rounded, color: Color(0xFF0284C7), size: 18),
                                tooltip: 'Call Rider ($riderPhone)',
                                constraints: const BoxConstraints(),
                                padding: const EdgeInsets.all(6),
                                onPressed: () => _callPhone(riderPhone),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }).toList(),
          const SizedBox(height: 30),
        ],
      ),
    );
  }

  Widget _buildMetricCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.02),
              blurRadius: 8,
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
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: accentColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 16, color: accentColor),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              value,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: const Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSubMetric(String label, String value, Color color) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: color),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}
