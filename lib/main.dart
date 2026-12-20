import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'developer_photo.dart';
import 'ui/premium_feedback.dart';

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

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..forward();
  late final AnimationController _float = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600))
    ..repeat(reverse: true);
  late final AnimationController _bar = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2200))
    ..forward();

  @override
  void dispose() {
    _pop.dispose();
    _float.dispose();
    _bar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scale = CurvedAnimation(parent: _pop, curve: Curves.elasticOut);
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFDBEAFE), Colors.white],
          ),
        ),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedBuilder(
              animation: Listenable.merge([_pop, _float]),
              builder: (_, child) => Transform.translate(
                offset: Offset(0, -8 * _float.value),
                child: Transform.scale(scale: scale.value, child: child),
              ),
              child: Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [_blue, _sky]),
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                        color: _blue.withValues(alpha: .45),
                        blurRadius: 32,
                        offset: const Offset(0, 16))
                  ],
                ),
                child: const Center(
                    child: Text('Y',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 50,
                            fontWeight: FontWeight.w900))),
              ),
            ),
            const SizedBox(height: 26),
            FadeTransition(
              opacity: _pop,
              child: const Column(children: [
                Text('Yuta Pay',
                    style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF0F172A))),
                SizedBox(height: 6),
                Text('Payment SMS, auto verified',
                    style: TextStyle(color: Color(0xFF64748B), fontSize: 14)),
              ]),
            ),
            const SizedBox(height: 42),
            SizedBox(
              width: 180,
              child: AnimatedBuilder(
                animation: _bar,
                builder: (_, __) => ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: _bar.value,
                    minHeight: 6,
                    backgroundColor: const Color(0xFFDBEAFE),
                    valueColor: const AlwaysStoppedAnimation(_blue),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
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
  bool splashDone = false;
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
    Future.delayed(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => splashDone = true);
    });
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

  void _toast(String m, {ToastType type = ToastType.info}) {
    if (!mounted) return;
    PremiumToast.show(context, m, type: type);
  }

  @override
  Widget build(BuildContext context) {
    if (loading || !splashDone) {
      return const SplashScreen();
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
    final pages = [_dashboard(), _pendingPage(), _historyPage(), _developerPage()];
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
          NavigationDestination(
              icon: Icon(Icons.code_outlined),
              selectedIcon: Icon(Icons.code),
              label: 'Developer'),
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
                          _toast('Sync done', type: ToastType.success);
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
    final approve = decision == 'approved';
    final ok = await PremiumDialog.confirm(
      context,
      title: approve ? 'Approve payment?' : 'Reject payment?',
      message: approve
          ? 'Ei payment ti approve kora hobe.'
          : 'Ei payment ti cancel kora hobe. Ei kaj undo kora jabe na.',
      confirmLabel: approve ? 'Approve' : 'Reject',
      icon: approve ? Icons.verified_rounded : Icons.cancel_rounded,
      destructive: !approve,
    );
    if (!ok) return;
    try {
      final r = await api
          .call('pending-payment-decision', {'ref': ref, 'decision': decision});
      final success = Api.ok(r['status']);
      _toast(success
          ? 'Done'
          : (r['message'] ?? 'Permission nai').toString(),
          type: success ? ToastType.success : ToastType.error);
      await _refresh();
    } catch (_) {
      _toast('Network error', type: ToastType.error);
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

  Widget _developerPage() {
    Widget row(IconData icon, String label, String value) => InkWell(
          onTap: () async {
            await Clipboard.setData(ClipboardData(text: value));
            _toast('Copied: $value', type: ToastType.success);
          },
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFDBEAFE))),
            child: Row(children: [
              Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(13)),
                  child: Icon(icon, color: _blue)),
              const SizedBox(width: 14),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(label,
                        style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1)),
                    Text(value,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 15)),
                  ])),
              const Icon(Icons.copy, size: 18, color: Color(0xFF94A3B8)),
            ]),
          ),
        );
    return ListView(padding: const EdgeInsets.fromLTRB(22, 54, 22, 30), children: [
      TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 800),
        curve: Curves.elasticOut,
        builder: (_, v, child) => Transform.scale(scale: v, child: child),
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(colors: [_blue, _sky]),
                boxShadow: [
                  BoxShadow(
                      color: _blue.withValues(alpha: .4),
                      blurRadius: 28,
                      offset: const Offset(0, 14))
                ]),
            child: CircleAvatar(
              radius: 58,
              backgroundColor: Colors.white,
              backgroundImage:
                  MemoryImage(base64Decode(developerPhotoBase64)),
            ),
          ),
        ),
      ),
      const SizedBox(height: 20),
      const Center(
          child: Text('YUTA',
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900))),
      const Center(
          child: Text('Developer · Yuta Pay',
              style: TextStyle(color: Color(0xFF64748B)))),
      const SizedBox(height: 26),
      row(Icons.send, 'TELEGRAM', 'https://t.me/yuta_005'),
      const SizedBox(height: 12),
      row(Icons.language, 'WEBSITE', 'https://yutadev.cv'),
      const SizedBox(height: 12),
      row(Icons.info_outline, 'APP VERSION', 'Yuta Pay 1.0.0'),
      const SizedBox(height: 22),
      const Center(
          child: Text('Made with care by YUTA',
              style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12))),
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
  final _url = TextEditingController();
  final _path = TextEditingController(text: '/admin');
  final _code = TextEditingController();
  bool _busy = false;
  bool _scan = false;

  InputDecoration _dec(String label, IconData icon, String hint) =>
      InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, color: _blue),
        filled: true,
        fillColor: const Color(0xFFF8FBFF),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFDBEAFE))),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFDBEAFE))),
      );

  void _toast(String m, {ToastType type = ToastType.info}) {
    if (!mounted) return;
    PremiumToast.show(context, m, type: type);
  }

  Future<void> _pair(String base, String adminPath, String otp) async {
    if (_busy) return;
    var b = base.trim();
    if (b.isEmpty || otp.trim().isEmpty) {
      _toast('Gateway URL ar pairing code daw', type: ToastType.error);
      return;
    }
    if (!b.startsWith('http')) b = 'https://$b';
    b = b.replaceAll(RegExp(r'/+$'), '');
    var p = adminPath.trim();
    if (p.isNotEmpty && !p.startsWith('/')) p = '/$p';
    setState(() => _busy = true);
    try {
      widget.api.endpoint = '$b$p';
      widget.api.token = '';
      final r = await widget.api.call('login', {
        'onetimepassword': otp.trim(),
        'name': 'Yuta Pay',
        'model': 'Android',
        'android_level': '',
        'app_version': '1.0.0',
        'device_info': 'Yuta Pay 1.0.0',
      });
      final token = (r['token'] ?? '').toString();
      if (Api.ok(r['status']) && token.isNotEmpty) {
        widget.api.token = token;
        _toast('Paired successfully', type: ToastType.success);
        await widget.onPaired();
      } else {
        widget.api.endpoint = '';
        _toast((r['message'] ?? 'Pairing failed, notun code naw').toString(),
            type: ToastType.error);
      }
    } catch (_) {
      widget.api.endpoint = '';
      _toast('Server-e connect holo na, URL check koro', type: ToastType.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onQr(String raw) {
    final parts = raw.split('----');
    if (parts.length >= 3) {
      setState(() => _scan = false);
      _pair(parts[0], parts[1], parts[2]);
    } else {
      _toast('QR ta thik nai', type: ToastType.error);
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _path.dispose();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_scan) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('QR Scan'),
          leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => setState(() => _scan = false)),
        ),
        body: MobileScanner(
          onDetect: (capture) {
            for (final barcode in capture.barcodes) {
              final raw = barcode.rawValue;
              if (raw != null && raw.isNotEmpty) {
                _onQr(raw);
                break;
              }
            }
          },
        ),
      );
    }
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFDBEAFE), Colors.white],
          ),
        ),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(26, 44, 26, 30),
            children: [
              Center(
                child: Container(
                  width: 82,
                  height: 82,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [_blue, _sky]),
                    borderRadius: BorderRadius.circular(25),
                    boxShadow: [
                      BoxShadow(
                          color: _blue.withValues(alpha: .42),
                          blurRadius: 30,
                          offset: const Offset(0, 15))
                    ],
                  ),
                  child: const Center(
                      child: Text('Y',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 42,
                              fontWeight: FontWeight.w900))),
                ),
              ),
              const SizedBox(height: 20),
              const Center(
                  child: Text('Yuta Pay',
                      style: TextStyle(
                          fontSize: 30, fontWeight: FontWeight.w900))),
              const Center(
                  child: Text('Login kore gateway-r sathe connect koro',
                      style: TextStyle(color: Color(0xFF64748B)))),
              const SizedBox(height: 30),
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xFFDBEAFE)),
                  boxShadow: [
                    BoxShadow(
                        color: _blue.withValues(alpha: .1),
                        blurRadius: 26,
                        offset: const Offset(0, 12))
                  ],
                ),
                child: Column(children: [
                  TextField(
                      controller: _url,
                      keyboardType: TextInputType.url,
                      decoration: _dec('Gateway URL', Icons.language,
                          'https://pay.example.com')),
                  const SizedBox(height: 14),
                  TextField(
                      controller: _path,
                      decoration:
                          _dec('Admin path', Icons.admin_panel_settings, '/admin')),
                  const SizedBox(height: 14),
                  TextField(
                      controller: _code,
                      keyboardType: TextInputType.number,
                      decoration: _dec('Pairing code', Icons.key_outlined,
                          'Admin panel theke code naw')),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _pair(_url.text, _path.text, _code.text),
                      icon: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2.4, color: Colors.white))
                          : const Icon(Icons.login),
                      label: const Text('Pair & Login'),
                      style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 17),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16))),
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => setState(() => _scan = true),
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('QR Scan kore Pair koro'),
                      style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16))),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 20),
              const Center(
                  child: Text(
                      'Pairing code gateway admin panel-er Devices page theke paba',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5))),
            ],
          ),
        ),
      ),
    );
  }
}
