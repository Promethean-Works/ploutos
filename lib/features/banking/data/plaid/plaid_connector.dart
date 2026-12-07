import 'package:drift/drift.dart';
import 'package:http/http.dart' as http;

import '../../../../core/database/app_database.dart';
import '../../../../core/ids.dart';
import '../../../../core/security/key_vault.dart';
import '../../domain/bank_models.dart';
import '../bank_sync_store.dart';
import 'plaid_client.dart';
import 'plaid_mapper.dart';

/// What Plaid Link reported when it closed.
sealed class PlaidLinkResult {
  const PlaidLinkResult();
}

class PlaidLinkSuccess extends PlaidLinkResult {
  const PlaidLinkSuccess({required this.publicToken, this.institutionName, this.institutionId});
  final String publicToken;
  final String? institutionName;
  final String? institutionId;
}

class PlaidLinkExit extends PlaidLinkResult {
  const PlaidLinkExit({this.message});

  /// Error shown by Link, if the user did not simply close it.
  final String? message;
}

/// Opens Plaid Link with a link token. The app uses the `plaid_flutter`
/// implementation; tests use a fake.
abstract interface class PlaidLinkLauncher {
  Future<PlaidLinkResult> open(String linkToken);
}

/// Connect, sync and disconnect Plaid Items.
class PlaidConnector {
  PlaidConnector({
    required AppDatabase db,
    required KeyVault vault,
    required http.Client httpClient,
    Uri? baseUri,
    DateTime Function()? clock,
  }) : _db = db,
       _vault = vault,
       _http = httpClient,
       _baseUri = baseUri,
       _store = BankSyncStore(db),
       _now = clock ?? DateTime.now;

  final AppDatabase _db;
  final KeyVault _vault;
  final http.Client _http;
  final Uri? _baseUri;
  final BankSyncStore _store;
  final DateTime Function() _now;

  static const provider = 'plaid';
  static const androidPackageName = 'works.promethean.ploutos';

  /// Universal Link for OAuth banks on iOS. Set once the Promethean Works
  /// domain serves the apple-app-site-association file (see docs/plan.md).
  static const String? iosRedirectUri = null;

  Future<bool> isConfigured() async =>
      (await _vault.read(Secret.plaidClientId)) != null && (await _vault.read(Secret.plaidSecret)) != null;

  Future<PlaidClient> _client() async {
    final id = await _vault.read(Secret.plaidClientId);
    final secret = await _vault.read(Secret.plaidSecret);
    if (id == null || secret == null) {
      throw const BankSyncException('Add your Plaid client ID and secret in Settings → Keys.');
    }
    final env = await _vault.read(Secret.plaidEnvironment) ?? 'sandbox';
    return PlaidClient(httpClient: _http, clientId: id, secret: secret, environment: env, baseUri: _baseUri);
  }

  /// A stable, random per-install user id for Plaid (never personal data).
  Future<String> _userId() async {
    var id = await _vault.readState('plaid_user_id');
    if (id == null) {
      id = newId();
      await _vault.writeState('plaid_user_id', id);
    }
    return id;
  }

  /// Runs Link and stores the new Item. Returns the institution id, or null
  /// when the user closed Link. [android] adds the package name Plaid needs
  /// for OAuth banks on Android.
  Future<String?> connect(PlaidLinkLauncher launcher, {required bool android, String language = 'en'}) async {
    final client = await _client();
    final token = await client.createLinkToken(
      userId: await _userId(),
      androidPackageName: android ? androidPackageName : null,
      redirectUri: android ? null : iosRedirectUri,
      language: language,
    );
    final result = await launcher.open(token);
    switch (result) {
      case PlaidLinkExit(:final message):
        if (message != null) throw BankSyncException(message);
        return null;
      case PlaidLinkSuccess():
        return completeLink(result);
    }
  }

  /// Exchanges the public token, stores the access token in the vault and
  /// the Item's accounts in the ledger, then syncs.
  Future<String> completeLink(PlaidLinkSuccess success) async {
    final client = await _client();
    final exchanged = await client.exchangePublicToken(success.publicToken);
    final institutionId = newId();
    await _vault.writeToken(institutionId, exchanged.accessToken);
    await _db
        .into(_db.institutions)
        .insert(
          InstitutionsCompanion.insert(
            id: institutionId,
            provider: provider,
            name: success.institutionName ?? 'Plaid bank',
            externalRef: Value(exchanged.itemId),
            createdAt: _now(),
          ),
        );
    try {
      await sync(institutionId);
    } on BankSyncException {
      // The Item is stored; the error is shown on the connection.
    }
    return institutionId;
  }

  /// Re-authenticates an Item (Link update mode) after ITEM_LOGIN_REQUIRED.
  Future<bool> reconnect(String institutionId, PlaidLinkLauncher launcher, {required bool android}) async {
    final client = await _client();
    final token = await client.createLinkToken(
      userId: await _userId(),
      accessToken: await _accessToken(institutionId),
      androidPackageName: android ? androidPackageName : null,
      redirectUri: android ? null : iosRedirectUri,
    );
    final result = await launcher.open(token);
    if (result is PlaidLinkExit) {
      if (result.message != null) throw BankSyncException(result.message!);
      return false;
    }
    await (_db.update(
      _db.institutions,
    )..where((i) => i.id.equals(institutionId))).write(const InstitutionsCompanion(lastError: Value(null)));
    await sync(institutionId);
    return true;
  }

  Future<String> _accessToken(String institutionId) async {
    final token = await _vault.readToken(institutionId);
    if (token == null) {
      throw const BankSyncException('The access token for this bank is missing. Remove it and connect again.');
    }
    return token;
  }

  /// Refreshes accounts and pulls transaction changes since the stored cursor.
  Future<SyncResult> sync(String institutionId) async {
    try {
      final client = await _client();
      final token = await _accessToken(institutionId);

      final accountsJson = await client.accounts(token);
      final accounts = [
        for (final a in (accountsJson['accounts'] as List? ?? const []).cast<Json>()) PlaidMapper.account(a),
      ];
      final ids = await _store.applyAccounts(institutionId, accounts);
      final currencyOf = {for (final a in accounts) a.externalId: a.currency};

      final inst = await (_db.select(_db.institutions)..where((i) => i.id.equals(institutionId))).getSingle();
      final start = inst.syncCursor;
      final page = await _pullAll(client, token, start);

      final upserts = <(String, BankTransaction)>[];
      for (final j in [...page.added, ...page.modified]) {
        final accountId = ids[j['account_id']];
        if (accountId == null) continue;
        upserts.add((accountId, PlaidMapper.transaction(j, currencyOf[j['account_id']] ?? 'USD')));
      }
      final r = await _store.applyIncremental(upserts: upserts, removed: page.removed, accountIds: ids.values);
      await (_db.update(_db.institutions)..where((i) => i.id.equals(institutionId))).write(
        InstitutionsCompanion(
          syncCursor: Value(page.cursor),
          lastSyncedAt: Value(_now()),
          lastError: const Value(null),
        ),
      );
      return SyncResult(accounts: accounts.length, inserted: r.inserted, updated: r.updated);
    } on BankSyncException catch (e) {
      await (_db.update(
        _db.institutions,
      )..where((i) => i.id.equals(institutionId))).write(InstitutionsCompanion(lastError: Value(e.message)));
      rethrow;
    }
  }

  /// Follows `has_more` pages. If Plaid reports that data changed during
  /// paging, restarts from [start] as its docs require.
  Future<({List<Json> added, List<Json> modified, List<String> removed, String? cursor})> _pullAll(
    PlaidClient client,
    String token,
    String? start,
  ) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      final added = <Json>[], modified = <Json>[], removed = <String>[];
      var cursor = start;
      try {
        var more = true;
        var pages = 0;
        while (more) {
          final res = await client.transactionsSync(token, cursor: cursor);
          added.addAll((res['added'] as List? ?? const []).cast<Json>());
          modified.addAll((res['modified'] as List? ?? const []).cast<Json>());
          removed.addAll([
            for (final r in (res['removed'] as List? ?? const []).cast<Json>()) r['transaction_id'] as String,
          ]);
          cursor = res['next_cursor'] as String?;
          more = res['has_more'] == true;
          if (++pages > 1000) throw const BankSyncException('Plaid returned too many pages.');
        }
        return (added: added, modified: modified, removed: removed, cursor: cursor);
      } on BankSyncException catch (e) {
        if (e.code != 'TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION') rethrow;
      }
    }
    throw const BankSyncException('Plaid data kept changing during sync. Try again shortly.');
  }

  /// Removes the Item at Plaid, deletes the token and the local data.
  Future<void> disconnect(String institutionId) async {
    final token = await _vault.readToken(institutionId);
    if (token != null && await isConfigured()) {
      try {
        await (await _client()).removeItem(token);
      } catch (_) {}
    }
    await _vault.deleteToken(institutionId);
    await (_db.delete(_db.institutions)..where((i) => i.id.equals(institutionId))).go();
  }
}
