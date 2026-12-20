import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:image_picker/image_picker.dart';
import 'developer_photo.dart';
import 'logo.dart';

const _channel = MethodChannel('yuta_pay/native');
const _blue = Color(0xFF2563EB);
const _deep = Color(0xFF1E3A8A);
const _sky = Color(0xFF38BDF8);

class StatusStyle {
  final String label; final Color fg; final Color bg; final IconData icon;
  const StatusStyle(this.label, this.fg, this.bg, this.icon);
}

final themeMode = ValueNotifier<ThemeMode>(ThemeMode.system);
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
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
        valueListenable: themeMode,
        builder: (_, mode, __) => MaterialApp(
          title: 'Yuta Pay',
          debugShowCheckedModeBanner: false,
          themeMode: mode,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(seedColor: _blue),
            scaffoldBackgroundColor: const Color(0xFFF4F8FF),
            cardColor: Colors.white,
            fontFamily: 'Roboto',
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            colorScheme: ColorScheme.fromSeed(
                seedColor: _blue, brightness: Brightness.dark),
            scaffoldBackgroundColor: const Color(0xFF0B1220),
            cardColor: const Color(0xFF131E33),
            fontFamily: 'Roboto',
          ),
          home: const HomePage(),
        ),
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
                width: 118,
                height: 118,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: [
                    BoxShadow(
                        color: _blue.withValues(alpha: .4),
                        blurRadius: 36,
                        offset: const Offset(0, 18))
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(30),
                  child: Image.memory(base64Decode(logoBase64),
                      fit: BoxFit.cover),
                ),
              ),
            ),
            const SizedBox(height: 26),
            FadeTransition(
              opacity: _pop,
              child: const Text('Payment SMS, auto verified',
                  style: TextStyle(color: Color(0xFF64748B), fontSize: 14)),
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
  String smsFilter = 'All';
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
        _toast('SMS permission is required');
        return;
      }
    }
    setState(() => monitoring = v);
    await _saveConfig();
    if (v) await _channel.invokeMethod('syncNow');
    _toast(v ? 'Monitoring on' : 'Monitoring off');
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
    final pages = [_dashboard(), _storedPage(), _errorsPage(), _pendingPage(), _developerPage()];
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
              icon: Icon(Icons.sms_outlined),
              selectedIcon: Icon(Icons.sms),
              label: 'Stored'),
          NavigationDestination(
              icon: Icon(Icons.error_outline),
              selectedIcon: Icon(Icons.error),
              label: 'Errors'),
          NavigationDestination(
              icon: Icon(Icons.pending_actions_outlined),
              selectedIcon: Icon(Icons.pending_actions),
              label: 'Pending'),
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
      padding: const EdgeInsets.fromLTRB(20, 48, 20, 22),
      decoration: const BoxDecoration(
        gradient: LinearGradient(colors: [_deep, _blue, _sky]),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(30)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 46, height: 46,
            decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha:.18), blurRadius:12, offset:const Offset(0,6))]),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.memory(base64Decode(logoBase64), fit: BoxFit.cover),
            ),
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
          ValueListenableBuilder<ThemeMode>(
            valueListenable: themeMode,
            builder: (_, mode, __) => IconButton(
              onPressed: () => themeMode.value =
                  mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark,
              icon: Icon(
                  mode == ThemeMode.dark
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined,
                  color: Colors.white),
            ),
          ),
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
        const SizedBox(height: 16),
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


  int _count(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toInt();
    if (v is List) return v.length;
    if (v is Map) {
      for (final k in ['count','total','stored_count','used_count','error_count','value']) {
        if (v[k] != null) return _count(v[k]);
      }
      return 0;
    }
    final m = RegExp(r'-?\d+').firstMatch(v.toString());
    return m == null ? 0 : int.tryParse(m.group(0)!) ?? 0;
  }

  List<Map<String, dynamic>> get _serverSms {
    final out = <Map<String, dynamic>>[];
    final seen = <String>{};
    void addList(dynamic v, String fallbackStatus) {
      if (v is! List) return;
      for (final e in v) {
        if (e is! Map) continue;
        final m = Map<String, dynamic>.from(e);
        m['status'] = (m['status'] ?? fallbackStatus).toString();
        final key = '${m['id'] ?? ''}|${m['message'] ?? m['body'] ?? ''}';
        if (seen.add(key)) out.add(m);
      }
    }
    final data = account['data'];
    if (data is Map) {
      addList(data['used'], 'used');
      addList(data['stored'], 'unused');
      addList(data['unused'], 'unused');
      addList(data['error'], 'error');
      addList(data['sms'], 'unused');
      addList(data['list'], 'unused');
    }
    addList(account['used'], 'used');
    addList(account['stored'], 'unused');
    addList(account['unused'], 'unused');
    addList(account['error'], 'error');
    addList(account['sms'], 'unused');
    addList(account['list'], 'unused');
    addList(account['records'], 'unused');
    if (data is List) addList(data, 'unused');
    return out;
  }

  int _statCount(String key) {
    final data = account['data'];
    var v = account[key] ?? account['${key}_count'];
    if (v == null && data is Map) v = data[key] ?? data['${key}_count'];
    if (v == null && key == 'stored') {
      return _serverSms.length;
    }
    return _count(v);
  }

  StatusStyle _statusStyle(String raw) {
    final s = raw.toLowerCase();
    if (s.contains('used') && !s.contains('unused')) {
      return StatusStyle('Used', const Color(0xFF15803D), const Color(0xFFDCFCE7), Icons.check_circle);
    }
    if (s.contains('error') || s.contains('fail') || s.contains('reject')) {
      return StatusStyle('Error', const Color(0xFFB91C1C), const Color(0xFFFEE2E2), Icons.error);
    }
    if (s.contains('pending') || s.contains('queue') || s.contains('await')) {
      return StatusStyle('Pending', const Color(0xFFB45309), const Color(0xFFFEF3C7), Icons.schedule);
    }
    if (s.contains('sent') || s.contains('sync')) {
      return StatusStyle('Sent', const Color(0xFF15803D), const Color(0xFFDCFCE7), Icons.cloud_done);
    }
    return StatusStyle('Unused', _blue, const Color(0xFFDBEAFE), Icons.mark_email_unread_outlined);
  }

  Widget _badge(String raw) {
    final st = _statusStyle(raw);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: st.bg, borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(st.icon, size: 13, color: st.fg),
        const SizedBox(width: 4),
        Text(st.label, style: TextStyle(color: st.fg, fontSize: 11.5, fontWeight: FontWeight.w800)),
      ]),
    );
  }

  Widget _stat(String label, dynamic value, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
        decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFE2E8F0)),
            boxShadow: [
              BoxShadow(color: color.withValues(alpha: .10), blurRadius: 18, offset: const Offset(0, 8))
            ]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 36, height: 36,
            decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(11)),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(height: 12),
          Text('${_count(value)}',
              maxLines: 1,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
          const SizedBox(height: 2),
          Text(label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF64748B), fontSize: 11.5, fontWeight: FontWeight.w600)),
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
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                    color: online ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Icon(online ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                      size: 18,
                      color: online ? const Color(0xFF15803D) : const Color(0xFFB91C1C)),
                  const SizedBox(width: 9),
                  Expanded(
                      child: Text(
                          online
                              ? 'SMS sync is active and connected'
                              : 'SMS sync is offline. Check your connection.',
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: online
                                  ? const Color(0xFF14532D)
                                  : const Color(0xFF7F1D1D)))),
                ]),
              ),
              const SizedBox(height: 14),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 600),
                builder: (_, v, child) => Opacity(
                    opacity: v,
                    child: Transform.translate(
                        offset: Offset(0, 24 * (1 - v)), child: child)),
                child: Row(children: [
                  _stat('Stored SMS', _statCount('stored'), Icons.sms_outlined, _blue),
                  const SizedBox(width: 12),
                  _stat('Used', _statCount('used'), Icons.check_circle_outline, const Color(0xFF16A34A)),
                  const SizedBox(width: 12),
                  _stat('Errors', _statCount('error'), Icons.error_outline, const Color(0xFFDC2626)),
                ]),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                    color: Theme.of(context).cardColor,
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
                        Text('Payment SMS is sent to the gateway automatically',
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
              if (_serverSms.isEmpty && records.isEmpty)
                const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Text('No payment SMS yet',
                        style: TextStyle(color: Colors.blueGrey))),
              ...(_serverSms.isNotEmpty
                  ? _serverSms.take(8).map((r) => _smsCard(r))
                  : records.take(8).map((r) => _recordTile(r))),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _smsCard(Map<String, dynamic> m) {
    final sender = (m['sender'] ?? m['provider'] ?? 'SMS').toString();
    final body = (m['message'] ?? m['body'] ?? '').toString();
    final amountM = RegExp(r'(?:Tk\.?|BDT|৳)\s*([\d,]+\.?\d*)', caseSensitive: false).firstMatch(body);
    final amount = amountM == null ? '' : 'Tk ${amountM.group(1)}';
    final trxM = RegExp(r'TrxID[:\s]*([A-Za-z0-9]+)', caseSensitive: false).firstMatch(body);
    final trx = (m['trxid'] ?? m['trx_id'] ?? trxM?.group(1) ?? '').toString();
    final time = (m['timestamp'] ?? m['time'] ?? m['created_at'] ?? m['date'] ?? '').toString();
    final status = (m['status'] ?? 'unused').toString();
    final lower = sender.toLowerCase();
    final color = lower.contains('bkash')
        ? const Color(0xFFE2136E)
        : lower.contains('nagad')
            ? const Color(0xFFF97316)
            : lower.contains('rocket')
                ? const Color(0xFF7C3AED)
                : _blue;
    return Container(
      margin: const EdgeInsets.only(bottom: 11),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: [BoxShadow(color: _blue.withValues(alpha: .06), blurRadius: 16, offset: const Offset(0, 7))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 44, height: 44,
            decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(14)),
            child: Center(child: Text(sender.isEmpty ? 'S' : sender[0].toUpperCase(),
                style: TextStyle(color: color, fontSize: 19, fontWeight: FontWeight.w900))),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(sender, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
            if (time.isNotEmpty)
              Text(time, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5)),
          ])),
          if (amount.isNotEmpty)
            Text(amount, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          _badge(status),
          const SizedBox(width: 8),
          if (trx.isNotEmpty)
            Expanded(child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(999)),
              child: Text('TrxID  $trx', maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF475569), fontSize: 11.5, fontWeight: FontWeight.w700)),
            )),
        ]),
        if (body.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(body, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF64748B), fontSize: 12.5, height: 1.45)),
        ],
      ]),
    );
  }

  Widget _recordTile(dynamic r) {
    final m = Map<String, dynamic>.from(r as Map);
    return _smsCard({
      'sender': m['sender'],
      'message': m['body'],
      'timestamp': m['time'] ?? m['timestamp'] ?? '',
      'status': m['synced'] == true ? 'sent' : 'pending',
    });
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
                Text('No pending payments',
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
                        color: Theme.of(context).cardColor,
                        borderRadius: BorderRadius.circular(20)),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('৳${p['amount'] ?? ''}',
                              style: const TextStyle(
                                  fontSize: 22, fontWeight: FontWeight.w900)),
                          Row(children: [
                            _badge('pending'),
                            const SizedBox(width: 8),
                            Expanded(child: Text(
                                '${p['payment_method'] ?? p['method'] ?? ''} · $ref',
                                maxLines: 1, overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.blueGrey))),
                          ]),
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
          : (r['message'] ?? 'Permission denied').toString());
      await _refresh();
    } catch (_) {
      _toast('Network error');
    }
  }

  Widget _storedPage() {
    final all = _serverSms;
    final list = smsFilter == 'All'
        ? all
        : all.where((m) => _statusStyle((m['status'] ?? '').toString()).label == smsFilter).toList();
    return Column(key: const ValueKey('stored'), children: [
      _header(),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
        child: Row(children: [
          const Expanded(
              child: Text('Stored SMS',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
          _badge('unused'),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          children: ['All', 'Used', 'Unused'].map((f) => Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(f),
                  selected: smsFilter == f,
                  onSelected: (_) => setState(() => smsFilter = f),
                ),
              )).toList(),
        ),
      ),
      Expanded(
        child: list.isEmpty
            ? const Center(child: Text('No stored SMS yet'))
            : RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: list.map((r) => _smsCard(r)).toList()),
              ),
      ),
    ]);
  }

  Widget _errorsPage() {
    final errors = _serverSms
        .where((m) => _statusStyle((m['status'] ?? '').toString()).label == 'Error')
        .toList();
    return Column(key: const ValueKey('errors'), children: [
      _header(),
      Expanded(
        child: ListView(padding: const EdgeInsets.all(20), children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFFECACA))),
            child: const Row(children: [
              Icon(Icons.info_outline, color: Color(0xFFDC2626)),
              SizedBox(width: 12),
              Expanded(
                  child: Text(
                      'Invalid or unmatched SMS appear here. Only whitelisted payment senders are synced.',
                      style: TextStyle(color: Color(0xFF7F1D1D), fontSize: 13, height: 1.45))),
            ]),
          ),
          const SizedBox(height: 16),
          if (errors.isEmpty)
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 36),
                child: Center(child: Text('No errors. Everything looks good.')))
          else
            ...errors.map((r) => _smsCard(r)),
          const SizedBox(height: 8),
          const Text('Whitelisted senders',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: ['bKash', 'Nagad', 'Rocket', 'Upay', 'Tap', 'CellFin', 'Bank']
                .map((w) => Chip(
                      avatar: const Icon(Icons.verified_user_outlined, size: 16, color: _blue),
                      label: Text(w),
                    ))
                .toList(),
          ),
        ]),
      ),
    ]);
  }

  Widget _developerPage() {
    Widget row(IconData icon, String label, String value) => InkWell(
          onTap: () async {
            await Clipboard.setData(ClipboardData(text: value));
            _toast('Copied: $value');
          },
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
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
              radius: 46,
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
  bool _advanced = false;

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

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(m),
        behavior: SnackBarBehavior.floating,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))));
  }

  Future<void> _pair(String base, String adminPath, String otp) async {
    if (_busy) return;
    var b = base.trim();
    if (b.isEmpty || otp.trim().isEmpty) {
      _toast('Enter the gateway URL and pairing code');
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
        await widget.onPaired();
      } else {
        widget.api.endpoint = '';
        _toast((r['message'] ?? 'Pairing failed. Generate a new code.').toString());
      }
    } catch (_) {
      widget.api.endpoint = '';
      _toast('Could not connect to the server. Check the URL.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickQrImage() async {
    try {
      final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (picked == null) return;
      final capture = await MobileScannerController().analyzeImage(picked.path);
      final raw = (capture != null && capture.barcodes.isNotEmpty)
          ? capture.barcodes.first.rawValue
          : null;
      if (raw != null && raw.isNotEmpty) {
        _onQr(raw);
      } else {
        _toast('No QR code found in this image');
      }
    } catch (_) {
      _toast('Could not read this image');
    }
  }

  void _onQr(String raw) {
    final parts = raw.split('----');
    if (parts.length >= 3) {
      setState(() => _scan = false);
      _pair(parts[0], parts[1], parts[2]);
    } else {
      _toast('This QR code is not valid');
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
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(32),
                    boxShadow: [
                      BoxShadow(
                          color: _blue.withValues(alpha: .38),
                          blurRadius: 32,
                          offset: const Offset(0, 16))
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(32),
                    child: Image.memory(base64Decode(logoBase64),
                        fit: BoxFit.cover),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Center(
                  child: Text('Yuta Pay',
                      style: TextStyle(
                          fontSize: 30, fontWeight: FontWeight.w900))),
              const Center(
                  child: Text('Sign in to connect your gateway',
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
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _advanced = !_advanced),
                      icon: Icon(_advanced ? Icons.expand_less : Icons.tune, size: 17),
                      label: const Text('Advanced'),
                    ),
                  ),
                  if (_advanced) ...[
                    TextField(
                        controller: _path,
                        decoration: _dec('Admin path (optional)',
                            Icons.admin_panel_settings, '/admin')),
                    const SizedBox(height: 14),
                  ],
                  const SizedBox(height: 14),
                  TextField(
                      controller: _code,
                      keyboardType: TextInputType.number,
                      decoration: _dec('Pairing code', Icons.key_outlined,
                          'Code from admin panel')),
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
                      label: const Text('Scan QR to Pair'),
                      style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16))),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _pickQrImage,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Upload QR from Gallery'),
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
                      'Get the pairing code from the Devices page in your gateway admin panel',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5))),
            ],
          ),
        ),
      ),
    );
  }
}
