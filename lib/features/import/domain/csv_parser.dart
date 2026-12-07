import 'dart:convert';

/// RFC 4180 CSV reading with delimiter detection, quoted fields, escaped
/// quotes, embedded newlines, a UTF-8 BOM and a Latin-1 fallback.
abstract final class CsvParser {
  static const delimiters = [',', ';', '\t', '|'];

  /// Decodes file bytes: UTF-8 (BOM stripped), else Latin-1 (Windows exports).
  static String decode(List<int> bytes) {
    var b = bytes;
    if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) b = b.sublist(3);
    try {
      return utf8.decode(b);
    } on FormatException {
      return latin1.decode(b);
    }
  }

  /// Picks the delimiter that splits the first lines into the most
  /// consistent, widest columns.
  static String detectDelimiter(String text) {
    final sample = text.split(RegExp(r'\r?\n')).where((l) => l.trim().isNotEmpty).take(10).toList();
    var best = ',';
    var bestScore = -1;
    for (final d in delimiters) {
      final counts = [for (final line in sample) parse(line, delimiter: d).firstOrNull?.length ?? 0];
      if (counts.isEmpty) continue;
      final first = counts.first;
      if (first < 2) continue;
      final consistent = counts.where((c) => c == first).length;
      final score = consistent * 100 + first;
      if (score > bestScore) {
        bestScore = score;
        best = d;
      }
    }
    return best;
  }

  /// Parses [text] into rows of fields. Blank lines are dropped.
  static List<List<String>> parse(String text, {String? delimiter}) {
    final d = delimiter ?? detectDelimiter(text);
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    var fieldStarted = false;

    void endField() {
      row.add(field.toString());
      field.clear();
      fieldStarted = false;
    }

    void endRow() {
      endField();
      if (!(row.length == 1 && row.first.trim().isEmpty)) rows.add(row);
      row = <String>[];
    }

    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (inQuotes) {
        if (c == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(c);
        }
      } else if (c == '"' && !fieldStarted) {
        inQuotes = true;
        fieldStarted = true;
      } else if (c == d) {
        endField();
      } else if (c == '\n' || c == '\r') {
        if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        endRow();
      } else {
        field.write(c);
        fieldStarted = true;
      }
    }
    if (field.isNotEmpty || row.isNotEmpty) endRow();
    return [
      for (final r in rows) [for (final f in r) f.trim()],
    ];
  }
}
