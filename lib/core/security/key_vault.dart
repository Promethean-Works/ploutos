import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Every secret Ploutos keeps. Values live only in the iOS Keychain /
/// Android Keystore-backed storage, never in the database or logs.
enum Secret {
  enableBankingAppId('eb_app_id'),
  enableBankingPrivateKey('eb_private_key_pem'),
  enableBankingRedirectUrl('eb_redirect_url'),
  plaidClientId('plaid_client_id'),
  plaidSecret('plaid_secret'),
  plaidEnvironment('plaid_env'),
  llmProvider('llm_provider'),
  llmApiKey('llm_api_key'),
  llmBaseUrl('llm_base_url'),
  llmModel('llm_model');

  const Secret(this.storageKey);
  final String storageKey;
}

/// Minimal key-value interface so tests can use an in-memory store.
abstract interface class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

final class SecureSecretStore implements SecretStore {
  const SecureSecretStore();

  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

final class MemorySecretStore implements SecretStore {
  final _values = <String, String>{};
  @override
  Future<String?> read(String key) async => _values[key];
  @override
  Future<void> write(String key, String value) async => _values[key] = value;
  @override
  Future<void> delete(String key) async => _values.remove(key);
}

class KeyVault {
  KeyVault(this._store);
  final SecretStore _store;

  static const _dbKey = 'db_key';
  static const _tokenPrefix = 'token_';

  /// The database encryption key, created with a CSPRNG on first launch.
  Future<String> databaseKey() async {
    final existing = await _store.read(_dbKey);
    if (existing != null) return existing;
    final rng = Random.secure();
    final key = base64Url.encode(List<int>.generate(32, (_) => rng.nextInt(256)));
    await _store.write(_dbKey, key);
    return key;
  }

  Future<String?> read(Secret s) => _store.read(s.storageKey);

  Future<void> write(Secret s, String? value) {
    final v = value?.trim();
    return v == null || v.isEmpty ? _store.delete(s.storageKey) : _store.write(s.storageKey, v);
  }

  /// Short-lived app state that must survive the app being killed while the
  /// user is in their bank app (e.g. a pending authorisation).
  Future<String?> readState(String name) => _store.read('state_$name');
  Future<void> writeState(String name, String? value) =>
      value == null ? _store.delete('state_$name') : _store.write('state_$name', value);

  /// Per-connection access tokens (Plaid access_token), keyed by institution id.
  Future<String?> readToken(String institutionId) => _store.read('$_tokenPrefix$institutionId');
  Future<void> writeToken(String institutionId, String token) => _store.write('$_tokenPrefix$institutionId', token);
  Future<void> deleteToken(String institutionId) => _store.delete('$_tokenPrefix$institutionId');
}
