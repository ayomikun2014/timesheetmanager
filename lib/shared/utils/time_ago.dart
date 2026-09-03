import 'package:intl/intl.dart';

/// How long ago something happened, in plain words.
///
/// Shared by the submissions stream and the notification bell so "2 mins ago"
/// means the same thing wherever it appears.
String timeAgo(DateTime timestamp) {
  final diff = DateTime.now().difference(timestamp);

  // A device whose clock runs slightly fast can write a timestamp a few
  // seconds into the future. That should read as "Just now", not "in 4s".
  if (diff.isNegative || diff.inMinutes < 1) return 'Just now';

  if (diff.inMinutes < 60) return _plural(diff.inMinutes, 'min');
  if (diff.inHours < 24) return _plural(diff.inHours, 'hr');
  if (diff.inDays < 7) return _plural(diff.inDays, 'day');

  // Past a week "8 days ago" is harder to place than the date itself.
  final now = DateTime.now();
  return timestamp.year == now.year
      ? DateFormat('d MMM').format(timestamp)
      : DateFormat('d MMM y').format(timestamp);
}

String _plural(int value, String unit) =>
    '$value $unit${value == 1 ? '' : 's'} ago';
