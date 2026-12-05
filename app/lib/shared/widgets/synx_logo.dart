import 'package:flutter/material.dart';

import '../../core/theme/synx_colors.dart';

/// Znak SYNX: dwa przeplatające się łuki tworzące literę „X" — symbol
/// synchronizacji (dwa kierunki, jeden punkt styku). Rysowany wektorowo,
/// więc jest ostry w każdym rozmiarze.
class SynxMark extends StatelessWidget {
  const SynxMark({super.key, this.size = 40, this.color, this.secondary});
  final double size;
  final Color? color;
  final Color? secondary;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _SynxMarkPainter(primary: color ?? SynxColors.gold, secondary: secondary ?? SynxColors.goldLight),
      ),
    );
  }
}

class _SynxMarkPainter extends CustomPainter {
  _SynxMarkPainter({required this.primary, required this.secondary});
  final Color primary;
  final Color secondary;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = s * 0.13;
    final inset = stroke / 2 + s * 0.06;
    final r = Rect.fromLTRB(inset, inset, s - inset, s - inset);

    final p1 = Paint()
      ..color = primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    final p2 = Paint()
      ..color = secondary
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    // Ukośna kreska z lewego górnego do prawego dolnego rogu (złoto)
    final a = Path()
      ..moveTo(r.left, r.top)
      ..cubicTo(
        r.left + r.width * 0.55,
        r.top + r.height * 0.05,
        r.right - r.width * 0.55,
        r.bottom - r.height * 0.05,
        r.right,
        r.bottom,
      );
    // Druga kreska z prawego górnego do lewego dolnego (jasne złoto), z przerwą w środku
    final bTop = Path()
      ..moveTo(r.right, r.top)
      ..quadraticBezierTo(
        r.right - r.width * 0.18,
        r.top + r.height * 0.22,
        r.center.dx + stroke * 0.9,
        r.center.dy - stroke * 0.9,
      );
    final bBottom = Path()
      ..moveTo(r.center.dx - stroke * 0.9, r.center.dy + stroke * 0.9)
      ..quadraticBezierTo(r.left + r.width * 0.18, r.bottom - r.height * 0.22, r.left, r.bottom);

    canvas.drawPath(bTop, p2);
    canvas.drawPath(bBottom, p2);
    canvas.drawPath(a, p1);
  }

  @override
  bool shouldRepaint(covariant _SynxMarkPainter old) => old.primary != primary || old.secondary != secondary;
}

/// Pełne logo: znak + napis SYNX.
class SynxLogo extends StatelessWidget {
  const SynxLogo({super.key, this.size = 36, this.showWordmark = true, this.vertical = false});
  final double size;
  final bool showWordmark;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    final word = Text(
      'SYNX',
      style: TextStyle(
        fontFamily: 'Manrope',
        fontWeight: FontWeight.w700,
        fontSize: size * (vertical ? 0.62 : 0.66),
        letterSpacing: size * 0.16,
        color: p.text,
        height: 1,
      ),
    );
    final mark = SynxMark(size: size, color: p.gold, secondary: p.goldLight);
    if (!showWordmark) return mark;
    if (vertical) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          mark,
          SizedBox(height: size * 0.4),
          word,
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        mark,
        SizedBox(width: size * 0.32),
        word,
      ],
    );
  }
}
