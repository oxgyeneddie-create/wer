import 'package:flutter/material.dart';

// ─────────────────────────────────────────────────────────────
//  COWRIE SHELL — WER Roots currency symbol
//
//  Setup:
//  1. Copy cowrie.png to: assets/images/cowrie.png
//  2. Add to pubspec.yaml:
//     flutter:
//       assets:
//         - assets/images/cowrie.png
//
//  Usage:
//    CowrieIcon(size: 24)
//    RootsAmount(amount: 150)
//    RootsAmount(amount: 150, showUgx: true)
// ─────────────────────────────────────────────────────────────

class CowrieIcon extends StatelessWidget {
  final double size;

  const CowrieIcon({super.key, this.size = 20});

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/images/cowrie.png',
      width: size * 1.5,   // cowrie is wider than tall
      height: size,
      fit: BoxFit.contain,
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  ROOTS AMOUNT — cowrie + number inline
//
//  Usage:
//    RootsAmount(amount: 150)
//    RootsAmount(amount: 150, showUgx: true, size: 18)
// ─────────────────────────────────────────────────────────────
class RootsAmount extends StatelessWidget {
  final int amount;
  final double size;
  final bool showUgx;
  final Color? textColor;

  const RootsAmount({
    super.key,
    required this.amount,
    this.size = 14,
    this.showUgx = false,
    this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = textColor ??
        (isDark ? const Color(0xFFD4A84B) : const Color(0xFFC49A3C));

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        CowrieIcon(size: size + 6),
        const SizedBox(width: 5),
        Text(
          '$amount',
          style: TextStyle(
            color: color,
            fontSize: size,
            fontWeight: FontWeight.bold,
          ),
        ),
        if (showUgx) ...[
          const SizedBox(width: 4),
          Text(
            '≈ ${amount * 100} UGX',
            style: TextStyle(
              color: color.withOpacity(0.55),
              fontSize: size - 2,
            ),
          ),
        ],
      ],
    );
  }
}