import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../../config/constants.dart';

class AdminPasswordsScreen extends StatefulWidget {
  const AdminPasswordsScreen({Key? key}) : super(key: key);

  @override
  State<AdminPasswordsScreen> createState() => _AdminPasswordsScreenState();
}

class _AdminPasswordsScreenState extends State<AdminPasswordsScreen> {
  bool _loading = true;
  String? _error;
  String _search = '';
  List<Map<String, dynamic>> _shops = [];
  List<Map<String, dynamic>> _riders = [];

  @override
  void initState() {
    super.initState();
    _loadPasswords();
  }

  Future<void> _loadPasswords() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final uri = Uri.parse('${AppConstants.apiBaseUrl}/admin/passwords');
      final res = await http
          .get(uri, headers: {'x-admin-password': AppConstants.adminMasterPassword})
          .timeout(const Duration(seconds: 10));
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 200 && data['success'] == true) {
        setState(() {
          _shops = List<Map<String, dynamic>>.from(data['shops'] ?? []);
          _riders = List<Map<String, dynamic>>.from(data['riders'] ?? []);
          _loading = false;
        });
      } else {
        setState(() {
          _error = data['message']?.toString() ?? 'Failed to load passwords';
          _loading = false;
        });
      }
    } catch (e) {
      setState(() {
        _error = 'Network error: $e';
        _loading = false;
      });
    }
  }

  void _copyCredential(String label, String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied: $text'),
        backgroundColor: const Color(0xFF059669),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = _search.trim().toLowerCase();
    final filteredShops = _shops.where((s) {
      if (q.isEmpty) return true;
      final name = (s['name'] ?? '').toString().toLowerCase();
      final cat = (s['category'] ?? '').toString().toLowerCase();
      final user = (s['username'] ?? '').toString().toLowerCase();
      return name.contains(q) || cat.contains(q) || user.contains(q);
    }).toList();

    final Map<String, List<Map<String, dynamic>>> grouped = {};
    for (final s in filteredShops) {
      final cat = (s['category'] ?? 'Other').toString();
      grouped.putIfAbsent(cat, () => []).add(s);
    }
    final cats = grouped.keys.toList()..sort();

    return RefreshIndicator(
      onRefresh: _loadPasswords,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: TextField(
              onChanged: (v) => setState(() => _search = v),
              decoration: const InputDecoration(
                icon: Icon(Icons.search_rounded, color: Color(0xFF64748B), size: 20),
                hintText: 'Search shop, category, or username...',
                hintStyle: TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                border: InputBorder.none,
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF1F2),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFFECDD3)),
              ),
              child: Text(_error!, style: const TextStyle(color: Color(0xFFBE123C), fontWeight: FontWeight.bold)),
            )
          else ...[
            ...cats.map((cat) {
              final items = grouped[cat]!;
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: const BoxDecoration(
                        color: Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.vertical(top: Radius.circular(15)),
                        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            cat.toUpperCase(),
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF0F172A),
                              letterSpacing: 0.5,
                            ),
                          ),
                          Text(
                            '${items.length} shops',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    ),
                    ...items.map((s) {
                      final pwd = (s['password'] ?? '').toString();
                      final uname = (s['username'] ?? '').toString();
                      return ListTile(
                        dense: true,
                        title: Text(
                          (s['name'] ?? '').toString(),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                        ),
                        subtitle: Text(
                          'User: $uname',
                          style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                        ),
                        trailing: InkWell(
                          onTap: () => _copyCredential('${s['name']} Password', pwd),
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE0F2FE),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFFBAE6FD)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  pwd,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF0369A1),
                                  ),
                                ),
                                const SizedBox(width: 5),
                                const Icon(Icons.copy_rounded, size: 13, color: Color(0xFF0369A1)),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              );
            }),
            if (_riders.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: const BoxDecoration(
                        color: Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.vertical(top: Radius.circular(15)),
                        border: Border(bottom: BorderSide(color: Color(0xFFBBF7D0))),
                      ),
                      child: Text(
                        'RIDERS (${_riders.length})',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF15803D),
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                    ..._riders.map((r) {
                      final pwd = (r['password'] ?? '').toString();
                      return ListTile(
                        dense: true,
                        title: Text(
                          (r['name'] ?? '').toString(),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text((r['phone'] ?? '').toString(), style: const TextStyle(fontSize: 11.5)),
                        trailing: InkWell(
                          onTap: () => _copyCredential('${r['name']} Passcode', pwd),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDCFCE7),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              pwd,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF15803D),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
