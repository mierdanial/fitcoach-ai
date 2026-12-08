/// The app's single set of date and time formats (day-month-year, 24-hour).
class AppDate {
  static const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static const monthsLong = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];
  static const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const weekdaysLong = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  /// "1 Dec"
  static String short(DateTime d) => '${d.day} ${months[d.month - 1]}';

  /// "1 Dec 2026"
  static String date(DateTime d) => '${short(d)} ${d.year}';

  /// "Mon, 1 Dec"
  static String day(DateTime d) => '${weekdays[d.weekday - 1]}, ${short(d)}';

  /// "Mon, 1 Dec 2026"
  static String full(DateTime d) => '${day(d)} ${d.year}';

  /// "Monday, 1 December 2026"
  static String long(DateTime d) =>
      '${weekdaysLong[d.weekday - 1]}, ${d.day} ${monthsLong[d.month - 1]} ${d.year}';

  /// "09:30"
  static String time(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  /// "30 Nov – 6 Dec 2026", or "1 – 7 Dec 2026" within one month.
  static String range(DateTime a, DateTime b) {
    if (a.year != b.year) return '${date(a)} – ${date(b)}';
    if (a.month != b.month) return '${short(a)} – ${date(b)}';
    return '${a.day} – ${date(b)}';
  }
}
