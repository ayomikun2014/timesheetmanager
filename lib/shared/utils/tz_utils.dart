/// `TZDateTime.toUtc()` (from `package:timezone`) returns another
/// `TZDateTime`, not a plain core [DateTime] — and `TZDateTime.toLocal()`
/// does not resolve against this device's real system offset the way
/// [DateTime.toLocal] does, so chaining `.toUtc().toLocal()` on a
/// `TZDateTime` silently no-ops instead of converting.
///
/// This strips any [DateTime] (including a `TZDateTime`) down to a genuine
/// core [DateTime] at the same UTC instant, so a `.toLocal()` call on the
/// result converts correctly afterwards. Anywhere a zoned instant needs to
/// end up in the viewer's own local time, it must pass through this first.
DateTime toPlainUtc(DateTime value) => DateTime.fromMillisecondsSinceEpoch(
  value.toUtc().millisecondsSinceEpoch,
  isUtc: true,
);
