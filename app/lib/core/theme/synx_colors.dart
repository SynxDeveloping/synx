import 'package:flutter/material.dart';

/// Paleta SYNX — jedyne miejsce, w którym definiujemy kolory marki.
abstract final class SynxColors {
  static const background = Color(0xFF0B0B0B); // główne tło
  static const card = Color(0xFF171717); // tło kart
  static const panel = Color(0xFF222222); // dodatkowe panele
  static const gold = Color(0xFFC6A45C); // główny złoty akcent
  static const goldLight = Color(0xFFE5C982); // jasne złoto
  static const textPrimary = Color(0xFFF5F2EA); // tekst główny
  static const textSecondary = Color(0xFF929292); // tekst dodatkowy
  static const divider = Color(0xFF2A2A2A);

  // Kolory stanów — stonowane, żeby nie konkurowały ze złotem
  static const danger = Color(0xFFD9645A);
  static const warning = Color(0xFFE0A84F);
  static const success = Color(0xFF6FB58A);
  static const info = Color(0xFF7FA6D9);

  // Wariant jasny (opcjonalny w ustawieniach wyglądu)
  static const lightBackground = Color(0xFFF7F5F0);
  static const lightCard = Color(0xFFFFFFFF);
  static const lightPanel = Color(0xFFEFECE5);
  static const lightGold = Color(0xFF9C7B35);
  static const lightTextPrimary = Color(0xFF151515);
  static const lightTextSecondary = Color(0xFF6B6B6B);
  static const lightDivider = Color(0xFFE2DED5);

  /// Kolory do wyboru dla kategorii i tagów.
  static const choices = <Color>[
    Color(0xFFC6A45C),
    Color(0xFFE5C982),
    Color(0xFF7FA6D9),
    Color(0xFF6FB58A),
    Color(0xFFD9645A),
    Color(0xFFB48EDB),
    Color(0xFFE0A84F),
    Color(0xFF5FB8B2),
    Color(0xFF929292),
  ];

  static Color fromHex(String? hex, {Color fallback = gold}) {
    if (hex == null || hex.length != 7 || !hex.startsWith('#')) return fallback;
    final v = int.tryParse(hex.substring(1), radix: 16);
    return v == null ? fallback : Color(0xFF000000 | v);
  }

  static String toHex(Color c) {
    final v = c.toARGB32() & 0xFFFFFF;
    return '#${v.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }
}

/// Kolory zależne od motywu (ciemny / jasny), dostępne przez `context.synx`.
@immutable
class SynxPalette extends ThemeExtension<SynxPalette> {
  const SynxPalette({
    required this.background,
    required this.card,
    required this.panel,
    required this.gold,
    required this.goldLight,
    required this.text,
    required this.textMuted,
    required this.divider,
  });

  final Color background;
  final Color card;
  final Color panel;
  final Color gold;
  final Color goldLight;
  final Color text;
  final Color textMuted;
  final Color divider;

  static const dark = SynxPalette(
    background: SynxColors.background,
    card: SynxColors.card,
    panel: SynxColors.panel,
    gold: SynxColors.gold,
    goldLight: SynxColors.goldLight,
    text: SynxColors.textPrimary,
    textMuted: SynxColors.textSecondary,
    divider: SynxColors.divider,
  );

  static const light = SynxPalette(
    background: SynxColors.lightBackground,
    card: SynxColors.lightCard,
    panel: SynxColors.lightPanel,
    gold: SynxColors.lightGold,
    goldLight: SynxColors.gold,
    text: SynxColors.lightTextPrimary,
    textMuted: SynxColors.lightTextSecondary,
    divider: SynxColors.lightDivider,
  );

  @override
  SynxPalette copyWith({
    Color? background,
    Color? card,
    Color? panel,
    Color? gold,
    Color? goldLight,
    Color? text,
    Color? textMuted,
    Color? divider,
  }) {
    return SynxPalette(
      background: background ?? this.background,
      card: card ?? this.card,
      panel: panel ?? this.panel,
      gold: gold ?? this.gold,
      goldLight: goldLight ?? this.goldLight,
      text: text ?? this.text,
      textMuted: textMuted ?? this.textMuted,
      divider: divider ?? this.divider,
    );
  }

  @override
  SynxPalette lerp(ThemeExtension<SynxPalette>? other, double t) {
    if (other is! SynxPalette) return this;
    return SynxPalette(
      background: Color.lerp(background, other.background, t)!,
      card: Color.lerp(card, other.card, t)!,
      panel: Color.lerp(panel, other.panel, t)!,
      gold: Color.lerp(gold, other.gold, t)!,
      goldLight: Color.lerp(goldLight, other.goldLight, t)!,
      text: Color.lerp(text, other.text, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
    );
  }
}

extension SynxThemeContext on BuildContext {
  SynxPalette get synx => Theme.of(this).extension<SynxPalette>() ?? SynxPalette.dark;
  TextTheme get text => Theme.of(this).textTheme;
}
