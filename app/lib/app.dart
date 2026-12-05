import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/app_controller.dart';
import 'core/l10n/strings.dart';
import 'core/theme/synx_colors.dart';
import 'core/theme/synx_theme.dart';
import 'features/auth/auth_screens.dart';
import 'features/shell/home_shell.dart';
import 'shared/widgets/premium.dart';
import 'shared/widgets/synx_logo.dart';

class SynxApp extends StatelessWidget {
  const SynxApp({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      controller: controller,
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => MaterialApp(
          title: 'SYNX',
          debugShowCheckedModeBanner: false,
          theme: SynxTheme.light(),
          darkTheme: SynxTheme.dark(),
          themeMode: controller.themeMode,
          locale: const Locale('pl'),
          supportedLocales: const [Locale('pl'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const _Gate(),
        ),
      ),
    );
  }
}

class _Gate extends StatelessWidget {
  const _Gate();

  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context);
    final Widget child = switch (c.status) {
      AppStatus.starting => const SplashScreen(),
      AppStatus.notConfigured => const NotConfiguredScreen(),
      AppStatus.failed => StartupErrorScreen(message: c.startupError ?? ''),
      AppStatus.signedOut => const LoginScreen(),
      AppStatus.signedIn => c.repo == null ? const SplashScreen() : const HomeShell(),
    };
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      child: KeyedSubtree(key: ValueKey(c.status), child: child),
    );
  }
}

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AmbientBackground(
      intensity: 1.4,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (context, v, child) => Opacity(
              opacity: v,
              child: Transform.scale(scale: 0.92 + 0.08 * v, child: child),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [context.synx.gold.withValues(alpha: 0.25), Colors.transparent]),
                  ),
                  child: const SynxLogo(size: 60, vertical: true),
                ),
                const SizedBox(height: 18),
                Text(
                  S.t.tagline.toUpperCase(),
                  style: context.text.labelSmall?.copyWith(color: context.synx.textMuted, letterSpacing: 2.4),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pokazywany, gdy aplikacja została zbudowana bez adresu Supabase.
class NotConfiguredScreen extends StatelessWidget {
  const NotConfiguredScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SynxLogo(size: 40),
                const SizedBox(height: 28),
                Text('Aplikacja nie jest jeszcze połączona z bazą', style: context.text.headlineSmall),
                const SizedBox(height: 12),
                Text(
                  'Ta wersja SYNX została zbudowana bez adresu serwera. Uzupełnij plik app/env/prod.json '
                  '(SUPABASE_URL i SUPABASE_ANON_KEY) albo sekrety w GitHub Actions i zbuduj aplikację ponownie. '
                  'Szczegóły są w instrukcji uruchomienia.',
                  style: context.text.bodyMedium?.copyWith(color: p.textMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class StartupErrorScreen extends StatelessWidget {
  const StartupErrorScreen({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline_rounded, size: 40, color: SynxColors.danger),
                const SizedBox(height: 16),
                Text('Nie udało się uruchomić SYNX', style: context.text.titleLarge),
                const SizedBox(height: 8),
                Text(message, textAlign: TextAlign.center, style: context.text.bodySmall),
                const SizedBox(height: 20),
                FilledButton(onPressed: () => AppScope.read(context).init(), child: Text(S.t.retry)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
