/// Formatowanie dat po polsku (bez zależności od danych lokalizacyjnych).
abstract final class Dates {
  static const months = [
    'stycznia',
    'lutego',
    'marca',
    'kwietnia',
    'maja',
    'czerwca',
    'lipca',
    'sierpnia',
    'września',
    'października',
    'listopada',
    'grudnia',
  ];
  static const monthsNominative = [
    'Styczeń',
    'Luty',
    'Marzec',
    'Kwiecień',
    'Maj',
    'Czerwiec',
    'Lipiec',
    'Sierpień',
    'Wrzesień',
    'Październik',
    'Listopad',
    'Grudzień',
  ];
  static const monthsShort = ['sty', 'lut', 'mar', 'kwi', 'maj', 'cze', 'lip', 'sie', 'wrz', 'paź', 'lis', 'gru'];
  static const weekdays = ['poniedziałek', 'wtorek', 'środa', 'czwartek', 'piątek', 'sobota', 'niedziela'];
  static const weekdaysShort = ['Pn', 'Wt', 'Śr', 'Cz', 'Pt', 'So', 'Nd'];

  static DateTime dayStart(DateTime d) => DateTime(d.year, d.month, d.day);
  static DateTime dayEnd(DateTime d) => DateTime(d.year, d.month, d.day).add(const Duration(days: 1));
  static bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
  static bool isToday(DateTime d) => sameDay(d, DateTime.now());

  /// Początek tygodnia (domyślnie poniedziałek).
  static DateTime weekStart(DateTime d, {int startsOn = 1}) {
    final s = dayStart(d);
    final dow = s.weekday % 7; // niedziela = 0
    final diff = (dow - startsOn) % 7;
    return DateTime(s.year, s.month, s.day - diff);
  }

  static DateTime addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n, d.hour, d.minute);
  static DateTime addMonths(DateTime d, int n) {
    final m = DateTime(d.year, d.month + n, 1);
    final last = DateTime(m.year, m.month + 1, 0).day;
    return DateTime(m.year, m.month, d.day > last ? last : d.day);
  }

  static String two(int v) => v.toString().padLeft(2, '0');
  static String time(DateTime d) => '${two(d.hour)}:${two(d.minute)}';

  /// "3 grudnia 2026"
  static String long(DateTime d) => '${d.day} ${months[d.month - 1]} ${d.year}';

  /// "wtorek, 1 grudnia"
  static String weekdayLong(DateTime d) => '${weekdays[d.weekday - 1]}, ${d.day} ${months[d.month - 1]}';

  /// "1 gru" lub "1 gru 2027" gdy inny rok
  static String short(DateTime d) {
    final now = DateTime.now();
    final base = '${d.day} ${monthsShort[d.month - 1]}';
    return d.year == now.year ? base : '$base ${d.year}';
  }

  /// "01.12.2026"
  static String numeric(DateTime d) => '${two(d.day)}.${two(d.month)}.${d.year}';

  /// "Grudzień 2026"
  static String monthYear(DateTime d) => '${monthsNominative[d.month - 1]} ${d.year}';

  /// Przyjazny opis terminu: "Dziś, 14:00", "Jutro", "Wczoraj", "3 gru, 09:30".
  static String relative(DateTime d, {bool withTime = true}) {
    final now = DateTime.now();
    final diff = dayStart(d).difference(dayStart(now)).inDays;
    final t = withTime && (d.hour != 0 || d.minute != 0) ? ', ${time(d)}' : '';
    if (diff == 0) return 'Dziś$t';
    if (diff == 1) return 'Jutro$t';
    if (diff == -1) return 'Wczoraj$t';
    if (diff > 1 && diff < 7) return '${_cap(weekdays[d.weekday - 1])}$t';
    return '${short(d)}$t';
  }

  /// "5 min temu", "2 godz. temu", "wczoraj", "3 gru"
  static String ago(DateTime d) {
    final diff = DateTime.now().difference(d);
    if (diff.inMinutes < 1) return 'przed chwilą';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min temu';
    if (diff.inHours < 24 && isToday(d)) return '${diff.inHours} godz. temu';
    if (sameDay(d, DateTime.now().subtract(const Duration(days: 1)))) return 'wczoraj, ${time(d)}';
    return short(d);
  }

  static String greeting(DateTime now) {
    if (now.hour < 5) return 'Dobry wieczór';
    if (now.hour < 12) return 'Dzień dobry';
    if (now.hour < 18) return 'Dzień dobry';
    return 'Dobry wieczór';
  }

  static String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
  static String capitalize(String s) => _cap(s);
}

/// Polska odmiana liczebników: 1 zadanie, 2 zadania, 5 zadań.
String plural(int n, String one, String few, String many) {
  if (n == 1) return one;
  final m10 = n % 10, m100 = n % 100;
  if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return few;
  return many;
}

String formatBytes(int? bytes) {
  if (bytes == null) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}
