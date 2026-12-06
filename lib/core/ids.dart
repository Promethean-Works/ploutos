import 'package:uuid/uuid.dart';

const _uuid = Uuid();

/// Time-ordered UUIDv7 for every new row.
String newId() => _uuid.v7();

/// 'YYYY-MM' key for [date], used by budget allocations.
String monthKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}';
