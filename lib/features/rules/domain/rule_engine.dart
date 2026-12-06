import '../../../core/database/app_database.dart';

/// Pure, deterministic categorisation: the first enabled rule (lowest
/// priority number, then id) that matches wins.
abstract final class RuleEngine {
  static String? categorize(
    Iterable<CategoryRule> rules, {
    required String payee,
    required String description,
    required int amountMinor,
  }) {
    final ordered = rules.where((r) => r.isEnabled).toList()
      ..sort((a, b) {
        final p = a.priority.compareTo(b.priority);
        return p != 0 ? p : a.id.compareTo(b.id);
      });
    for (final r in ordered) {
      if (matches(r, payee: payee, description: description, amountMinor: amountMinor)) {
        return r.categoryId;
      }
    }
    return null;
  }

  static bool matches(
    CategoryRule r, {
    required String payee,
    required String description,
    required int amountMinor,
  }) {
    final abs = amountMinor.abs();
    if (r.minAmountMinor != null && abs < r.minAmountMinor!) return false;
    if (r.maxAmountMinor != null && abs > r.maxAmountMinor!) return false;
    final haystack = _norm(r.field == 'description' ? description : payee);
    final needle = _norm(r.pattern);
    if (needle.isEmpty) return false;
    return switch (r.operator) {
      'equals' => haystack == needle,
      'starts_with' => haystack.startsWith(needle),
      _ => haystack.contains(needle),
    };
  }

  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
}
