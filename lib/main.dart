import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'developer_photo.dart';
import 'ui/app_theme.dart';
import 'ui/premium_feedback.dart';

const _channel = MethodChannel('yuta_pay/native');
const _blue = AppColors.blue;
const _sky = AppColors.sky;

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
        theme: AppTheme.light(),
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
      backgroundColor: Colors.white,
      body: Center(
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
                      color: _blue.withValues(alpha: .35),
                      blurRadius: 30,
                      offset: const Offset(0, 14))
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
                      color: AppColors.ink)),
              SizedBox(height: 6),
              Text('Payment SMS, auto verified',
                  style: TextStyle(color: AppColors.muted, fontSize: 14)),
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
                  backgroundColor: AppColors.soft,
                  valueColor: const AlwaysStoppedAnimation(_blue),
                ),
              ),
            ),
          ),
        ]),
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
        _toast('SMS permission is required', type: ToastType.error);
        return;
      }
    }
    setState(() => monitoring = v);
    await _saveConfig();
    if (v) await _channel.invokeMethod('syncNow');
    _toast(v ? 'Monitoring ON' : 'Monitoring OFF',
        type: v ? ToastType.success : ToastType.info);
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
          duration: const Duration(milliseconds: 350),
          switchInCurve: Curves.easeOutCubic,
          child: pages[tab]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) {
          setState(() => tab = i);
          _refresh();
        },
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Home'),
          NavigationDestination(
              icon: Icon(Icons.pending_actions_outlined),
              selectedIcon: Icon(Icons.pending_actions),
              label: 'Pending'),
          NavigationDestination(
              icon: Icon(Icons.history_rounded), label: 'History'),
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
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(20, 56, 20, 16),
      child: Row(children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
              color: AppColors.soft,
              borderRadius: BorderRadius.circular(15)),
          child: const Icon(Icons.account_balance_wallet_rounded,
              color: _blue, size: 24),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Yuta Pay',
                style: TextStyle(
                    color: AppColors.ink,
                    fontSize: 20,
                    fontWeight: FontWeight.w800)),
            Text(api.endpoint.replaceAll(RegExp(r'^https?://'), ''),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
          ]),
        ),
        AnimatedBuilder(
          animation: _pulse,
          builder: (_, __) => _StatusPill(online: online, pulse: _pulse.value),
        ),
      ]),
    );
  }

  Widget _stat(String label, dynamic value, IconData icon) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: whiteCard(radius: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
                color: AppColors.soft,
                borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: _blue, size: 20),
          ),
          const SizedBox(height: 12),
          Text('${value ?? 0}',
              style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink)),
          Text(label,
              style: const TextStyle(color: AppColors.muted, fontSize: 12)),
        ]),
      ),
    );
  }

  Widget _dashboard() {
    final name =
        (account['fullname'] ?? account['name'] ?? 'Connected device').toString();
    return RefreshIndicator(
      color: _blue,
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
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FadeSlideIn(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  const Text('Welcome back',
                      style: TextStyle(color: AppColors.muted, fontSize: 13)),
                  const SizedBox(height: 2),
                  Text(name,
                      style: const TextStyle(
                          color: AppColors.ink,
                          fontSize: 22,
                          fontWeight: FontWeight.w800)),
                ]),
              ),
              const SizedBox(height: 18),
              FadeSlideIn(
                delay: const Duration(milliseconds: 80),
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
              const SizedBox(height: 14),
              FadeSlideIn(
                delay: const Duration(milliseconds: 160),
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: whiteCard(),
                  child: Row(children: [
                    Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                            color: AppColors.soft,
                            borderRadius: BorderRadius.circular(15)),
                        child: const Icon(Icons.radar, color: _blue)),
                    const SizedBox(width: 14),
                    const Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text('SMS Monitoring',
                              style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.ink)),
                          Text('Payment SMS is sent to the gateway automatically',
                              style: TextStyle(
                                  color: AppColors.muted, fontSize: 12.5)),
                        ])),
                    Switch(value: monitoring, onChanged: _toggleMonitoring),
                  ]),
                ),
              ),
              const SizedBox(height: 14),
              FadeSlideIn(
                delay: const Duration(milliseconds: 220),
                child: Row(children: [
                  Expanded(
                      child: FilledButton.icon(
                          onPressed: () async {
                            await _channel.invokeMethod('syncNow');
                            await _refresh();
                            _toast('Sync done', type: ToastType.success);
                          },
                          icon: const Icon(Icons.sync),
                          label: const Text('Sync now'))),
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
                          label: const Text('Unpair'))),
                ]),
              ),
              const SizedBox(height: 22),
              const Text('Recent SMS',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink)),
              const SizedBox(height: 10),
              if (records.isEmpty)
                const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                        child: Text('No payment SMS yet',
                            style: TextStyle(color: AppColors.muted)))),
              ...records.take(8).toList().asMap().entries.map((e) =>
                  FadeSlideIn(
                    delay: Duration(milliseconds: 60 * e.key),
                    child: _recordTile(e.value),
                  )),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _recordTile(dynamic r) {
    final m = Map<String, dynamic>.from(r as Map);
    final synced = m['synced'] == true;
    final tone = synced ? AppColors.success : const Color(0xFFD97706);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: whiteCard(radius: 18),
      child: Row(children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
              color: tone.withValues(alpha: .10),
              borderRadius: BorderRadius.circular(13)),
          child: Icon(synced ? Icons.cloud_done_rounded : Icons.cloud_upload_rounded,
              color: tone, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${m['sender']}',
              style: const TextStyle(
                  fontWeight: FontWeight.w800, color: AppColors.ink)),
          Text('${m['body']}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
        ])),
        const SizedBox(width: 8),
        Text(synced ? 'Sent' : 'Queued',
            style: TextStyle(
                color: tone, fontWeight: FontWeight.w800, fontSize: 12)),
      ]),
    );
  }

  Widget _pendingPage() {
    return Column(key: const ValueKey('pending'), children: [
      _header(),
      Expanded(
        child: pending.isEmpty
            ? Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                      color: AppColors.soft,
                      borderRadius: BorderRadius.circular(24)),
                  child: const Icon(Icons.pending_actions, size: 36, color: _blue),
                ),
                const SizedBox(height: 14),
                const Text('No pending payments',
                    style: TextStyle(
                        fontWeight: FontWeight.w800, color: AppColors.ink)),
              ]))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                itemCount: pending.length,
                itemBuilder: (_, i) {
                  final p = Map<String, dynamic>.from(pending[i] as Map);
                  final ref =
                      (p['ref'] ?? p['reference'] ?? p['id'] ?? '').toString();
                  return FadeSlideIn(
                    delay: Duration(milliseconds: 60 * i),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(18),
                      decoration: whiteCard(radius: 20),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('৳${p['amount'] ?? ''}',
                                style: const TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.ink)),
                            const SizedBox(height: 2),
                            Text(
                                '${p['payment_method'] ?? p['method'] ?? ''} · $ref',
                                style: const TextStyle(color: AppColors.muted)),
                            const SizedBox(height: 16),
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
                    ),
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
          ? 'This payment will be approved.'
          : 'This payment will be rejected. This action cannot be undone.',
      confirmLabel: approve ? 'Approve' : 'Reject',
      icon: approve ? Icons.verified_rounded : Icons.cancel_rounded,
      destructive: !approve,
    );
    if (!ok) return;
    try {
      final r = await api
          .call('pending-payment-decision', {'ref': ref, 'decision': decision});
      final success = Api.ok(r['status']);
      _toast(
          success
              ? 'Done'
              : (r['message'] ?? 'Permission denied').toString(),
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
              ? const Center(
                  child: Text('No history yet',
                      style: TextStyle(color: AppColors.muted)))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  children: records.map((r) => _recordTile(r)).toList())),
    ]);
  }

  Widget _developerPage() {
    Widget row(IconData icon, String label, String value) => PressScale(
          onTap: () async {
            await Clipboard.setData(ClipboardData(text: value));
            _toast('Copied: $value', type: ToastType.success);
          },
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: whiteCard(radius: 18),
            child: Row(children: [
              Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                      color: AppColors.soft,
                      borderRadius: BorderRadius.circular(13)),
                  child: Icon(icon, color: _blue)),
              const SizedBox(width: 14),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(label,
                        style: const TextStyle(
                            color: AppColors.faint,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1)),
                    Text(value,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                            color: AppColors.ink)),
                  ])),
              const Icon(Icons.copy_rounded, size: 18, color: AppColors.faint),
            ]),
          ),
        );
    return ListView(
        padding: const EdgeInsets.fromLTRB(20, 56, 20, 30),
        children: [
      FadeSlideIn(
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.line),
                boxShadow: [
                  BoxShadow(
                      color: _blue.withValues(alpha: .15),
                      blurRadius: 26,
                      offset: const Offset(0, 12))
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
              style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  color: AppColors.ink))),
      const Center(
          child: Text('Developer · Yuta Pay',
              style: TextStyle(color: AppColors.muted))),
      const SizedBox(height: 26),
      row(Icons.send_rounded, 'TELEGRAM', 'https://t.me/yuta_005'),
      const SizedBox(height: 12),
      row(Icons.language_rounded, 'WEBSITE', 'https://yutadev.cv'),
      const SizedBox(height: 12),
      row(Icons.info_outline_rounded, 'APP VERSION', 'Yuta Pay 1.0.0'),
      const SizedBox(height: 22),
      const Center(
          child: Text('Made with care by YUTA',
              style: TextStyle(color: AppColors.faint, fontSize: 12))),
    ]);
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.online, required this.pulse});
  final bool online;
  final double pulse;

  @override
  Widget build(BuildContext context) {
    final c = online ? AppColors.success : AppColors.danger;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
          color: c.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: c.withValues(alpha: online ? .5 + .5 * pulse : 1)),
        ),
        const SizedBox(width: 6),
        Text(online ? 'Online' : 'Offline',
            style: TextStyle(
                color: c, fontSize: 12, fontWeight: FontWeight.w700)),
      ]),
    );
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
        fillColor: const Color(0xFFF8FAFC),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: AppColors.line)),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: AppColors.line)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: _blue, width: 1.5)),
      );

  void _toast(String m, {ToastType type = ToastType.info}) {
    if (!mounted) return;
    PremiumToast.show(context, m, type: type);
  }

  Future<void> _pair(String base, String adminPath, String otp) async {
    if (_busy) return;
    var b = base.trim();
    if (b.isEmpty || otp.trim().isEmpty) {
      _toast('Please enter the gateway URL and pairing code',
          type: ToastType.error);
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
        _toast((r['message'] ?? 'Pairing failed. Please enter a new code.')
            .toString(),
            type: ToastType.error);
      }
    } catch (_) {
      widget.api.endpoint = '';
      _toast('Could not connect to the server. Check the URL.',
          type: ToastType.error);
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
      _toast('Invalid QR code', type: ToastType.error);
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
      backgroundColor: Colors.white,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 40, 24, 30),
          children: [
            FadeSlideIn(
              child: Column(children: [
                Container(
                  width: 78,
                  height: 78,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [_blue, _sky]),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                          color: _blue.withValues(alpha: .32),
                          blurRadius: 26,
                          offset: const Offset(0, 12))
                    ],
                  ),
                  child: const Center(
                      child: Text('Y',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 40,
                              fontWeight: FontWeight.w900))),
                ),
                const SizedBox(height: 18),
                const Text('Yuta Pay',
                    style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        color: AppColors.ink)),
                const SizedBox(height: 4),
                const Text('Log in to connect with your gateway',
                    style: TextStyle(color: AppColors.muted)),
              ]),
            ),
            const SizedBox(height: 28),
            FadeSlideIn(
              delay: const Duration(milliseconds: 120),
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: whiteCard(radius: 24),
                child: Column(children: [
                  TextField(
                      controller: _url,
                      keyboardType: TextInputType.url,
                      decoration: _dec('Gateway URL', Icons.language,
                          'https://pay.example.com')),
                  const SizedBox(height: 14),
                  TextField(
                      controller: _path,
                      decoration: _dec(
                          'Admin path', Icons.admin_panel_settings, '/admin')),
                  const SizedBox(height: 14),
                  TextField(
                      controller: _code,
                      keyboardType: TextInputType.number,
                      decoration: _dec('Pairing code', Icons.key_outlined,
                          'Get the code from the admin panel')),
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
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => setState(() => _scan = true),
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('Scan QR to pair'),
                    ),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 20),
            const Center(
                child: Text(
                    'You can find the pairing code on the Devices page of the gateway admin panel',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.faint, fontSize: 12.5))),
          ],
        ),
      ),
    );
  }
}
