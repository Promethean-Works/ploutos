import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/ids.dart';
import '../../rules/domain/rule_engine.dart';
import '../domain/bank_models.dart';

/// Writes provider-neutral sync results into the ledger. Idempotent: running
/// the same sync twice changes nothing.
class BankSyncStore {
  BankSyncStore(this._db);
  final AppDatabase _db;

  /// Upserts [accounts] under [institutionId], matched by `externalId`.
  /// User-edited fields (name, archived, order) are kept on update.
  /// Returns externalId → local account id.
  Future<Map<String, String>> applyAccounts(String institutionId, List<BankAccount> accounts) =>
      _db.transaction(() async {
        final existing = await (_db.select(_db.accounts)..where((a) => a.institutionId.equals(institutionId))).get();
        final byExternal = {for (final a in existing) a.externalId: a};
        var order = await _db.accounts.count().getSingle();
        final ids = <String, String>{};
        for (final a in accounts) {
          final found = byExternal[a.externalId];
          if (found != null) {
            await (_db.update(_db.accounts)..where((r) => r.id.equals(found.id))).write(
              AccountsCompanion(
                providerRef: Value(a.providerRef),
                reportedBalanceMinor: Value(a.balance?.minor ?? found.reportedBalanceMinor),
                creditLimitMinor: Value(a.creditLimit?.minor.abs() ?? found.creditLimitMinor),
                mask: Value(a.mask ?? found.mask),
              ),
            );
            ids[a.externalId] = found.id;
          } else {
            final id = newId();
            await _db
                .into(_db.accounts)
                .insert(
                  AccountsCompanion.insert(
                    id: id,
                    institutionId: institutionId,
                    externalId: Value(a.externalId),
                    providerRef: Value(a.providerRef),
                    name: a.name,
                    type: a.type.dbValue,
                    currency: a.currency,
                    reportedBalanceMinor: Value(a.balance?.minor),
                    creditLimitMinor: Value(a.creditLimit?.minor.abs()),
                    mask: Value(a.mask),
                    sortOrder: Value(order++),
                    createdAt: DateTime.now(),
                  ),
                );
            ids[a.externalId] = id;
          }
        }
        return ids;
      });

  /// Applies one account's transactions. Booked ones are upserted by
  /// `externalId` (category and notes are kept); pending ones replace the
  /// previous pending set, since banks re-issue them when they book.
  Future<({int inserted, int updated})> applyTransactions(String accountId, List<BankTransaction> txs) =>
      _db.transaction(() async {
        final cat = await _categorizer();
        await (_db.delete(
          _db.transactions,
        )..where((t) => t.accountId.equals(accountId) & t.status.equals('pending'))).go();

        final booked = txs.where((t) => t.status == BankTransactionStatus.booked && t.externalId != null);
        final existing = await (_db.select(
          _db.transactions,
        )..where((t) => t.accountId.equals(accountId) & t.externalId.isIn(booked.map((t) => t.externalId!)))).get();
        final byExternal = {for (final t in existing) t.externalId!: t};

        var inserted = 0, updated = 0;
        final seen = <String>{};
        for (final t in txs) {
          final ext = t.externalId;
          if (ext != null && !seen.add(ext)) continue; // duplicate within one payload
          final found = ext == null ? null : byExternal[ext];
          if (found != null) {
            final changed =
                found.amountMinor != t.amount.minor ||
                found.bookedOn != t.bookedOn ||
                found.payee != t.payee ||
                found.description != t.description;
            if (changed) {
              await (_db.update(_db.transactions)..where((r) => r.id.equals(found.id))).write(
                TransactionsCompanion(
                  amountMinor: Value(t.amount.minor),
                  currency: Value(t.amount.currency),
                  bookedOn: Value(t.bookedOn),
                  payee: Value(t.payee),
                  description: Value(t.description),
                ),
              );
              updated++;
            }
            continue;
          }
          if (t.status == BankTransactionStatus.pending && ext != null && byExternal.containsKey(ext)) continue;

          final (categoryId, source) = cat(t);
          await _db
              .into(_db.transactions)
              .insert(
                TransactionsCompanion.insert(
                  id: newId(),
                  accountId: accountId,
                  // Pending ids are not stable; keep them out of the unique key.
                  externalId: Value(t.status == BankTransactionStatus.booked ? ext : null),
                  bookedOn: t.bookedOn,
                  amountMinor: t.amount.minor,
                  currency: t.amount.currency,
                  payee: t.payee,
                  description: Value(t.description),
                  status: Value(t.status.name),
                  categoryId: Value(categoryId),
                  categorySource: Value(source),
                  createdAt: DateTime.now(),
                ),
              );
          inserted++;
        }
        return (inserted: inserted, updated: updated);
      });

  /// Applies an incremental change set (Plaid `/transactions/sync`), where
  /// every transaction, pending or booked, has a stable id.
  /// [upserts] pairs a local account id with a transaction; [removed] are
  /// provider transaction ids to delete.
  Future<({int inserted, int updated, int removed})> applyIncremental({
    required List<(String accountId, BankTransaction tx)> upserts,
    required Iterable<String> removed,
    required Iterable<String> accountIds,
  }) => _db.transaction(() async {
    final cat = await _categorizer();
    final ids = accountIds.toList();
    var deleted = 0;
    final removedList = removed.toList();
    if (removedList.isNotEmpty && ids.isNotEmpty) {
      deleted = await (_db.delete(
        _db.transactions,
      )..where((t) => t.accountId.isIn(ids) & t.externalId.isIn(removedList))).go();
    }
    var inserted = 0, updated = 0;
    for (final (accountId, t) in upserts) {
      final ext = t.externalId;
      if (ext == null) continue;
      final found = await (_db.select(
        _db.transactions,
      )..where((r) => r.accountId.equals(accountId) & r.externalId.equals(ext))).getSingleOrNull();
      if (found != null) {
        await (_db.update(_db.transactions)..where((r) => r.id.equals(found.id))).write(
          TransactionsCompanion(
            amountMinor: Value(t.amount.minor),
            currency: Value(t.amount.currency),
            bookedOn: Value(t.bookedOn),
            payee: Value(t.payee),
            description: Value(t.description),
            status: Value(t.status.name),
          ),
        );
        updated++;
        continue;
      }
      final (categoryId, source) = cat(t);
      await _db
          .into(_db.transactions)
          .insert(
            TransactionsCompanion.insert(
              id: newId(),
              accountId: accountId,
              externalId: Value(ext),
              bookedOn: t.bookedOn,
              amountMinor: t.amount.minor,
              currency: t.amount.currency,
              payee: t.payee,
              description: Value(t.description),
              status: Value(t.status.name),
              categoryId: Value(categoryId),
              categorySource: Value(source),
              createdAt: DateTime.now(),
            ),
          );
      inserted++;
    }
    return (inserted: inserted, updated: updated, removed: deleted);
  });

  /// Rules first, then the provider's hint if that category still exists.
  Future<(String?, String) Function(BankTransaction)> _categorizer() async {
    final rules = await _db.select(_db.categoryRules).get();
    final valid = {for (final c in await _db.select(_db.categories).get()) c.id};
    return (BankTransaction t) {
      final byRule = RuleEngine.categorize(
        rules,
        payee: t.payee,
        description: t.description,
        amountMinor: t.amount.minor,
      );
      if (byRule != null) return (byRule, 'rule');
      final hint = t.categoryHint;
      if (hint != null && valid.contains(hint)) return (hint, 'bank');
      return (null, 'none');
    };
  }

  /// Latest booked date for [accountId], to choose the next sync window.
  Future<DateTime?> lastBookedOn(String accountId) async {
    final maxDate = _db.transactions.bookedOn.max();
    final q = _db.selectOnly(_db.transactions)
      ..addColumns([maxDate])
      ..where(_db.transactions.accountId.equals(accountId) & _db.transactions.status.equals('booked'));
    return (await q.getSingle()).read(maxDate);
  }
}
