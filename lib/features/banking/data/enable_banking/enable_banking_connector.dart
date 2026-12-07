import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:http/http.dart' as http;

import '../../../../core/database/app_database.dart';
import '../../../../core/ids.dart';
import '../../../../core/security/key_vault.dart';
import '../../domain/bank_models.dart';
import '../bank_sync_store.dart';
import 'enable_banking_client.dart';
import 'enable_banking_mapper.dart';

/// The page Enable Banking redirects to after bank authorisation; it
/// forwards `code` and `state` to [callbackScheme]. Users register it in
/// their Enable Banking application (or set their own in Settings → Keys).
const defaultEnableBankingRedirectUrl = 'https://promethean-works.github.io/ploutos/callback/';

/// Deep link the redirect page opens: `ploutos://callback/enable-banking?code=…&state=…`.
const callbackScheme = 'ploutos';

bool isEnableBankingCallback(Uri uri) =>
    uri.scheme == callbackScheme && uri.host == 'callback' && uri.path == '/enable-banking';

/// Connect, sync and disconnect Enable Banking connections.
class EnableBankingConnector {
  EnableBankingConnector({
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

  static const provider = 'enable_banking';
  static const _pendingKey = 'eb_pending_auth';

  /// PSD2 consents rarely exceed 180 days.
  static const maxConsent = Duration(days: 180);

  /// How far back to ask for on the first sync (banks cap this, often ~90 days).
  static const initialHistory = Duration(days: 730);

  /// Overlap with the previous sync, so late-booked transactions are caught.
  static const syncOverlap = Duration(days: 10);

  Future<bool> isConfigured() async =>
      (await _vault.read(Secret.enableBankingAppId)) != null &&
      (await _vault.read(Secret.enableBankingPrivateKey)) != null;

  Future<String> redirectUrl() async =>
      await _vault.read(Secret.enableBankingRedirectUrl) ?? defaultEnableBankingRedirectUrl;

  Future<EnableBankingClient> _client() async {
    final appId = await _vault.read(Secret.enableBankingAppId);
    final pem = await _vault.read(Secret.enableBankingPrivateKey);
    if (appId == null || pem == null) {
      throw const BankSyncException('Add your Enable Banking application ID and private key in Settings → Keys.');
    }
    return EnableBankingClient(httpClient: _http, applicationId: appId, privateKeyPem: pem, baseUri: _baseUri);
  }

  Future<List<Bank>> banks(String country) async {
    final list = await (await _client()).listAspsps(country);
    return list.map(EnableBankingMapper.bank).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// Starts authorisation at [bank]; returns the URL to open in the browser.
  /// Pass [reconnectInstitutionId] to renew an existing connection.
  Future<Uri> startConnect(Bank bank, {String? reconnectInstitutionId, String? language}) async {
    final client = await _client();
    final days = min(bank.maxConsentDays, maxConsent.inDays);
    final validUntil = _now().toUtc().add(Duration(days: days)).subtract(const Duration(hours: 1));
    final state = base64Url.encode(List<int>.generate(24, (_) => Random.secure().nextInt(256))).replaceAll('=', '');
    final res = await client.startAuth(
      aspspName: bank.name,
      country: bank.country,
      validUntil: validUntil,
      redirectUrl: await redirectUrl(),
      state: state,
      language: language,
    );
    await _vault.writeState(
      _pendingKey,
      jsonEncode({
        'state': state,
        'name': bank.name,
        'country': bank.country,
        'logo': bank.logoUrl,
        'reconnect': reconnectInstitutionId,
        'created': _now().toIso8601String(),
      }),
    );
    return Uri.parse(res['url'] as String);
  }

  /// Finishes authorisation from the deep link the redirect page opened,
  /// stores the connection and its accounts, and runs a first sync.
  /// Returns the institution id.
  Future<String> completeConnect(Uri callback) async {
    final pendingJson = await _vault.readState(_pendingKey);
    if (pendingJson == null) {
      throw const BankSyncException('No bank connection was in progress. Start again from Connect bank.');
    }
    final pending = jsonDecode(pendingJson) as Map<String, dynamic>;
    final q = callback.queryParameters;
    if (q['state'] != pending['state']) {
      throw const BankSyncException('The bank response did not match this request. Start the connection again.');
    }
    await _vault.writeState(_pendingKey, null);
    if (q['error'] != null) {
      final reason = q['error_description'] ?? q['error'];
      throw BankSyncException('The bank did not grant access ($reason).', code: q['error']);
    }
    final code = q['code'];
    if (code == null || code.isEmpty) throw const BankSyncException('The bank did not return an authorisation code.');

    final client = await _client();
    final session = await client.createSession(code);
    final sessionId = session['session_id'] as String;
    final validUntil = DateTime.tryParse((session['access'] as Map?)?['valid_until'] as String? ?? '');
    final rawAccounts = (session['accounts'] as List? ?? const []).cast<Json>();
    if (rawAccounts.isEmpty) {
      throw const BankSyncException(
        'No accounts were shared. In restricted mode only accounts linked in the Enable Banking control panel are available.',
      );
    }

    final accounts = <BankAccount>[];
    for (final a in rawAccounts) {
      final uid = a['uid'] as String?;
      final balances = uid == null ? const <Json>[] : await _tryBalances(client, uid);
      final mapped = EnableBankingMapper.account(a, balances);
      if (mapped != null) accounts.add(mapped);
    }

    final reconnectId = pending['reconnect'] as String?;
    final institutionId = reconnectId ?? newId();
    final row = InstitutionsCompanion(
      externalRef: Value(sessionId),
      consentExpiresAt: Value(validUntil),
      lastError: const Value(null),
    );
    if (reconnectId != null) {
      final old = await (_db.select(_db.institutions)..where((i) => i.id.equals(reconnectId))).getSingleOrNull();
      if (old?.externalRef != null && old!.externalRef != sessionId) {
        await _quietly(() => client.deleteSession(old.externalRef!));
      }
      await (_db.update(_db.institutions)..where((i) => i.id.equals(reconnectId))).write(row);
    } else {
      await _db
          .into(_db.institutions)
          .insert(
            row.copyWith(
              id: Value(institutionId),
              provider: const Value(provider),
              name: Value(pending['name'] as String),
              country: Value(pending['country'] as String?),
              logoUrl: Value(pending['logo'] as String?),
              createdAt: Value(_now()),
            ),
          );
    }
    await _store.applyAccounts(institutionId, accounts);
    await sync(institutionId);
    return institutionId;
  }

  /// Refreshes balances and transactions of every account of [institutionId].
  Future<SyncResult> sync(String institutionId) async {
    final inst = await (_db.select(_db.institutions)..where((i) => i.id.equals(institutionId))).getSingle();
    final expires = inst.consentExpiresAt;
    if (expires != null && expires.isBefore(_now())) {
      const e = BankSyncException('Bank access has ended. Reconnect this bank.', needsReconnect: true);
      await _recordError(institutionId, e);
      throw e;
    }
    final accounts = await (_db.select(
      _db.accounts,
    )..where((a) => a.institutionId.equals(institutionId) & a.providerRef.isNotNull())).get();
    try {
      final client = await _client();
      var inserted = 0, updated = 0;
      for (final a in accounts) {
        final balances = await _tryBalances(client, a.providerRef!);
        final balance = EnableBankingMapper.balance(balances, a.currency);
        if (balance != null) {
          await (_db.update(
            _db.accounts,
          )..where((r) => r.id.equals(a.id))).write(AccountsCompanion(reportedBalanceMinor: Value(balance.minor)));
        }
        final last = await _store.lastBookedOn(a.id);
        final from = last == null ? _now().subtract(initialHistory) : last.subtract(syncOverlap);
        final raw = await client.transactions(a.providerRef!, dateFrom: from, longest: last == null);
        final txs = [for (final j in raw) ?EnableBankingMapper.transaction(j, a.currency)];
        final r = await _store.applyTransactions(a.id, txs);
        inserted += r.inserted;
        updated += r.updated;
      }
      await (_db.update(_db.institutions)..where((i) => i.id.equals(institutionId))).write(
        InstitutionsCompanion(lastSyncedAt: Value(_now()), lastError: const Value(null)),
      );
      return SyncResult(accounts: accounts.length, inserted: inserted, updated: updated);
    } on BankSyncException catch (e) {
      await _recordError(institutionId, e);
      rethrow;
    } on FormatException catch (e) {
      final err = BankSyncException('Could not read the bank data: ${e.message}');
      await _recordError(institutionId, err);
      throw err;
    }
  }

  /// Syncs every Enable Banking connection last synced more than
  /// [minInterval] ago (banks allow few unattended refreshes per day).
  /// Errors are recorded on the connection, not thrown.
  Future<Map<String, Object>> syncDue({Duration minInterval = const Duration(hours: 6)}) async {
    final results = <String, Object>{};
    if (!await isConfigured()) return results;
    final list = await (_db.select(_db.institutions)..where((i) => i.provider.equals(provider))).get();
    for (final inst in list) {
      final last = inst.lastSyncedAt;
      if (last != null && _now().difference(last) < minInterval) continue;
      try {
        results[inst.id] = await sync(inst.id);
      } on BankSyncException catch (e) {
        results[inst.id] = e;
      }
    }
    return results;
  }

  /// Ends the bank consent and deletes the connection with its accounts and
  /// transactions.
  Future<void> disconnect(String institutionId) async {
    final inst = await (_db.select(_db.institutions)..where((i) => i.id.equals(institutionId))).getSingleOrNull();
    if (inst == null) return;
    if (inst.externalRef != null && await isConfigured()) {
      await _quietly(() async => (await _client()).deleteSession(inst.externalRef!));
    }
    await (_db.delete(_db.institutions)..where((i) => i.id.equals(institutionId))).go();
  }

  Future<List<Json>> _tryBalances(EnableBankingClient client, String uid) async {
    try {
      return await client.balances(uid);
    } on BankSyncException catch (e) {
      if (e.needsReconnect) rethrow;
      return const []; // Some banks do not expose balances; transactions still sync.
    }
  }

  Future<void> _recordError(String institutionId, BankSyncException e) => (_db.update(
    _db.institutions,
  )..where((i) => i.id.equals(institutionId))).write(InstitutionsCompanion(lastError: Value(e.message)));

  static Future<void> _quietly(Future<void> Function() f) async {
    try {
      await f();
    } catch (_) {}
  }
}

/// Consent helpers for the UI.
extension ConsentWindow on Institution {
  /// Days until the bank consent ends; null when unknown.
  int? consentDaysLeft(DateTime now) => consentExpiresAt?.difference(now).inDays;
}
