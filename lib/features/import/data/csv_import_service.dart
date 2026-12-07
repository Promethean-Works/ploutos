import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../banking/data/bank_sync_store.dart';
import '../../banking/domain/bank_models.dart';

/// Imports converted CSV transactions into a manual account.
class CsvImportService {
  CsvImportService(this._db) : _store = BankSyncStore(_db);
  final AppDatabase _db;
  final BankSyncStore _store;

  /// How many of [txs] are already in [accountId] (same content hash).
  Future<int> countExisting(String accountId, List<BankTransaction> txs) async =>
      (await _existingIds(accountId, txs)).length;

  /// Adds new rows and leaves already-imported ones untouched (so the
  /// user's categories and edits on them survive). Returns how many were added.
  Future<int> import(String accountId, List<BankTransaction> txs) async {
    final account = await (_db.select(_db.accounts)..where((a) => a.id.equals(accountId))).getSingle();
    if (account.institutionId != manualInstitutionId) {
      throw ArgumentError('CSV import is only for manual accounts');
    }
    if (txs.any((t) => t.amount.currency != account.currency)) {
      throw ArgumentError('Transactions must be in ${account.currency}');
    }
    final existing = await _existingIds(accountId, txs);
    final fresh = [
      for (final t in txs)
        if (!existing.contains(t.externalId)) (accountId, t),
    ];
    if (fresh.isEmpty) return 0;
    final r = await _store.applyIncremental(upserts: fresh, removed: const [], accountIds: [accountId]);
    return r.inserted;
  }

  Future<Set<String>> _existingIds(String accountId, List<BankTransaction> txs) async {
    final ids = [for (final t in txs) ?t.externalId];
    final found = <String>{};
    // Chunk to stay under SQLite's bound-variable limit.
    for (var i = 0; i < ids.length; i += 500) {
      final chunk = ids.sublist(i, i + 500 > ids.length ? ids.length : i + 500);
      final query = _db.selectOnly(_db.transactions)
        ..addColumns([_db.transactions.externalId])
        ..where(_db.transactions.accountId.equals(accountId) & _db.transactions.externalId.isIn(chunk));
      found.addAll((await query.get()).map((r) => r.read(_db.transactions.externalId)!));
    }
    return found;
  }
}
