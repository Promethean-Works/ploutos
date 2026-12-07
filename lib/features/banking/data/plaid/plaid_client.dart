import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/bank_models.dart';

/// Thin client for the Plaid API, authenticated with the user's own
/// `client_id` and `secret`. Returns raw JSON; mapping is in `PlaidMapper`.
class PlaidClient {
  PlaidClient({
    required http.Client httpClient,
    required this.clientId,
    required this.secret,
    required String environment,
    Uri? baseUri,
  }) : _http = httpClient,
       _base =
           baseUri ??
           Uri.parse(environment == 'production' ? 'https://production.plaid.com' : 'https://sandbox.plaid.com');

  final http.Client _http;
  final Uri _base;
  final String clientId;
  final String secret;

  /// Creates a Link token. Pass [accessToken] for update mode (reconnect).
  Future<String> createLinkToken({
    required String userId,
    String? accessToken,
    String? androidPackageName,
    String? redirectUri,
    String language = 'en',
  }) async {
    final res = await _post('/link/token/create', {
      'client_name': 'Ploutos',
      'language': language,
      'country_codes': ['US', 'CA', 'GB'],
      'user': {'client_user_id': userId},
      if (accessToken == null) 'products': ['transactions'],
      if (accessToken == null) 'transactions': {'days_requested': 730},
      'access_token': ?accessToken,
      'android_package_name': ?androidPackageName,
      'redirect_uri': ?redirectUri,
    });
    return res['link_token'] as String;
  }

  Future<({String accessToken, String itemId})> exchangePublicToken(String publicToken) async {
    final res = await _post('/item/public_token/exchange', {'public_token': publicToken});
    return (accessToken: res['access_token'] as String, itemId: res['item_id'] as String);
  }

  Future<Json> accounts(String accessToken) => _post('/accounts/get', {'access_token': accessToken});

  /// One page of `/transactions/sync`.
  Future<Json> transactionsSync(String accessToken, {String? cursor, int count = 500}) =>
      _post('/transactions/sync', {'access_token': accessToken, 'cursor': ?cursor, 'count': count});

  Future<void> removeItem(String accessToken) => _post('/item/remove', {'access_token': accessToken});

  Future<Json> _post(String path, Json body) async {
    final req = http.Request('POST', _base.replace(path: path))
      ..headers['Content-Type'] = 'application/json'
      ..headers['PLAID-CLIENT-ID'] = clientId
      ..headers['PLAID-SECRET'] = secret
      ..body = jsonEncode(body);
    final http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req));
    } catch (e) {
      throw BankSyncException('Could not reach Plaid. Check your connection. ($e)');
    }
    final decoded = res.body.isEmpty ? <String, dynamic>{} : jsonDecode(res.body);
    final json = decoded is Json ? decoded : <String, dynamic>{};
    if (res.statusCode >= 200 && res.statusCode < 300) return json;
    throw errorFrom(json);
  }

  /// Maps a Plaid error body (`error_type`, `error_code`, `display_message`).
  static BankSyncException errorFrom(Json body) {
    final code = body['error_code'] as String?;
    final shown = (body['display_message'] as String?) ?? (body['error_message'] as String?) ?? 'Unknown error';
    return switch (code) {
      'ITEM_LOGIN_REQUIRED' || 'PENDING_EXPIRATION' || 'ACCESS_NOT_GRANTED' => BankSyncException(
        'Your bank needs you to sign in again. Tap Reconnect.',
        code: code,
        needsReconnect: true,
      ),
      'INVALID_API_KEYS' || 'INVALID_SECRET' || 'INVALID_CLIENT_ID' => BankSyncException(
        'Plaid rejected the credentials. Check the client ID, secret and environment in Settings → Keys.',
        code: code,
      ),
      'INVALID_ANDROID_PACKAGE_NAME' => BankSyncException(
        'Add works.promethean.ploutos to the allowed Android package names in your Plaid dashboard.',
        code: code,
      ),
      'INVALID_FIELD' when shown.contains('redirect_uri') => BankSyncException(
        'The Plaid redirect URI is not allowed. Register it in your Plaid dashboard or clear it in Settings → Keys.',
        code: code,
      ),
      'RATE_LIMIT_EXCEEDED' => BankSyncException('Plaid is limiting requests. Try again in a few minutes.', code: code),
      'ITEM_NOT_FOUND' => BankSyncException(
        'This bank connection no longer exists at Plaid. Remove it and connect again.',
        code: code,
        needsReconnect: true,
      ),
      _ => BankSyncException('Plaid: $shown', code: code),
    };
  }
}
