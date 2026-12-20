import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../api.dart';
import 'app_theme.dart';
import 'premium_feedback.dart';

const _blue = AppColors.blue;
const _sky = AppColors.sky;

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.api, required this.onPaired});
  final Api api;
  final Future<void> Function() onPaired;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage>
    with SingleTickerProviderStateMixin {
  final _url = TextEditingController();
  final _path = TextEditingController(text: '/admin');
  final _code = TextEditingController();
  late final AnimationController _shake = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 450));
  bool _busy = false;
  bool _scan = false;

  @override
  void dispose() {
    _url.dispose();
    _path.dispose();
    _code.dispose();
    _shake.dispose();
    super.dispose();
  }

  void _fail(String message) {
    if (!mounted) return;
    PremiumToast.show(context, message, type: ToastType.error);
    _shake.forward(from: 0);
  }

  Future<void> _pair(String base, String adminPath, String otp) async {
    if (_busy) return;
    var b = base.trim();
    if (b.isEmpty || otp.trim().isEmpty) {
      _fail('Please enter the gateway URL and pairing code');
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
        PremiumToast.show(context, 'Paired successfully',
            type: ToastType.success);
        await widget.onPaired();
      } else {
        widget.api.endpoint = '';
        _fail((r['message'] ?? 'Pairing failed. Please enter a new code.')
            .toString());
      }
    } catch (_) {
      widget.api.endpoint = '';
      _fail('Could not connect to the server. Check the URL.');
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
      _fail('Invalid QR code');
    }
  }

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

  Widget _hero() => SizedBox(
        height: 190,
        child: Stack(alignment: Alignment.center, children: [
          Lottie.asset('assets/lottie/pulse.json',
              width: 190, height: 190, repeat: true),
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [_blue, _sky]),
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                    color: _blue.withValues(alpha: .35),
                    blurRadius: 24,
                    offset: const Offset(0, 10))
              ],
            ),
            child: const Center(
                child: Text('Y',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 36,
                        fontWeight: FontWeight.w900))),
          ),
        ]),
      );

  Widget _formCard() => AnimatedBuilder(
        animation: _shake,
        builder: (_, child) {
          final dx =
              math.sin(_shake.value * math.pi * 4) * 10 * (1 - _shake.value);
          return Transform.translate(offset: Offset(dx, 0), child: child);
        },
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: whiteCard(radius: 24),
          child: Column(children: [
            TextField(
                controller: _url,
                keyboardType: TextInputType.url,
                decoration: _dec('Gateway URL', Icons.language_rounded,
                    'https://pay.example.com')),
            const SizedBox(height: 14),
            TextField(
                controller: _path,
                decoration: _dec('Admin path', Icons.admin_panel_settings_rounded,
                    '/admin')),
            const SizedBox(height: 14),
            TextField(
                controller: _code,
                keyboardType: TextInputType.number,
                decoration: _dec('Pairing code', Icons.key_rounded,
                    'Get the code from the admin panel')),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed:
                    _busy ? null : () => _pair(_url.text, _path.text, _code.text),
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2.4, color: Colors.white))
                    : const Icon(Icons.login_rounded),
                label: Text(_busy ? 'Connecting...' : 'Pair & Login'),
              ),
            ),
          ]),
        ),
      );

  Widget _divider() => const Row(children: [
        Expanded(child: Divider(color: AppColors.line)),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Text('or', style: TextStyle(color: AppColors.faint)),
        ),
        Expanded(child: Divider(color: AppColors.line)),
      ]);

  @override
  Widget build(BuildContext context) {
    if (_scan) {
      return Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: const Text('Scan QR code'),
          leading: IconButton(
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: () => setState(() => _scan = false)),
        ),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: MobileScanner(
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
          ),
        ),
      );
    }
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.center,
            colors: [Color(0xFFEFF6FF), Colors.white],
          ),
        ),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
            children: [
              FadeSlideIn(child: _hero()),
              FadeSlideIn(
                delay: const Duration(milliseconds: 100),
                child: const Column(children: [
                  Text('Welcome to Yuta Pay',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          color: AppColors.ink)),
                  SizedBox(height: 6),
                  Text('Log in to connect with your gateway',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.muted, fontSize: 14)),
                ]),
              ),
              const SizedBox(height: 26),
              FadeSlideIn(
                delay: const Duration(milliseconds: 180),
                child: _formCard(),
              ),
              const SizedBox(height: 18),
              FadeSlideIn(
                delay: const Duration(milliseconds: 260),
                child: _divider(),
              ),
              const SizedBox(height: 18),
              FadeSlideIn(
                delay: const Duration(milliseconds: 320),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() => _scan = true),
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: const Text('Scan QR to pair'),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              const Text(
                  'You can find the pairing code on the Devices page of your gateway admin panel',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.faint, fontSize: 12.5)),
            ],
          ),
        ),
      ),
    );
  }
}
