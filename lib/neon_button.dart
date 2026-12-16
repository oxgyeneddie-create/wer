import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'theme.dart';
import 'home_screen.dart' show werBody;

// ─────────────────────────────────────────────────────────────
// NEON BUTTON — the "Analytics & settings" card on the Studio
// screen. A soft neon line runs around its border, slowly and
// quietly, with a small glow behind it.
// ─────────────────────────────────────────────────────────────
class NeonButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final VoidCallback onTap;
  const NeonButton(
      {super.key, required this.label, required this.onTap, this.icon});
  @override
  State<NeonButton> createState() => _NeonButtonState();
}

class _NeonButtonState extends State<NeonButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(seconds: 4))
      ..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (_, child) => CustomPaint(
            painter: _NeonPainter(_ctrl.value),
            child: child,
          ),
          child: Container(
            height: 52,
            alignment: Alignment.center,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 18, color: WerColors.beigeLight),
                const SizedBox(width: 8),
              ],
              Text(widget.label,
                  style: werBody(
                      color: WerColors.beigeLight,
                      fontWeight: FontWeight.w700,
                      fontSize: 14)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _NeonPainter extends CustomPainter {
  final double t;
  _NeonPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(1.5, 1.5, size.width - 3, size.height - 3);
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(14));

    // faint steady outline
    canvas.drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = WerColors.beige.withOpacity(0.25));

    // running neon line
    final shader = SweepGradient(
      transform: GradientRotation(t * 2 * math.pi),
      colors: [
        Colors.transparent,
        WerColors.red.withOpacity(0.9),
        WerColors.beigeLight,
        Colors.transparent,
        Colors.transparent,
      ],
      stops: const [0.0, 0.12, 0.25, 0.4, 1.0],
    ).createShader(rect);

    // glow
    canvas.drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..shader = shader
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    // crisp line
    canvas.drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..shader = shader);
  }

  @override
  bool shouldRepaint(_NeonPainter old) => old.t != t;
}