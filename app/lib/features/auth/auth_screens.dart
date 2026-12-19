import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_controller.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/theme/synx_theme.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/premium.dart';
import '../../shared/widgets/synx_logo.dart';

enum _Mode { signIn, signUp, confirm, resetRequest, resetVerify }

/// Logowanie, rejestracja, potwierdzenie e-maila i reset hasła.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _password2 = TextEditingController();
  final _code = TextEditingController();
  final _first = TextEditingController();
  final _last = TextEditingController();
  _Mode _mode = _Mode.signIn;
  bool _busy = false;
  bool _obscure = true;
  String? _error;
  String? _info;

  SupabaseClient get _client => AppScope.read(context).client;

  @override
  void dispose() {
    for (final c in [_email, _password, _password2, _code, _first, _last]) {
      c.dispose();
    }
    super.dispose();
  }

  void _go(_Mode m) => setState(() {
    _mode = m;
    _error = null;
    _info = null;
    _code.clear();
  });

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    final email = _email.text.trim();
    try {
      switch (_mode) {
        case _Mode.signIn:
          await _client.auth.signInWithPassword(email: email, password: _password.text);
        case _Mode.signUp:
          final first = _first.text.trim();
          final last = _last.text.trim();
          final res = await _client.auth.signUp(
            email: email,
            password: _password.text,
            data: {'first_name': first, 'last_name': last, 'full_name': '$first $last'},
          );
          if (res.session == null && mounted) {
            setState(() {
              _mode = _Mode.confirm;
              _info = 'Wysłaliśmy wiadomość na $email. Kliknij link w e-mailu (albo wpisz kod), a potem zaloguj się.';
            });
          }
        case _Mode.confirm:
          await _client.auth.verifyOTP(email: email, token: _code.text.trim(), type: OtpType.signup);
        case _Mode.resetRequest:
          await _client.auth.resetPasswordForEmail(email);
          if (mounted) {
            setState(() {
              _mode = _Mode.resetVerify;
              _info = 'Jeśli konto istnieje, wysłaliśmy kod na $email. Wpisz go poniżej razem z nowym hasłem.';
            });
          }
        case _Mode.resetVerify:
          final newPassword = _password.text;
          await _client.auth.verifyOTP(email: email, token: _code.text.trim(), type: OtpType.recovery);
          await _client.auth.updateUser(UserAttributes(password: newPassword));
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = _authMessage(e));
    } catch (e) {
      if (mounted) setState(() => _error = 'Brak połączenia z serwerem. Sprawdź internet i spróbuj ponownie.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _authMessage(AuthException e) {
    final m = e.message.toLowerCase();
    if (m.contains('invalid login')) return 'Nieprawidłowy e-mail lub hasło.';
    if (m.contains('not confirmed')) return 'Najpierw potwierdź adres e-mail (link w wiadomości od SYNX).';
    if (m.contains('already registered') || m.contains('already been registered')) {
      return 'Konto z tym adresem już istnieje — zaloguj się.';
    }
    if (m.contains('expired') || m.contains('invalid') && m.contains('otp') || m.contains('token')) {
      return 'Kod jest nieprawidłowy lub wygasł. Poproś o nowy.';
    }
    if (m.contains('rate limit') || m.contains('too many')) return 'Zbyt wiele prób. Odczekaj chwilę.';
    if (m.contains('password') && (m.contains('weak') || m.contains('least'))) {
      return 'Hasło jest za słabe. Użyj co najmniej 8 znaków, liter i cyfr.';
    }
    if (m.contains('signups not allowed') || m.contains('signup is disabled')) return 'Rejestracja jest wyłączona.';
    return e.message;
  }

  String? _validateEmail(String? v) {
    final s = v?.trim() ?? '';
    if (s.isEmpty) return S.t.required;
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s)) return S.t.invalidEmail;
    return null;
  }

  String? _validatePassword(String? v) {
    if ((v ?? '').length < 8) return S.t.passwordTooShort;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final form = _buildForm(context);
    final card = GlassPanel(radius: 28, padding: EdgeInsets.all(wide ? 36 : 24), child: form);
    return AmbientBackground(
      animate: true,
      intensity: 1.3,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: wide
              ? Row(
                  children: [
                    const Expanded(flex: 5, child: _BrandPanel()),
                    Expanded(
                      flex: 4,
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(40),
                          child: FadeSlideIn(index: 2, child: card),
                        ),
                      ),
                    ),
                  ],
                )
              : Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 36, 20, 24),
                    child: Column(
                      children: [
                        const FadeSlideIn(child: _GlowingLogo(size: 56)),
                        const SizedBox(height: 12),
                        FadeSlideIn(
                          index: 1,
                          child: Text(
                            S.t.tagline.toUpperCase(),
                            style: context.text.labelSmall?.copyWith(color: context.synx.textMuted, letterSpacing: 2.4),
                          ),
                        ),
                        const SizedBox(height: 32),
                        FadeSlideIn(index: 2, child: card),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    final p = context.synx;
    final (title, subtitle, button) = switch (_mode) {
      _Mode.signIn => ('Witaj ponownie', 'Zaloguj się do swojego SYNX', S.t.signIn),
      _Mode.signUp => ('Załóż konto', 'Podaj swoje dane. Stanowisko nada Ci właściciel firmy.', S.t.signUp),
      _Mode.confirm => ('Potwierdź e-mail', 'Ostatni krok rejestracji', 'Potwierdź'),
      _Mode.resetRequest => (S.t.resetPassword, 'Wyślemy Ci kod na e-mail', 'Wyślij kod'),
      _Mode.resetVerify => ('Ustaw nowe hasło', 'Wpisz kod z wiadomości', 'Zmień hasło i zaloguj'),
    };

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: AutofillGroup(
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: context.text.headlineSmall),
              const SizedBox(height: 6),
              Text(subtitle, style: context.text.bodyMedium?.copyWith(color: p.textMuted)),
              const SizedBox(height: 28),
              if (_info != null) _Banner(text: _info!, color: p.gold, icon: Icons.mark_email_read_outlined),
              if (_error != null) _Banner(text: _error!, color: SynxColors.danger, icon: Icons.error_outline_rounded),
              if (_mode == _Mode.signUp) ...[
                TextFormField(
                  controller: _first,
                  textInputAction: TextInputAction.next,
                  textCapitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.givenName],
                  maxLength: 60,
                  decoration: const InputDecoration(
                    labelText: 'Imię',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                    counterText: '',
                  ),
                  validator: (v) => (v?.trim().isEmpty ?? true) ? 'Wpisz imię' : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _last,
                  textInputAction: TextInputAction.next,
                  textCapitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.familyName],
                  maxLength: 60,
                  decoration: const InputDecoration(
                    labelText: 'Nazwisko',
                    prefixIcon: Icon(Icons.badge_outlined),
                    counterText: '',
                  ),
                  validator: (v) => (v?.trim().isEmpty ?? true) ? 'Wpisz nazwisko' : null,
                ),
                const SizedBox(height: 14),
              ],
              TextFormField(
                controller: _email,
                enabled: _mode != _Mode.confirm && _mode != _Mode.resetVerify,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                decoration: InputDecoration(labelText: S.t.email, prefixIcon: const Icon(Icons.alternate_email_rounded)),
                validator: _validateEmail,
              ),
              if (_mode == _Mode.confirm || _mode == _Mode.resetVerify) ...[
                const SizedBox(height: 14),
                TextFormField(
                  controller: _code,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.next,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  decoration: InputDecoration(labelText: S.t.code, prefixIcon: const Icon(Icons.pin_outlined)),
                  validator: (v) => (v?.trim().length ?? 0) < 6 ? 'Wpisz kod z e-maila' : null,
                ),
              ],
              if (_mode == _Mode.signIn || _mode == _Mode.signUp || _mode == _Mode.resetVerify) ...[
                const SizedBox(height: 14),
                TextFormField(
                  controller: _password,
                  obscureText: _obscure,
                  textInputAction: _mode == _Mode.signIn ? TextInputAction.done : TextInputAction.next,
                  autofillHints: [_mode == _Mode.signIn ? AutofillHints.password : AutofillHints.newPassword],
                  onFieldSubmitted: (_) => _mode == _Mode.signIn ? _submit() : null,
                  decoration: InputDecoration(
                    labelText: _mode == _Mode.resetVerify ? S.t.newPassword : S.t.password,
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                    suffixIcon: IconButton(
                      icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => _obscure = !_obscure),
                      tooltip: _obscure ? 'Pokaż hasło' : 'Ukryj hasło',
                    ),
                  ),
                  validator: _mode == _Mode.signIn ? (v) => (v ?? '').isEmpty ? S.t.required : null : _validatePassword,
                ),
              ],
              if (_mode == _Mode.signUp || _mode == _Mode.resetVerify) ...[
                const SizedBox(height: 14),
                TextFormField(
                  controller: _password2,
                  obscureText: _obscure,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _submit(),
                  decoration: InputDecoration(labelText: S.t.passwordRepeat, prefixIcon: const Icon(Icons.lock_outline_rounded)),
                  validator: (v) => v != _password.text ? S.t.passwordsDiffer : null,
                ),
              ],
              if (_mode == _Mode.signIn)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(onPressed: () => _go(_Mode.resetRequest), child: Text(S.t.forgotPassword)),
                )
              else
                const SizedBox(height: 20),
              const SizedBox(height: 4),
              GoldButton(label: button, onPressed: _submit, busy: _busy, expand: true),
              const SizedBox(height: 20),
              if (_mode == _Mode.signIn)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('Nie masz konta?', style: context.text.bodyMedium?.copyWith(color: p.textMuted)),
                    TextButton(onPressed: () => _go(_Mode.signUp), child: Text(S.t.signUp)),
                  ],
                )
              else
                Center(
                  child: TextButton.icon(
                    onPressed: () => _go(_Mode.signIn),
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: const Text('Wróć do logowania'),
                  ),
                ),
              if (_mode == _Mode.resetVerify)
                Center(
                  child: TextButton(
                    onPressed: _busy ? null : () => _go(_Mode.resetRequest),
                    child: const Text('Wyślij kod ponownie'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.color, required this.icon});
  final String text;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(SynxTheme.radiusSmall),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: context.text.bodyMedium)),
        ],
      ),
    );
  }
}

/// Lewa część ekranu logowania na komputerze.
class _BrandPanel extends StatelessWidget {
  const _BrandPanel();

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    Widget feature(IconData icon, String title, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GlowIcon(icon, size: 42),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleSmall),
                const SizedBox(height: 2),
                Text(text, style: context.text.bodyMedium?.copyWith(color: p.textMuted)),
              ],
            ),
          ),
        ],
      ),
    );

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [p.card.withValues(alpha: 0.55), p.background.withValues(alpha: 0.2)],
        ),
        border: Border(right: BorderSide(color: Colors.white.withValues(alpha: 0.06))),
      ),
      padding: const EdgeInsets.all(56),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SynxLogo(size: 40),
          const Spacer(),
          Text('Twoja firma.', style: context.text.displaySmall?.copyWith(height: 1.1, fontSize: 46, letterSpacing: -1)),
          GoldText('Jeden system.', style: context.text.displaySmall?.copyWith(height: 1.15, fontSize: 46, letterSpacing: -1)),
          const SizedBox(height: 16),
          Text(
            'Zadania, kalendarz, projekty i notatki — zsynchronizowane\nna telefonie i komputerze.',
            style: context.text.bodyLarge?.copyWith(color: p.textMuted),
          ),
          const SizedBox(height: 40),
          feature(Icons.sync_rounded, 'Zawsze aktualne', 'Zmiana na telefonie od razu widoczna na komputerze.'),
          feature(Icons.cloud_off_outlined, 'Działa bez internetu', 'Pracuj offline — SYNX wyśle zmiany, gdy wróci zasięg.'),
          feature(Icons.shield_outlined, 'Bezpieczne dane', 'Każda firma widzi wyłącznie swoje informacje.'),
          const Spacer(),
          Text('© SYNX', style: context.text.bodySmall?.copyWith(color: p.textMuted)),
        ],
      ),
    );
  }
}

/// Logo z miękką złotą poświatą (ekran logowania i startowy).
class _GlowingLogo extends StatelessWidget {
  const _GlowingLogo({this.size = 56});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [context.synx.gold.withValues(alpha: 0.22), Colors.transparent]),
      ),
      child: SynxLogo(size: size, vertical: true),
    );
  }
}
