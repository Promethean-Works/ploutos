import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../core/money/money.dart';
import '../../banking/domain/bank_models.dart';

/// Supported date layouts, in detection order.
enum CsvDateFormat {
  isoYmd('YYYY-MM-DD'),
  dmy('DD/MM/YYYY'),
  mdy('MM/DD/YYYY'),
  ymdSlash('YYYY/MM/DD');

  const CsvDateFormat(this.label);
  final String label;

  /// Parses a date with any of `-`, `/` or `.` as separator; ignores a time
  /// part. Two-digit years are 20xx.
  DateTime? parse(String raw) {
    final s = raw.trim().split(RegExp(r'[ T]')).first;
    final parts = s.split(RegExp(r'[-/.]'));
    if (parts.length != 3 || parts.any((p) => int.tryParse(p) == null)) return null;
    final n = parts.map(int.parse).toList();
    final (y, m, d) = switch (this) {
      CsvDateFormat.isoYmd || CsvDateFormat.ymdSlash => (n[0], n[1], n[2]),
      CsvDateFormat.dmy => (n[2], n[1], n[0]),
      CsvDateFormat.mdy => (n[2], n[0], n[1]),
    };
    final year = y < 100 ? 2000 + y : y;
    if (m < 1 || m > 12 || d < 1 || d > 31 || year < 1900 || year > 2200) return null;
    final date = DateTime(year, m, d);
    return date.month == m ? date : null; // rejects 31/02
  }
}

/// Which column holds what. Amount is either one signed column or a
/// debit/credit pair.
class CsvMapping {
  const CsvMapping({
    required this.hasHeader,
    required this.dateColumn,
    required this.dateFormat,
    this.amountColumn,
    this.debitColumn,
    this.creditColumn,
    required this.payeeColumn,
    this.descriptionColumn,
    this.invertSign = false,
  });

  final bool hasHeader;
  final int dateColumn;
  final CsvDateFormat dateFormat;
  final int? amountColumn;
  final int? debitColumn;
  final int? creditColumn;
  final int payeeColumn;
  final int? descriptionColumn;

  /// For files where spending is positive (most card statements).
  final bool invertSign;

  bool get isValid => amountColumn != null || debitColumn != null || creditColumn != null;

  CsvMapping copyWith({
    bool? hasHeader,
    int? dateColumn,
    CsvDateFormat? dateFormat,
    int? Function()? amountColumn,
    int? Function()? debitColumn,
    int? Function()? creditColumn,
    int? payeeColumn,
    int? Function()? descriptionColumn,
    bool? invertSign,
  }) => CsvMapping(
    hasHeader: hasHeader ?? this.hasHeader,
    dateColumn: dateColumn ?? this.dateColumn,
    dateFormat: dateFormat ?? this.dateFormat,
    amountColumn: amountColumn != null ? amountColumn() : this.amountColumn,
    debitColumn: debitColumn != null ? debitColumn() : this.debitColumn,
    creditColumn: creditColumn != null ? creditColumn() : this.creditColumn,
    payeeColumn: payeeColumn ?? this.payeeColumn,
    descriptionColumn: descriptionColumn != null ? descriptionColumn() : this.descriptionColumn,
    invertSign: invertSign ?? this.invertSign,
  );
}

class CsvRowError {
  const CsvRowError(this.line, this.message);

  /// 1-based line in the file.
  final int line;
  final String message;
}

class CsvConversion {
  const CsvConversion(this.transactions, this.errors);
  final List<BankTransaction> transactions;
  final List<CsvRowError> errors;
}

abstract final class CsvMappingGuesser {
  static final _date = RegExp(
    r'^(date|data|datum|fecha|booking|booked|posted|transaction date|valuta|value date)',
    caseSensitive: false,
  );
  static final _amount = RegExp(r'^(amount|montante|valor|importe|betrag|montant|value|sum)', caseSensitive: false);
  static final _debit = RegExp(
    r'(debit|débito|debito|withdrawal|out|paid out|money out|saída|cargo)',
    caseSensitive: false,
  );
  static final _credit = RegExp(
    r'(credit|crédito|credito|deposit|in$|paid in|money in|entrada|abono)',
    caseSensitive: false,
  );
  static final _payee = RegExp(
    r'(payee|merchant|name|counterparty|beneficiário|beneficiario|empfänger|recipient)',
    caseSensitive: false,
  );
  static final _desc = RegExp(
    r'(description|descrição|descricao|descripción|concepto|memo|details|reference|verwendungszweck|movimento|narrative)',
    caseSensitive: false,
  );

  /// Guesses a mapping from the rows of a file.
  static CsvMapping guess(List<List<String>> rows) {
    if (rows.isEmpty) {
      return const CsvMapping(hasHeader: false, dateColumn: 0, dateFormat: CsvDateFormat.isoYmd, payeeColumn: 0);
    }
    final first = rows.first;
    final hasHeader =
        first.every((c) => Money.tryParse(c, 'EUR') == null && _anyDate(c) == null) &&
        first.any((c) => c.trim().isNotEmpty);
    final data = hasHeader ? rows.skip(1).take(50).toList() : rows.take(50).toList();
    final width = rows.map((r) => r.length).fold(0, (a, b) => a > b ? a : b);

    int? byHeader(RegExp re, {Set<int> exclude = const {}}) {
      if (!hasHeader) return null;
      for (var i = 0; i < first.length; i++) {
        if (!exclude.contains(i) && re.hasMatch(first[i].trim())) return i;
      }
      return null;
    }

    bool mostly(int col, bool Function(String) test) {
      final values = [
        for (final r in data)
          if (col < r.length && r[col].trim().isNotEmpty) r[col],
      ];
      return values.isNotEmpty && values.where(test).length >= values.length * 0.8;
    }

    final dateCol =
        byHeader(_date) ??
        List.generate(width, (i) => i).firstWhere((i) => mostly(i, (v) => _anyDate(v) != null), orElse: () => 0);
    final dateFormat = _detectFormat([
      for (final r in data)
        if (dateCol < r.length) r[dateCol],
    ]);

    int? amountCol = byHeader(_amount, exclude: {dateCol});
    int? debitCol, creditCol;
    if (amountCol == null) {
      debitCol = byHeader(_debit, exclude: {dateCol});
      creditCol = byHeader(_credit, exclude: {dateCol, ?debitCol});
    }
    if (amountCol == null && debitCol == null && creditCol == null) {
      for (var i = width - 1; i >= 0; i--) {
        if (i != dateCol && mostly(i, (v) => Money.tryParse(v, 'EUR') != null)) {
          amountCol = i;
          break;
        }
      }
    }
    final used = {dateCol, ?amountCol, ?debitCol, ?creditCol};
    final textCols = [
      for (var i = 0; i < width; i++)
        if (!used.contains(i) && !mostly(i, (v) => Money.tryParse(v, 'EUR') != null || _anyDate(v) != null)) i,
    ];
    final payeeCol = byHeader(_payee, exclude: used) ?? byHeader(_desc, exclude: used) ?? textCols.firstOrNull ?? 0;
    final descCol = byHeader(_desc, exclude: {...used, payeeCol});

    return CsvMapping(
      hasHeader: hasHeader,
      dateColumn: dateCol,
      dateFormat: dateFormat,
      amountColumn: amountCol,
      debitColumn: debitCol,
      creditColumn: creditCol,
      payeeColumn: payeeCol,
      descriptionColumn: descCol,
    );
  }

  static DateTime? _anyDate(String v) {
    for (final f in CsvDateFormat.values) {
      final d = f.parse(v);
      if (d != null) return d;
    }
    return null;
  }

  /// Chooses the format that parses the most samples, so one bad row does
  /// not decide it. A day above 12 tells DD/MM from MM/DD; on a tie DD/MM
  /// wins, as in most of the world.
  static CsvDateFormat _detectFormat(List<String> samples) {
    final values = samples.where((s) => s.trim().isNotEmpty).toList();
    var best = CsvDateFormat.dmy;
    var bestCount = 0;
    for (final f in [CsvDateFormat.isoYmd, CsvDateFormat.ymdSlash, CsvDateFormat.dmy, CsvDateFormat.mdy]) {
      final n = values.where((v) => f.parse(v) != null).length;
      if (n > bestCount) {
        best = f;
        bestCount = n;
      }
    }
    return best;
  }
}

abstract final class CsvConverter {
  /// Converts [rows] with [mapping] into transactions in [currency].
  /// Each gets a content-hash id (`csv:…#n`, n counting identical rows) so
  /// importing the same or an overlapping file again never duplicates.
  static CsvConversion convert(List<List<String>> rows, CsvMapping mapping, String currency) {
    final out = <BankTransaction>[];
    final errors = <CsvRowError>[];
    final seen = <String, int>{};
    final start = mapping.hasHeader ? 1 : 0;

    String cell(List<String> r, int? i) => i == null || i >= r.length ? '' : r[i].trim();

    for (var i = start; i < rows.length; i++) {
      final r = rows[i];
      final line = i + 1;
      final date = mapping.dateFormat.parse(cell(r, mapping.dateColumn));
      if (date == null) {
        errors.add(CsvRowError(line, 'Unreadable date "${cell(r, mapping.dateColumn)}"'));
        continue;
      }
      Money? amount;
      if (mapping.amountColumn != null) {
        amount = Money.tryParse(cell(r, mapping.amountColumn), currency);
      } else {
        final debitText = cell(r, mapping.debitColumn), creditText = cell(r, mapping.creditColumn);
        final debit = debitText.isEmpty ? Money.zero(currency) : Money.tryParse(debitText, currency);
        final credit = creditText.isEmpty ? Money.zero(currency) : Money.tryParse(creditText, currency);
        if (debit != null && credit != null && (debitText.isNotEmpty || creditText.isNotEmpty)) {
          amount = credit.abs() - debit.abs();
        }
      }
      if (amount == null) {
        errors.add(CsvRowError(line, 'Unreadable amount'));
        continue;
      }
      if (mapping.invertSign) amount = -amount;
      if (amount.isZero) continue;

      final payee = cell(r, mapping.payeeColumn);
      final description = cell(r, mapping.descriptionColumn);
      final key = '${date.toIso8601String()}|${amount.minor}|$payee|$description';
      final n = seen[key] = (seen[key] ?? 0) + 1;
      out.add(
        BankTransaction(
          externalId: 'csv:${sha1.convert(utf8.encode(key))}#$n',
          bookedOn: date,
          amount: amount,
          payee: payee.isEmpty ? (description.isEmpty ? 'Imported' : description) : payee,
          description: payee.isEmpty ? '' : description,
          status: BankTransactionStatus.booked,
        ),
      );
    }
    return CsvConversion(out, errors);
  }
}
