import 'package:intl/intl.dart';

class WeekHelper {
  static final NumberFormat _nairaFormatter = NumberFormat.currency(
    symbol: '₦',
    decimalDigits: 0,
  );

  /// Formats double amount into ₦ currency string (e.g. ₦9,333)
  static String formatNaira(double amount) {
    return _nairaFormatter.format(amount.round());
  }

  /// Calculates the Monday of the week for a given date
  static DateTime getMonday(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    return d.subtract(Duration(days: d.weekday - 1));
  }

  /// Calculates the Saturday of the week for a given date (Monday + 5 days)
  static DateTime getSaturday(DateTime date) {
    final monday = getMonday(date);
    return monday.add(const Duration(days: 5));
  }

  /// Calculates the Sunday of the week for a given date (Monday + 6 days)
  static DateTime getSunday(DateTime date) {
    final monday = getMonday(date);
    return monday.add(const Duration(days: 6));
  }

  /// Generates weekId e.g. "2026-W31" using standard ISO 8601 week calculation
  static String getWeekId(DateTime date) {
    final monday = getMonday(date);
    final thursday = monday.add(const Duration(days: 3));
    final isoYear = thursday.year;
    final firstThursdayOfYear = DateTime(isoYear, 1, 4);
    final firstMondayOfYear = getMonday(firstThursdayOfYear);
    final weekNum =
        1 + (monday.difference(firstMondayOfYear).inDays / 7).round();
    final weekStr = weekNum.toString().padLeft(2, '0');
    return '$isoYear-W$weekStr';
  }

  /// Formats date range e.g. "Mon 27 July to Sunday 2 Aug"
  static String formatWeekRange(DateTime date) {
    final monday = getMonday(date);
    final sunday = getSunday(date);
    final mondayStr = DateFormat('EEE d MMMM').format(monday);
    final sundayStr = DateFormat('EEEE d MMM').format(sunday);
    return '$mondayStr to $sundayStr';
  }

  /// Compact Monday–Sunday range, e.g. "Mon 27 July to Sunday 2 Aug"
  static String formatWeekRangeShort(DateTime date) {
    final monday = getMonday(date);
    final sunday = getSunday(date);
    final mondayStr = DateFormat('EEE d MMMM').format(monday);
    final sundayStr = DateFormat('EEEE d MMM').format(sunday);
    return '$mondayStr to $sundayStr';
  }

  /// Resolves the Monday anchor date of a given weekId (e.g. "2026-W31").
  /// Exact mathematical inverse of getWeekId.
  static DateTime dateFromWeekId(String weekId) {
    try {
      final parts = weekId.split('-W');
      final year = int.parse(parts[0]);
      final week = int.parse(parts[1]);
      final firstThursdayOfYear = DateTime(year, 1, 4);
      final firstMondayOfYear = getMonday(firstThursdayOfYear);
      final candidate = firstMondayOfYear.add(Duration(days: (week - 1) * 7));
      return DateTime(candidate.year, candidate.month, candidate.day);
    } catch (_) {
      return getMonday(DateTime.now());
    }
  }

  /// Generates a list of recent weekIds (e.g. current week + 5 past weeks)
  static List<String> getRecentWeekIds([int count = 6]) {
    final List<String> list = [];
    var current = DateTime.now();
    for (int i = 0; i < count; i++) {
      list.add(getWeekId(current));
      current = current.subtract(const Duration(days: 7));
    }
    return list;
  }

  /// Helper for week filter chips and labels from weekId
  static String getWeekRangeLabel(String weekId) {
    return formatWeekRangeShort(dateFromWeekId(weekId));
  }

  /// Formats total minutes e.g. "2h 40m" or "45m"
  static String formatMinutes(int minutes) {
    if (minutes <= 0) return '0m';
    final hrs = minutes ~/ 60;
    final mins = minutes % 60;
    if (hrs == 0) return '${mins}m';
    if (mins == 0) return '${hrs}h';
    return '${hrs}h ${mins}m';
  }

  /// Formats date to "22 Jul"
  static String formatDateShort(DateTime date) {
    return DateFormat('dd MMM').format(date);
  }

  /// Compact Monday–Sunday range for tight labels, e.g. "27 Jul – 2 Aug".
  /// Use where the full "Mon 27 July to Sunday 2 Aug" form is too long.
  static String formatWeekRangeCompact(DateTime date) {
    final fmt = DateFormat('d MMM');
    return '${fmt.format(getMonday(date))} – ${fmt.format(getSunday(date))}';
  }

  /// Recent week Monday anchor dates (current week first), for building
  /// history lists with proper date ranges.
  static List<DateTime> getRecentWeekMondays([int count = 6]) {
    final List<DateTime> list = [];
    var current = DateTime.now();
    for (int i = 0; i < count; i++) {
      list.add(getMonday(current));
      current = current.subtract(const Duration(days: 7));
    }
    return list;
  }
}
