import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'synx_colors.dart';

/// Motyw SYNX: ciemny domyślnie, złoto wyłącznie jako akcent.
abstract final class SynxTheme {
  static const double radius = 20;
  static const double radiusSmall = 12;
  static const String heading = 'Manrope';
  static const String body = 'Inter';

  static ThemeData dark() => _build(SynxPalette.dark, Brightness.dark);
  static ThemeData light() => _build(SynxPalette.light, Brightness.light);

  static ThemeData _build(SynxPalette p, Brightness brightness) {
    final base = ThemeData(useMaterial3: true, brightness: brightness, fontFamily: body);

    final text = base.textTheme
        .copyWith(
          displaySmall: const TextStyle(fontFamily: heading, fontSize: 32, fontWeight: FontWeight.w700, letterSpacing: -0.5),
          headlineMedium: const TextStyle(fontFamily: heading, fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.3),
          headlineSmall: const TextStyle(fontFamily: heading, fontSize: 22, fontWeight: FontWeight.w700),
          titleLarge: const TextStyle(fontFamily: heading, fontSize: 19, fontWeight: FontWeight.w700),
          titleMedium: const TextStyle(fontFamily: body, fontSize: 15.5, fontWeight: FontWeight.w600),
          titleSmall: const TextStyle(fontFamily: body, fontSize: 14, fontWeight: FontWeight.w600),
          bodyLarge: const TextStyle(fontFamily: body, fontSize: 15.5, height: 1.5),
          bodyMedium: const TextStyle(fontFamily: body, fontSize: 14, height: 1.45),
          bodySmall: const TextStyle(fontFamily: body, fontSize: 12.5, height: 1.4),
          labelLarge: const TextStyle(fontFamily: body, fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0.1),
          labelMedium: const TextStyle(fontFamily: body, fontSize: 12.5, fontWeight: FontWeight.w600),
          labelSmall: const TextStyle(fontFamily: body, fontSize: 11.5, fontWeight: FontWeight.w500, letterSpacing: 0.2),
        )
        .apply(bodyColor: p.text, displayColor: p.text);

    final scheme = ColorScheme(
      brightness: brightness,
      primary: p.gold,
      onPrimary: SynxColors.background,
      secondary: p.goldLight,
      onSecondary: SynxColors.background,
      surface: p.card,
      onSurface: p.text,
      surfaceContainerHighest: p.panel,
      surfaceContainerHigh: p.panel,
      surfaceContainer: p.card,
      surfaceContainerLow: p.card,
      surfaceContainerLowest: p.background,
      onSurfaceVariant: p.textMuted,
      error: SynxColors.danger,
      onError: Colors.white,
      outline: p.divider,
      outlineVariant: p.divider,
    );

    final smallShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusSmall));
    OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(radiusSmall),
      borderSide: BorderSide(color: c, width: w),
    );

    return base.copyWith(
      colorScheme: scheme,
      extensions: [p],
      scaffoldBackgroundColor: p.background,
      canvasColor: p.background,
      textTheme: text,
      dividerColor: p.divider,
      dividerTheme: DividerThemeData(color: p.divider, thickness: 1, space: 1),
      splashFactory: InkRipple.splashFactory,
      visualDensity: VisualDensity.standard,
      iconTheme: IconThemeData(color: p.textMuted, size: 22),
      cardTheme: CardThemeData(
        color: p.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: p.divider),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.background,
        foregroundColor: p.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.gold,
          foregroundColor: SynxColors.background,
          disabledBackgroundColor: p.panel,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          shape: smallShape,
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.text,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          side: BorderSide(color: p.divider),
          shape: smallShape,
          textStyle: text.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.gold,
          minimumSize: const Size(44, 44),
          shape: smallShape,
          textStyle: text.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: p.textMuted, minimumSize: const Size(44, 44)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: p.gold,
        foregroundColor: SynxColors.background,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: brightness == Brightness.dark ? Colors.white.withValues(alpha: 0.045) : p.panel,
        isDense: false,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        hintStyle: TextStyle(color: p.textMuted),
        labelStyle: TextStyle(color: p.textMuted),
        floatingLabelStyle: TextStyle(color: p.gold),
        prefixIconColor: p.textMuted,
        suffixIconColor: p.textMuted,
        border: border(Colors.transparent),
        enabledBorder: border(brightness == Brightness.dark ? Colors.white.withValues(alpha: 0.07) : Colors.transparent),
        focusedBorder: border(p.gold, 1.2),
        errorBorder: border(SynxColors.danger),
        focusedErrorBorder: border(SynxColors.danger, 1.2),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.panel,
        selectedColor: p.gold.withValues(alpha: 0.18),
        side: BorderSide(color: p.divider),
        labelStyle: text.labelMedium,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        indicatorColor: p.gold.withValues(alpha: 0.16),
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => text.labelSmall?.copyWith(color: s.contains(WidgetState.selected) ? p.gold : p.textMuted),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? p.gold : p.textMuted, size: 24),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: p.gold,
        unselectedLabelColor: p.textMuted,
        indicatorColor: p.gold,
        dividerColor: p.divider,
        labelStyle: text.labelLarge,
        unselectedLabelStyle: text.labelLarge,
        indicatorSize: TabBarIndicatorSize.label,
        tabAlignment: TabAlignment.start,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? p.gold.withValues(alpha: 0.16) : Colors.transparent,
          ),
          foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.gold : p.textMuted),
          side: WidgetStatePropertyAll(BorderSide(color: p.divider)),
          shape: WidgetStatePropertyAll(smallShape),
          textStyle: WidgetStatePropertyAll(text.labelMedium),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? SynxColors.background : p.textMuted,
        ),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.gold : p.panel),
        trackOutlineColor: WidgetStatePropertyAll(p.divider),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        side: BorderSide(color: p.textMuted, width: 1.4),
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.gold : Colors.transparent),
        checkColor: const WidgetStatePropertyAll(SynxColors.background),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: p.gold, linearTrackColor: p.panel, circularTrackColor: p.panel),
      listTileTheme: ListTileThemeData(
        iconColor: p.textMuted,
        textColor: p.text,
        shape: smallShape,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        minTileHeight: 52,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius + 4)),
        titleTextStyle: text.titleLarge,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: p.divider,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.panel,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusSmall)),
        textStyle: text.bodyMedium,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.panel,
        contentTextStyle: text.bodyMedium,
        actionTextColor: p.gold,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radiusSmall)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: p.panel, borderRadius: BorderRadius.circular(8)),
        textStyle: text.bodySmall,
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: p.card,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: p.panel,
        headerForegroundColor: p.text,
        todayBorder: BorderSide(color: p.gold),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius + 4)),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: p.card,
        hourMinuteColor: p.panel,
        dialBackgroundColor: p.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius + 4)),
      ),
      scrollbarTheme: ScrollbarThemeData(thumbColor: WidgetStatePropertyAll(p.divider), radius: const Radius.circular(8)),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        },
      ),
    );
  }
}
