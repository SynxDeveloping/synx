import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/theme/synx_colors.dart';

/// Elementy wyglądu „luksus premium": złote gradienty, poświaty,
/// szklane panele, pierścień postępu i animacje wejścia.

abstract final class SynxGradients {
  static const gold = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFF0D898), Color(0xFFE5C982), Color(0xFFC6A45C), Color(0xFF9C7B35)],
    stops: [0, 0.25, 0.6, 1],
  );

  static const goldSoft = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFE5C982), Color(0xFFC6A45C)],
  );

  /// Powierzchnia karty: delikatnie jaśniejsza w lewym górnym rogu (efekt szkła).
  static LinearGradient surface(SynxPalette p, {bool dark = true}) => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: dark
        ? [Color.lerp(p.card, Colors.white, 0.045)!, p.card, Color.lerp(p.card, Colors.black, 0.25)!]
        : [Colors.white, p.card, Color.lerp(p.card, p.panel, 0.5)!],
    stops: const [0, 0.55, 1],
  );

  /// Ramka karty: złoty refleks w rogu, przechodzący w ledwo widoczną krawędź.
  static LinearGradient border(SynxPalette p, {bool highlight = false, bool dark = true}) => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: highlight
        ? [p.goldLight.withValues(alpha: 0.85), p.gold.withValues(alpha: 0.35), p.gold.withValues(alpha: 0.12)]
        : dark
        ? [Colors.white.withValues(alpha: 0.13), Colors.white.withValues(alpha: 0.04), p.gold.withValues(alpha: 0.10)]
        : [p.gold.withValues(alpha: 0.25), p.divider, p.divider],
  );
}

bool _isDark(BuildContext context) => Theme.of(context).brightness == Brightness.dark;

// ---------------------------------------------------------------------
// Tło z poświatami
// ---------------------------------------------------------------------

/// Głęboka czerń z miękkimi złotymi poświatami. Z `animate: true` poświaty
/// powoli dryfują (ekran logowania); bez animacji nie zużywa baterii.
class AmbientBackground extends StatefulWidget {
  const AmbientBackground({super.key, required this.child, this.animate = false, this.intensity = 1});

  /// Wyłącza ruch poświat (testy automatyczne, oszczędzanie baterii).
  static bool animationsEnabled = true;
  final Widget child;
  final bool animate;
  final double intensity;

  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<AmbientBackground> with SingleTickerProviderStateMixin {
  AnimationController? _c;

  @override
  void initState() {
    super.initState();
    if (widget.animate && AmbientBackground.animationsEnabled) {
      _c = AnimationController(vsync: this, duration: const Duration(seconds: 18))..repeat();
    }
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    final dark = _isDark(context);
    Widget paint(double t) => CustomPaint(
      painter: _GlowPainter(gold: p.gold, light: p.goldLight, t: t, intensity: widget.intensity * (dark ? 1 : 0.55)),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: p.background),
        RepaintBoundary(
          child: _c == null ? paint(0) : AnimatedBuilder(animation: _c!, builder: (_, _) => paint(_c!.value)),
        ),
        widget.child,
      ],
    );
  }
}

class _GlowPainter extends CustomPainter {
  _GlowPainter({required this.gold, required this.light, required this.t, required this.intensity});
  final Color gold;
  final Color light;
  final double t;
  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    final a = t * 2 * math.pi;
    void glow(Offset c, double r, Color color, double alpha) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha * intensity),
            color.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r));
      canvas.drawCircle(c, r, paint);
    }

    final w = size.width, h = size.height;
    final m = math.max(w, h);
    glow(Offset(w * (0.92 + 0.05 * math.sin(a)), h * (0.02 + 0.04 * math.cos(a))), m * 0.55, gold, 0.16);
    glow(Offset(w * (0.05 + 0.06 * math.cos(a)), h * (0.78 + 0.05 * math.sin(a))), m * 0.45, light, 0.07);
    glow(Offset(w * 0.5, h * 1.05), m * 0.5, gold, 0.05);
  }

  @override
  bool shouldRepaint(covariant _GlowPainter old) =>
      old.t != t || old.gold != gold || old.intensity != intensity || old.light != light;
}

// ---------------------------------------------------------------------
// Karta premium
// ---------------------------------------------------------------------

/// Karta ze szklistą powierzchnią, złotym refleksem na krawędzi i miękkim cieniem.
class PremiumSurface extends StatelessWidget {
  const PremiumSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
    this.highlight = false,
    this.radius = 20,
    this.color,
    this.glow = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool highlight;
  final double radius;
  final Color? color;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    final dark = _isDark(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: SynxGradients.border(p, highlight: highlight, dark: dark),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.45 : 0.06),
            blurRadius: 28,
            spreadRadius: -6,
            offset: const Offset(0, 14),
          ),
          if (glow || highlight) BoxShadow(color: p.gold.withValues(alpha: dark ? 0.16 : 0.12), blurRadius: 34, spreadRadius: -8),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(1),
        child: Material(
          type: MaterialType.transparency,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius - 1),
              color: color,
              gradient: color == null ? SynxGradients.surface(p, dark: dark) : null,
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(radius - 1),
              splashColor: p.gold.withValues(alpha: 0.10),
              highlightColor: p.gold.withValues(alpha: 0.05),
              onTap: onTap,
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Panel z rozmyciem tła (szkło) — pasek nawigacji, karta logowania.
class GlassPanel extends StatelessWidget {
  const GlassPanel({super.key, required this.child, this.radius = 24, this.padding = EdgeInsets.zero, this.blur = 22});
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final double blur;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    final dark = _isDark(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: dark
                  ? [Colors.white.withValues(alpha: 0.075), p.card.withValues(alpha: 0.72)]
                  : [Colors.white.withValues(alpha: 0.9), p.card.withValues(alpha: 0.8)],
            ),
            border: Border.all(color: dark ? Colors.white.withValues(alpha: 0.09) : p.divider),
          ),
          child: child,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Złoty tekst, ikony z poświatą, przycisk
// ---------------------------------------------------------------------

/// Tekst wypełniony złotym gradientem (liczby, akcenty nagłówków).
class GoldText extends StatelessWidget {
  const GoldText(this.text, {super.key, this.style, this.maxLines, this.textAlign});
  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => SynxGradients.gold.createShader(bounds),
      child: Text(
        text,
        style: style,
        maxLines: maxLines,
        textAlign: textAlign,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
      ),
    );
  }
}

/// Ikona w zaokrąglonym kafelku z delikatną poświatą.
class GlowIcon extends StatelessWidget {
  const GlowIcon(this.icon, {super.key, this.color, this.size = 44, this.iconSize});
  final IconData icon;
  final Color? color;
  final double size;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.synx.gold;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.32),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [c.withValues(alpha: 0.26), c.withValues(alpha: 0.07)],
        ),
        border: Border.all(color: c.withValues(alpha: 0.32)),
        boxShadow: [BoxShadow(color: c.withValues(alpha: 0.22), blurRadius: 18, spreadRadius: -4)],
      ),
      child: Icon(icon, color: c, size: iconSize ?? size * 0.48),
    );
  }
}

/// Główny przycisk: złoty gradient, poświata, animacja wciśnięcia.
class GoldButton extends StatefulWidget {
  const GoldButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.expand = false,
    this.height = 52,
  });
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;
  final bool expand;
  final double height;

  @override
  State<GoldButton> createState() => _GoldButtonState();
}

class _GoldButtonState extends State<GoldButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null && !widget.busy;
    final content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.busy)
          const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: SynxColors.background))
        else ...[
          if (widget.icon != null) ...[Icon(widget.icon, size: 20, color: SynxColors.background), const SizedBox(width: 8)],
          Text(
            widget.label,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontWeight: FontWeight.w700,
              fontSize: 15,
              letterSpacing: 0.2,
              color: SynxColors.background,
            ),
          ),
        ],
      ],
    );
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: enabled ? widget.onPressed : null,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 110),
          child: AnimatedOpacity(
            opacity: enabled || widget.busy ? 1 : 0.5,
            duration: const Duration(milliseconds: 200),
            child: Container(
              height: widget.height,
              padding: const EdgeInsets.symmetric(horizontal: 22),
              decoration: BoxDecoration(
                gradient: SynxGradients.gold,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: SynxColors.gold.withValues(alpha: _down ? 0.25 : 0.38),
                    blurRadius: _down ? 14 : 24,
                    spreadRadius: -6,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

/// Okrągły złoty przycisk „+" z poświatą (zamiast zwykłego FAB).
class GoldFab extends StatelessWidget {
  const GoldFab({super.key, required this.onPressed, this.icon = Icons.add_rounded, this.tooltip, this.size = 60});
  final VoidCallback onPressed;
  final IconData icon;
  final String? tooltip;
  final double size;

  @override
  Widget build(BuildContext context) {
    final btn = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: SynxGradients.gold,
        boxShadow: [
          BoxShadow(color: SynxColors.gold.withValues(alpha: 0.45), blurRadius: 26, spreadRadius: -4, offset: const Offset(0, 8)),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Icon(icon, size: size * 0.47, color: SynxColors.background),
        ),
      ),
    );
    return tooltip == null ? btn : Tooltip(message: tooltip!, child: btn);
  }
}

// ---------------------------------------------------------------------
// Pierścień postępu
// ---------------------------------------------------------------------

class ProgressRing extends StatelessWidget {
  const ProgressRing({super.key, required this.value, this.size = 96, this.stroke = 9, this.child});
  final double value;
  final double size;
  final double stroke;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.clamp(0, 1)),
      duration: const Duration(milliseconds: 1100),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _RingPainter(value: v, track: p.panel, stroke: stroke, done: v >= 0.999),
          child: Center(child: child),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.value, required this.track, required this.stroke, required this.done});
  final double value;
  final Color track;
  final double stroke;
  final bool done;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = rect.deflate(stroke / 2);
    canvas.drawArc(
      r,
      0,
      2 * math.pi,
      false,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    if (value <= 0) return;
    final sweep = 2 * math.pi * value;
    final glow = Paint()
      ..color = (done ? SynxColors.success : SynxColors.gold).withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke + 6
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    canvas.drawArc(r, -math.pi / 2, sweep, false, glow);
    final arc = Paint()
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: 2 * math.pi,
        transform: const GradientRotation(-math.pi / 2),
        colors: done
            ? const [Color(0xFF8FD3A8), SynxColors.success, Color(0xFF8FD3A8)]
            : const [Color(0xFF9C7B35), Color(0xFFC6A45C), Color(0xFFF0D898), Color(0xFFC6A45C)],
      ).createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(r, -math.pi / 2, sweep, false, arc);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.value != value || old.track != track || old.done != done;
}

// ---------------------------------------------------------------------
// Animacje wejścia
// ---------------------------------------------------------------------

/// Element wjeżdża z dołu i pojawia się — z opóźnieniem zależnym od kolejności.
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({super.key, required this.child, this.index = 0, this.offset = 18});
  final Widget child;
  final int index;
  final double offset;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn> with SingleTickerProviderStateMixin {
  static const _anim = 560;
  late final int _delay = 45 * widget.index.clamp(0, 12);
  // Opóźnienie jest częścią animacji (bez timerów) — bezpieczne przy szybkim zamknięciu ekranu.
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _anim + _delay),
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Interval(_delay / (_anim + _delay), 1, curve: Curves.easeOutCubic),
  );

  @override
  void initState() {
    super.initState();
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      builder: (context, child) => Opacity(
        opacity: _t.value,
        child: Transform.translate(offset: Offset(0, widget.offset * (1 - _t.value)), child: child),
      ),
      child: widget.child,
    );
  }
}

/// Cienka złota linia akcentu (np. pod nagłówkiem sekcji).
class GoldAccentLine extends StatelessWidget {
  const GoldAccentLine({super.key, this.width = 28, this.height = 3});
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(gradient: SynxGradients.goldSoft, borderRadius: BorderRadius.circular(height)),
  );
}
