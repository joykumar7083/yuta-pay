import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';

const _channel = MethodChannel('yuta_pay/native');
const _blue = Color(0xFF2563EB);
const _deep = Color(0xFF1E3A8A);
const _sky = Color(0xFF38BDF8);

void main() => runApp(const YutaPayApp());

class Api {
  String endpoint = '';
  String token = '';
  bool get paired => endpoint.isNotEmpty && token.isNotEmpty;

  Future<Map<String, dynamic>> call(String action,
      [Map<String, String> fields = const {}]) async {
    final res = await http
        .post(Uri.parse(endpoint),
            body: {'action-companion': action, 'token': token, ...fields})
        .timeout(const Duration(seconds: 20));
    final data = jsonDecode(res.body);
    return data is Map<String, dynamic> ? data : {'status': false};
  }

  static bool ok(dynamic v) => v == true || v == 'true' || v == 1;
}

class YutaPayApp extends StatelessWidget {
  const YutaPayApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Yuta Pay',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: _blue),
          scaffoldBackgroundColor: const Color(0xFFF4F8FF),
          fontFamily: 'Roboto',
        ),
        home: const HomePage(),
      );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with SingleTickerProviderStateMixin {
  final api = Api();
  bool loading = true;
  bool online = false;
  bool monitoring = false;
  int tab = 0;
  Map<String, dynamic> account = {};
  List<dynamic> pending = [];
  List<dynamic> records = [];
  Timer? _timer;
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600))
    ..repeat(reverse: true);

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => _heartbeat());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final cfg = await _channel.invokeMapMethod<String, dynamic>('getConfig');
      api.endpoint = (cfg?['endpoint'] ?? '').toString();
      api.token = (cfg?['token'] ?? '').toString();
      monitoring = cfg?['monitoring'] == true;
    } catch (_) {}
    if (mounted) setState(() => loading = false);
    if (api.paired) {
      await _heartbeat();
      await _refresh();
    }
  }

  Future<void> _saveConfig() async {
    await _channel.invokeMethod('setConfig', {
      'endpoint': api.endpoint,
      'token': api.token,
      'monitoring': monitoring,
    });
  }

  Future<void> _heartbeat() async {
    if (!api.paired) return;
    try {
      final r = await api.call('heartbeat', {'app_version': '1.0.0'});
      if (mounted) setState(() => online = Api.ok(r['status']));
      if (r['code'] == 'invalid_token') {
        api.token = '';
        monitoring = false;
        await _saveConfig();
        if (mounted) setState(() {});
      }
    } catch (_) {
      if (mounted) setState(() => online = false);
    }
  }

  Future<void> _refresh() async {
    if (!api.paired) return;
    try {
      final a = await api.call('account-information');
      final p = await api.call('pending-payments', {'page': '1'});
      final rec = await _channel.invokeListMethod<dynamic>('records');
      if (!mounted) return;
      setState(() {
        account = a;
        final list = p['data'] ?? p['payments'] ?? p['pending'] ?? [];
        pending = list is List ? list : [];
        records = rec ?? [];
      });
    } catch (_) {}
  }

  Future<void> _toggleMonitoring(bool v) async {
    if (v) {
      final granted =
          await _channel.invokeMethod<bool>('requestSmsPermission') ?? false;
      if (!granted) {
        _toast('SMS permission lagbe');
        return;
      }
    }
    setState(() => monitoring = v);
    await _saveConfig();
    if (v) await _channel.invokeMethod('syncNow');
    _toast(v ? 'Monitoring ON' : 'Monitoring OFF');
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(m),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))));
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!api.paired) {
      return PairPage(api: api, onPaired: () async {
        monitoring = true;
        await _saveConfig();
        await _channel.invokeMethod('requestSmsPermission');
        setState(() {});
        await _heartbeat();
        await _refresh();
      });
    }
    final pages = [_dashboard(), _pendingPage(), _historyPage()];
    return Scaffold(
      body: AnimatedSwitcher(
          duration: const Duration(milliseconds: 350), child: pages[tab]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) {
          setState(() => tab = i);
          _refresh();
        },
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Home'),
          NavigationDestination(
              icon: Icon(Icons.pending_actions_outlined),
              selectedIcon: Icon(Icons.pending_actions),
              label: 'Pending'),
          NavigationDestination(
              icon: Icon(Icons.history), label: 'History'),
        ],
      ),
    );
  }

  Widget _header() {
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 54, 22, 26),
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [_deep, _blue, _sky]),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(30)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 50, height: 50,
            decoration: BoxDecoration(
                color: Colors.white.withOpacity(.18),
                borderRadius: BorderRadius.circular(16)),
            child: const Icon(Icons.account_balance_wallet,
                color: Colors.white, size: 28),
          ),
          const SizedBox(width: 14),
          const Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('Yuta Pay',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w900)),
                Text('Profess0rPay SMS Companion',
                    style: TextStyle(color: Colors.white70, fontSize: 12)),
              ])),
          AnimatedBuilder(
            animation: _pulse,
            builder: (_, __) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                  color: Colors.white.withOpacity(.16),
                  borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                    width: 9, height: 9,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: online
                            ? Colors.greenAccent.withOpacity(.55 + .45 * _pulse.value)
                            : Colors.redAccent)),
                const SizedBox(width: 7),
                Text(online ? 'Online' : 'Offline',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: 22),
        Text((account['fullname'] ?? account['name'] ?? 'Connected device').toString(),
            style: const TextStyle(color: Colors.white70, fontSize: 13)),
        Text(api.endpoint.replaceAll(RegExp(r'^https?://'), ''),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
      ]),
    );
  }

  Widget _stat(String label, dynamic value, IconData icon) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                  color: _blue.withOpacity(.08),
                  blurRadius: 18,
                  offset: const Offset(0, 8))
            ]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: _blue, size: 22),
          const SizedBox(height: 10),
          Text('${value ?? 0}',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
          Text(label,
              style: const TextStyle(color: Colors.blueGrey, fontSize: 12)),
        ]),
      ),
    );
  }

  Widget _dashboard() {
    return RefreshIndicator(
      onRefresh: () async {
        await _heartbeat();
        await _refresh();
      },
      child: ListView(
        key: const ValueKey('home'),
        padding: EdgeInsets.zero,
        children: [
          _header(),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 600),
                builder: (_, v, child) => Opacity(
                    opacity: v,
                    child: Transform.translate(
                        offset: Offset(0, 24 * (1 - v)), child: child)),
                child: Row(children: [
                  _stat('Stored SMS', account['stored'] ?? account['stored_count'],
                      Icons.sms_outlined),
                  const SizedBox(width: 12),
                  _stat('Used', account['used'] ?? account['used_count'],
                      Icons.check_circle_outline),
                  const SizedBox(width: 12),
                  _stat('Errors', account['error'] ?? account['error_count'],
                      Icons.error_outline),
                ]),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [
                      BoxShadow(
                          color: _blue.withOpacity(.08),
                          blurRadius: 18,
                          offset: const Offset(0, 8))
                    ]),
                child: Row(children: [
                  Container(
                      width: 48, height: 48,
                      decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(15)),
                      child: const Icon(Icons.radar, color: _blue)),
                  const SizedBox(width: 14),
                  const Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text('SMS Monitoring',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w800)),
                        Text('Payment SMS auto gateway-te jabe',
                            style: TextStyle(
                                color: Colors.blueGrey, fontSize: 12.5)),
                      ])),
                  Switch(value: monitoring, onChanged: _toggleMonitoring),
                ]),
              ),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                    child: FilledButton.icon(
                        onPressed: () async {
                          await _channel.invokeMethod('syncNow');
                          await _refresh();
                          _toast('Sync done');
                        },
                        icon: const Icon(Icons.sync),
                        label: const Text('Sync now'),
                        style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16))))),
                const SizedBox(width: 12),
                Expanded(
                    child: OutlinedButton.icon(
                        onPressed: () async {
                          api.token = '';
                          monitoring = false;
                          await _saveConfig();
                          setState(() {});
                        },
                        icon: const Icon(Icons.link_off),
                        label: const Text('Unpair'),
                        style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16))))),
              ]),
              const SizedBox(height: 18),
              const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Recent SMS',
                      style:
                          TextStyle(fontSize: 17, fontWeight: FontWeight.w900))),
              const SizedBox(height: 10),
              if (records.isEmpty)
                const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Text('Ekhono kono payment SMS ashe nai',
                        style: TextStyle(color: Colors.blueGrey))),
              ...records.take(8).map((r) => _recordTile(r)),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _recordTile(dynamic r) {
    final m = Map<String, dynamic>.from(r as Map);
    final synced = m['synced'] == true;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(15),
      decoration:
          BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
      child: Row(children: [
        CircleAvatar(
            backgroundColor: const Color(0xFFEFF6FF),
            child: Icon(synced ? Icons.cloud_done : Icons.cloud_upload,
                color: _blue, size: 20)),
        const SizedBox(width: 13),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${m['sender']}',
              style: const TextStyle(fontWeight: FontWeight.w800)),
          Text('${m['body']}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.blueGrey, fontSize: 12.5)),
        ])),
        Text(synced ? 'Sent' : 'Queued',
            style: TextStyle(
                color: synced ? Colors.green : Colors.orange,
                fontWeight: FontWeight.w800,
                fontSize: 12)),
      ]),
    );
  }

  Widget _pendingPage() {
    return Column(key: const ValueKey('pending'), children: [
      _header(),
      Expanded(
        child: pending.isEmpty
            ? const Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.pending_actions, size: 54, color: _blue),
                SizedBox(height: 12),
                Text('Pending payment nai',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ]))
            : ListView.builder(
                padding: const EdgeInsets.all(20),
                itemCount: pending.length,
                itemBuilder: (_, i) {
                  final p = Map<String, dynamic>.from(pending[i] as Map);
                  final ref = (p['ref'] ?? p['reference'] ?? p['id'] ?? '').toString();
                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(17),
                    decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20)),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('৳${p['amount'] ?? ''}',
                              style: const TextStyle(
                                  fontSize: 22, fontWeight: FontWeight.w900)),
                          Text(
                              '${p['payment_method'] ?? p['method'] ?? ''} · $ref',
                              style: const TextStyle(color: Colors.blueGrey)),
                          const SizedBox(height: 14),
                          Row(children: [
                            Expanded(
                                child: FilledButton.icon(
                                    onPressed: () => _decide(ref, 'approved'),
                                    icon: const Icon(Icons.check),
                                    label: const Text('Approve'))),
                            const SizedBox(width: 10),
                            Expanded(
                                child: OutlinedButton.icon(
                                    onPressed: () => _decide(ref, 'canceled'),
                                    icon: const Icon(Icons.close),
                                    label: const Text('Reject'))),
                          ]),
                        ]),
                  );
                }),
      ),
    ]);
  }

  Future<void> _decide(String ref, String decision) async {
    try {
      final r = await api
          .call('pending-payment-decision', {'ref': ref, 'decision': decision});
      _toast(Api.ok(r['status'])
          ? 'Done'
          : (r['message'] ?? 'Permission nai').toString());
      await _refresh();
    } catch (_) {
      _toast('Network error');
    }
  }

  Widget _historyPage() {
    return Column(key: const ValueKey('history'), children: [
      _header(),
      Expanded(
          child: records.isEmpty
              ? const Center(child: Text('History khali'))
              : ListView(
                  padding: const EdgeInsets.all(20),
                  children: records.map((r) => _recordTile(r)).toList())),
    ]);
  }
}

class PairPage extends StatefulWidget {
  final Api api;
  final Future<void> Function() onPaired;
  const PairPage({super.key, required this.api, required this.onPaired});
  @override
  State<PairPage> createState() => _PairPageState();
}

class _PairPageState extends State<PairPage> {
  final url = TextEditingController();
  final path = TextEditingController(text: '/admin');
  final code = TextEditingController();
  bool busy = false;

  Future<void> _pair(String base, String adminPath, String otp) async {
    setState(() => busy = true);
    try {
      var b = base.trim().replaceAll(RegExp(r'/+$'), '');
      if (!b.startsWith('http')) b = 'https://$b';
      var p = adminPath.trim();
      if (!p.startsWith('/')) p = '/$p';
      widget.api.endpoint = '$b$p';
      widget.api.token = '';
      final r = await widget.api.call('login', {
        'onetimepassword': otp.trim(),
        'name': 'Yuta Pay',
        'model': 'Android',
        'android_level': '0',
        'app_version': '1.0.0',
        'device_info': 'Yuta Pay companion',
      });
      if (Api.ok(r['status']) && (r['token'] ?? '').toString().isNotEmpty) {
        widget.api.token = r['token'].toString();
        await widget.onPaired();
      } else {
        _msg((r['message'] ?? 'Pairing failed, fresh code daw').toString());
      }
    } catch (_) {
      _msg('Server-e connect holo na, URL check koro');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _msg(String m) => ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(m), behavior: SnackBarBehavior.floating));

  Future<void> _scan() async {
    final result = await Navigator.push<String>(
        context, MaterialPageRoute(builder: (_) => const ScanPage()));
    if (result == null) return;
    final parts = result.split('----');
    if (parts.length >= 3) {
      await _pair(parts[0], parts[1], parts[2]);
    } else {
      _msg('QR format thik nai');
    }
  }

  InputDecoration _dec(String label, IconData icon, String hint) =>
      InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, color: _blue),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListView(padding: EdgeInsets.zero, children: [
        Container(
          padding: const EdgeInsets.fromLTRB(24, 70, 24, 40),
          decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [_deep, _blue, _sky]),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(36))),
          child: Column(children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: .6, end: 1),
              duration: const Duration(milliseconds: 700),
              curve: Curves.elasticOut,
              builder: (_, v, child) => Transform.scale(scale: v, child: child),
              child: Container(
                  width: 84, height: 84,
                  decoration: BoxDecoration(
                      color: Colors.white.withOpacity(.18),
                      borderRadius: BorderRadius.circular(26)),
                  child: const Icon(Icons.account_balance_wallet,
                      color: Colors.white, size: 46)),
            ),
            const SizedBox(height: 18),
            const Text('Yuta Pay',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    fontWeight: FontWeight.w900)),
            const Text('Login kore gateway-r sathe connect koro',
                style: TextStyle(color: Colors.white70)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(22),
          child: Column(children: [
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                  onPressed: busy ? null : _scan,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('QR Scan kore login koro'),
                  style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 17),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(17)))),
            ),
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Row(children: [
                  Expanded(child: Divider()),
                  Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Text('ba manual',
                          style: TextStyle(color: Colors.blueGrey))),
                  Expanded(child: Divider()),
                ])),
            TextField(
                controller: url,
                keyboardType: TextInputType.url,
                decoration: _dec('Gateway URL', Icons.language,
                    'https://pay.example.com')),
            const SizedBox(height: 12),
            TextField(
                controller: path,
                decoration: _dec('Admin path', Icons.admin_panel_settings, '/admin')),
            const SizedBox(height: 12),
            TextField(
                controller: code,
                keyboardType: TextInputType.number,
                maxLength: 10,
                decoration:
                    _dec('Pairing code (10 digit)', Icons.pin, '1234567890')),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                  onPressed: busy
                      ? null
                      : () => _pair(url.text, path.text, code.text),
                  icon: busy
                      ? const SizedBox(
                          width: 18, height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.link),
                  label: const Text('Login / Pair Device'),
                  style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 17),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(17)))),
            ),
            const SizedBox(height: 16),
            const Text(
                'Admin panel > Devices theke QR / pairing code paba. Code karo sathe share koro na.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.blueGrey, fontSize: 12.5)),
          ]),
        ),
      ]),
    );
  }
}

class ScanPage extends StatelessWidget {
  const ScanPage({super.key});
  @override
  Widget build(BuildContext context) {
    bool done = false;
    return Scaffold(
      appBar: AppBar(title: const Text('QR Scan')),
      body: MobileScanner(onDetect: (capture) {
        if (done) return;
        final v = capture.barcodes.firstOrNull?.rawValue;
        if (v != null && v.isNotEmpty) {
          done = true;
          Navigator.pop(context, v);
        }
      }),
    );
  }
}
