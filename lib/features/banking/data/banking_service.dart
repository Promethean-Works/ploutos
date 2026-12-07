import '../../../core/database/app_database.dart';
import '../domain/bank_models.dart';
import 'enable_banking/enable_banking_connector.dart';
import 'plaid/plaid_connector.dart';

/// Provider-agnostic entry point for screens: routes each connection to its
/// connector.
class BankingService {
  BankingService({
    required AppDatabase db,
    required this.enableBanking,
    required this.plaid,
    DateTime Function()? clock,
  }) : _db = db,
       _now = clock ?? DateTime.now;

  final AppDatabase _db;
  final EnableBankingConnector enableBanking;
  final PlaidConnector plaid;
  final DateTime Function() _now;

  /// Plaid has no PSD2 refresh quota, so it can refresh more often.
  static const plaidInterval = Duration(hours: 1);
  static const enableBankingInterval = Duration(hours: 6);

  Future<SyncResult> sync(Institution inst) => switch (inst.provider) {
    PlaidConnector.provider => plaid.sync(inst.id),
    EnableBankingConnector.provider => enableBanking.sync(inst.id),
    _ => Future.value(const SyncResult(accounts: 0, inserted: 0, updated: 0)),
  };

  Future<void> disconnect(Institution inst) => switch (inst.provider) {
    PlaidConnector.provider => plaid.disconnect(inst.id),
    EnableBankingConnector.provider => enableBanking.disconnect(inst.id),
    _ => Future.value(),
  };

  /// Syncs every connection that is due. With [force], ignores the interval.
  /// Errors are recorded on each connection and returned, not thrown.
  Future<Map<String, Object>> syncDue({bool force = false}) async {
    final results = <String, Object>{};
    final list = await (_db.select(_db.institutions)..where((i) => i.provider.isNotValue('manual'))).get();
    for (final inst in list) {
      final interval = inst.provider == PlaidConnector.provider ? plaidInterval : enableBankingInterval;
      final last = inst.lastSyncedAt;
      if (!force && last != null && _now().difference(last) < interval) continue;
      final configured = switch (inst.provider) {
        PlaidConnector.provider => await plaid.isConfigured(),
        EnableBankingConnector.provider => await enableBanking.isConfigured(),
        _ => false,
      };
      if (!configured) continue;
      try {
        results[inst.id] = await sync(inst);
      } on BankSyncException catch (e) {
        results[inst.id] = e;
      }
    }
    return results;
  }
}
