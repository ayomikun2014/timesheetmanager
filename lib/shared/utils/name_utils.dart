/// Helpers for handling worker names consistently across the app.
///
/// The system treats a name case-insensitively: "Funsho", "funsho" and "FUNSHO"
/// are the same account. We therefore store the *normalized* (lowercased,
/// whitespace-collapsed) form as the canonical username, and present a friendly
/// Title Cased version in the UI.
class NameUtils {
  /// Canonical, storable form of a name: trimmed, lowercased, inner whitespace
  /// collapsed to single spaces.
  static String normalize(String input) {
    return input.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Human-friendly display form: each word capitalized. Input may be the
  /// normalized (lowercase) username or any raw string.
  static String display(String input) {
    final normalized = normalize(input);
    if (normalized.isEmpty) return '';
    return normalized
        .split(' ')
        .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }
}
