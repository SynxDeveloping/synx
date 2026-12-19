import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:synx/app.dart';
import 'package:synx/core/app_controller.dart';
import 'package:synx/core/theme/synx_colors.dart';
import 'package:synx/core/theme/synx_theme.dart';
import 'package:synx/features/auth/auth_screens.dart';
import 'package:synx/shared/widgets/premium.dart';

void main() {
  // Poruszające się poświaty działają w nieskończoność — w testach je wyłączamy.
  setUpAll(() => AmbientBackground.animationsEnabled = false);

  testWidgets('Bez konfiguracji serwera pokazuje czytelny komunikat', (tester) async {
    final controller = AppController();
    await tester.pumpWidget(SynxApp(controller: controller));
    await controller.init();
    await tester.pumpAndSettle();
    expect(find.text('Aplikacja nie jest jeszcze połączona z bazą'), findsOneWidget);
  });

  testWidgets('Ekran logowania przełącza się na rejestrację i reset hasła', (tester) async {
    final controller = AppController();
    await tester.pumpWidget(
      AppScope(
        controller: controller,
        child: MaterialApp(theme: SynxTheme.dark(), home: const LoginScreen()),
      ),
    );
    expect(find.text('Witaj ponownie'), findsOneWidget);

    await _tap(tester, find.text('Załóż konto'));
    await tester.pumpAndSettle();
    expect(find.text('Imię'), findsOneWidget);
    expect(find.text('Nazwisko'), findsOneWidget);
    expect(find.textContaining('Stanowisko nada Ci właściciel'), findsOneWidget);
    expect(find.text('Powtórz hasło'), findsOneWidget);

    await _tap(tester, find.text('Wróć do logowania'));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Nie pamiętasz hasła?'));
    await tester.pumpAndSettle();
    expect(find.text('Wyślij kod'), findsOneWidget);
  });

  testWidgets('Walidacja formularza logowania', (tester) async {
    final controller = AppController();
    await tester.pumpWidget(
      AppScope(
        controller: controller,
        child: MaterialApp(theme: SynxTheme.dark(), home: const LoginScreen()),
      ),
    );
    await _tap(tester, find.widgetWithText(GoldButton, 'Zaloguj się'));
    await tester.pumpAndSettle();
    expect(find.text('To pole jest wymagane'), findsWidgets);
  });

  test('Motyw SYNX: ciemny, złoty akcent, kolory z identyfikacji', () {
    final dark = SynxTheme.dark();
    expect(dark.brightness, Brightness.dark);
    expect(dark.scaffoldBackgroundColor, const Color(0xFF0B0B0B));
    expect(dark.colorScheme.primary, const Color(0xFFC6A45C));
    expect(dark.extension<SynxPalette>()?.card, const Color(0xFF171717));
    expect(SynxTheme.light().brightness, Brightness.light);
  });
}

/// Przewija do elementu (ekran testowy jest mały) i klika.
Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
}
