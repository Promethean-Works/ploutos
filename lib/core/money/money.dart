import 'package:intl/intl.dart';

/// An exact amount of money: integer minor units (cents) plus an ISO 4217 code.
///
/// Never use `double` for stored amounts. Negative = outflow, positive = inflow.
final class Money implements Comparable<Money> {
  const Money(this.minor, this.currency);

  const Money.zero(this.currency) : minor = 0;

  /// Parses user input such as `12.5`, `-1 234,56` or `1.234,56`.
  /// Returns null when [text] is not a number.
  static Money? tryParse(String text, String currency) {
    final digits = minorUnitDigits(currency);
    var s = text.trim().replaceAll(RegExp(r'[\s €$£]'), '');
    if (s.isEmpty) return null;
    final negative = s.startsWith('-');
    if (negative || s.startsWith('+')) s = s.substring(1);

    // The last '.' or ',' followed by 1..digits digits is the decimal mark;
    // every other separator is a thousands separator.
    final lastSep = s.lastIndexOf(RegExp(r'[.,]'));
    String whole = s, fraction = '';
    if (lastSep >= 0 && s.length - lastSep - 1 <= digits && s.length - lastSep - 1 > 0) {
      whole = s.substring(0, lastSep);
      fraction = s.substring(lastSep + 1);
    }
    whole = whole.replaceAll(RegExp(r'[.,]'), '');
    if (whole.isEmpty) whole = '0';
    if (!RegExp(r'^\d+$').hasMatch(whole) || !RegExp(r'^\d*$').hasMatch(fraction)) {
      return null;
    }
    final minor =
        int.parse(whole) * _pow10(digits) + (fraction.isEmpty ? 0 : int.parse(fraction.padRight(digits, '0')));
    return Money(negative ? -minor : minor, currency);
  }

  /// Parses a machine decimal string such as `"12.30"` or `"-0.5"` (API
  /// payloads: `.` decimal mark, no grouping). Throws [FormatException].
  factory Money.fromDecimal(String text, String currency) {
    final m = RegExp(r'^([+-])?(\d+)(?:\.(\d+))?$').firstMatch(text.trim());
    if (m == null) throw FormatException('Not a decimal amount', text);
    final digits = minorUnitDigits(currency);
    var fraction = m.group(3) ?? '';
    if (fraction.length > digits) {
      if (fraction.substring(digits).replaceAll('0', '').isNotEmpty) {
        throw FormatException('More precision than $currency allows', text);
      }
      fraction = fraction.substring(0, digits);
    }
    final minor =
        int.parse(m.group(2)!) * _pow10(digits) + (fraction.isEmpty ? 0 : int.parse(fraction.padRight(digits, '0')));
    return Money(m.group(1) == '-' ? -minor : minor, currency);
  }

  final int minor;
  final String currency;

  bool get isNegative => minor < 0;
  bool get isZero => minor == 0;

  Money operator +(Money other) {
    _check(other);
    return Money(minor + other.minor, currency);
  }

  Money operator -(Money other) {
    _check(other);
    return Money(minor - other.minor, currency);
  }

  Money operator -() => Money(-minor, currency);

  Money abs() => Money(minor.abs(), currency);

  /// Formats for display, e.g. `€1,234.56` / `-€4.80`. [signed] adds `+` to inflows.
  String format({String? locale, bool signed = false}) {
    final digits = minorUnitDigits(currency);
    final f = NumberFormat.simpleCurrency(locale: locale, name: currency, decimalDigits: digits);
    final text = f.format(minor.abs() / _pow10(digits));
    if (minor < 0) return '-$text';
    if (signed && minor > 0) return '+$text';
    return text;
  }

  /// Number of decimal places for [currency] (JPY 0, most others 2).
  static int minorUnitDigits(String currency) => switch (currency) {
    'JPY' || 'KRW' || 'ISK' || 'CLP' || 'VND' || 'HUF' => 0,
    'BHD' || 'KWD' || 'OMR' || 'JOD' || 'TND' => 3,
    _ => 2,
  };

  static int _pow10(int n) {
    var r = 1;
    for (var i = 0; i < n; i++) {
      r *= 10;
    }
    return r;
  }

  void _check(Money other) {
    if (other.currency != currency) {
      throw ArgumentError('Currency mismatch: $currency vs ${other.currency}');
    }
  }

  @override
  int compareTo(Money other) {
    _check(other);
    return minor.compareTo(other.minor);
  }

  @override
  bool operator ==(Object other) => other is Money && other.minor == minor && other.currency == currency;

  @override
  int get hashCode => Object.hash(minor, currency);

  @override
  String toString() => 'Money($minor $currency)';
}
