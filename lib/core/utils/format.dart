import 'package:intl/intl.dart';

String formatMinutes(int? m) {
  if (m == null || m <= 0) return '—';
  if (m < 60) return '$m min';
  final h = m ~/ 60;
  final r = m % 60;
  return r == 0 ? '$h h' : '$h h ${r.toString().padLeft(2, '0')}';
}

final _dateFmt = DateFormat('d MMM y', 'fr_FR');
final _dayFmt = DateFormat('EEEE d MMMM', 'fr_FR');
final _shortDayFmt = DateFormat('EEE d', 'fr_FR');
final _monthFmt = DateFormat('MMMM y', 'fr_FR');

String formatDate(DateTime d) => _dateFmt.format(d);
String formatDay(DateTime d) => _capitalize(_dayFmt.format(d));
String formatShortDay(DateTime d) => _capitalize(_shortDayFmt.format(d));
String formatMonth(DateTime d) => _capitalize(_monthFmt.format(d));

String formatRelative(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'aujourd\'hui';
  if (diff == 1) return 'hier';
  if (diff < 7) return 'il y a $diff jours';
  if (diff < 30) return 'il y a ${diff ~/ 7} semaine${diff >= 14 ? 's' : ''}';
  if (diff < 365) return 'il y a ${diff ~/ 30} mois';
  return 'le ${formatDate(d)}';
}

String dayKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime parseDayKey(String k) {
  final p = k.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

DateTime startOfWeek(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  return day.subtract(Duration(days: day.weekday - 1));
}

String plural(int n, String one, [String? many]) => '$n ${n > 1 ? (many ?? '${one}s') : one}';

String _capitalize(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String greeting() {
  final h = DateTime.now().hour;
  if (h < 5) return 'Bonsoir';
  if (h < 18) return 'Bonjour';
  return 'Bonsoir';
}
