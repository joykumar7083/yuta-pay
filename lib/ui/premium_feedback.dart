import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _ink = Color(0xFF0F172A);
const _muted = Color(0xFF64748B);
const _blue = Color(0xFF2563EB);
const _sky = Color(0xFF38BDF8);
const _green = Color(0xFF16A34A);
const _red = Color(0xFFDC2626);

enum ToastType { info, success, error }

/// Premium white toast. Slides down from the top with a soft fade and
/// auto-dismisses. A new toast replaces the one currently on screen.
class PremiumToast {
  PremiumToast._();
  static OverlayEntry? _current;
  static Timer? _timer;

  static void show(
    BuildContext context,
    String message, {
    ToastType type = ToastType.info,
    Duration duration = const Duration(seconds: 3),
  }) {
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    dismiss();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _ToastView(
        message: message,
        type: type,
        onDone: () {
          if (_current == entry) dismiss();
        },
        duration: duration,
      ),
    );
    _current = entry;
    overlay.insert(entry);
  }

  static void dismiss() {
    _timer?.cancel();
    _current?.remove();
    _current = null;
  }
}

class _ToastView extends StatefulWidget {
  const _ToastView({
    required this.message,
    required this.type,
    required this.onDone,
    required this.duration,
  });
  final String message;
  final ToastType type;
  final VoidCallback onDone;
  final Duration duration;

  @override
  State<_ToastView> createState() => _ToastViewState();
}

class _ToastViewState extends State<_ToastView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 380));
  late final Animation<double> _curve = CurvedAnimation(
      parent: _c, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    _c.forward();
    _hide = Timer(widget.duration, _out);
  }

  Future<void> _out() async {
    if (!mounted) return;
    await _c.reverse();
    widget.onDone();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _c.dispose();
    super.dispose();
  }

  (IconData, Color) get _style => switch (widget.type) {
        ToastType.success => (Icons.check_circle_rounded, _green),
        ToastType.error => (Icons.error_rounded, _red),
        ToastType.info => (Icons.info_rounded, _blue),
      };

  @override
  Widget build(BuildContext context) {
    final (icon, color) = _style;
    final top = MediaQuery.paddingOf(context).top + 12;
    return Positioned(
      top: top,
      left: 16,
      right: 16,
      child: Material(
        color: Colors.transparent,
        child: AnimatedBuilder(
          animation: _curve,
          builder: (_, child) => Opacity(
            opacity: _c.value.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, -24 * (1 - _curve.value)),
              child: Transform.scale(
                  scale: 0.96 + 0.04 * _curve.value, child: child),
            ),
          ),
          child: GestureDetector(
            onTap: _out,
            onVerticalDragEnd: (_) => _out(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE2E8F0)),
                boxShadow: [
                  BoxShadow(
                      color: _blue.withValues(alpha: .12),
                      blurRadius: 28,
                      offset: const Offset(0, 12)),
                ],
              ),
              child: Row(children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: color, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(widget.message,
                      style: const TextStyle(
                          color: _ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          height: 1.3)),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Premium white confirmation dialog with a spring scale + fade entrance.
/// Resolves true on confirm, false on cancel or outside tap.
class PremiumDialog {
  PremiumDialog._();

  static Future<bool> confirm(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Confirm',
    String cancelLabel = 'Cancel',
    IconData icon = Icons.help_outline_rounded,
    bool destructive = false,
  }) async {
    final result = await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: const Color(0x800F172A),
      transitionDuration: const Duration(milliseconds: 360),
      pageBuilder: (ctx, _, __) => _DialogCard(
        title: title,
        message: message,
        confirmLabel: confirmLabel,
        cancelLabel: cancelLabel,
        icon: icon,
        destructive: destructive,
      ),
      transitionBuilder: (ctx, anim, _, child) {
        final curved = CurvedAnimation(
            parent: anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);
        return FadeTransition(
          opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
          child: ScaleTransition(
            scale: Tween(begin: .88, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
    return result ?? false;
  }
}

class _DialogCard extends StatelessWidget {
  const _DialogCard({
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.cancelLabel,
    required this.icon,
    required this.destructive,
  });
  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final IconData icon;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final accent = destructive ? _red : _blue;
    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 28),
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 18),
          constraints: const BoxConstraints(maxWidth: 360),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(26),
            boxShadow: [
              BoxShadow(
                  color: accent.withValues(alpha: .18),
                  blurRadius: 40,
                  offset: const Offset(0, 18)),
            ],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                    colors: destructive
                        ? [_red, const Color(0xFFF87171)]
                        : [_blue, _sky],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(icon, color: Colors.white, size: 30),
            ),
            const SizedBox(height: 18),
            Text(title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: _ink, fontSize: 19, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: _muted, fontSize: 14, height: 1.45)),
            const SizedBox(height: 22),
            Row(children: [
              Expanded(
                child: _DialogButton(
                  label: cancelLabel,
                  filled: false,
                  color: accent,
                  onTap: () => Navigator.of(context).pop(false),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _DialogButton(
                  label: confirmLabel,
                  filled: true,
                  color: accent,
                  onTap: () => Navigator.of(context).pop(true),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _DialogButton extends StatefulWidget {
  const _DialogButton({
    required this.label,
    required this.filled,
    required this.color,
    required this.onTap,
  });
  final String label;
  final bool filled;
  final Color color;
  final VoidCallback onTap;

  @override
  State<_DialogButton> createState() => _DialogButtonState();
}

class _DialogButtonState extends State<_DialogButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) {
        setState(() => _down = false);
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _down ? .97 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: widget.filled ? widget.color : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: widget.filled
                    ? Colors.transparent
                    : const Color(0xFFE2E8F0)),
          ),
          child: Text(widget.label,
              style: TextStyle(
                  color: widget.filled ? Colors.white : _ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w700)),
        ),
      ),
    );
  }
}
