import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/bank_models.dart';
import 'enable_banking_jwt.dart';

typedef Json = Map<String, dynamic>;

/// Thin HTTP client for the Enable Banking Account Information API.
/// Returns raw JSON; mapping lives in `EnableBankingMapper`.
class EnableBankingClient {
  EnableBankingClient({
    required http.Client httpClient,
    required this.applicationId,
    required this.privateKeyPem,
    Uri? baseUri,
  }) : _http = httpClient,
       _base = baseUri ?? Uri.parse('https://api.enablebanking.com');

  final http.Client _http;
  final Uri _base;
  final String applicationId;
  final String privateKeyPem;

  Future<List<Json>> listAspsps(String country) async {
    final res = await _get('/aspsps', {'country': country, 'service': 'AIS', 'psu_type': 'personal'});
    return (res['aspsps'] as List? ?? const []).cast<Json>();
  }

  /// Starts authorisation; returns `url` (open in the browser) and
  /// `authorization_id`.
  Future<Json> startAuth({
    required String aspspName,
    required String country,
    required DateTime validUntil,
    required String redirectUrl,
    required String state,
    String? language,
  }) => _send(
    'POST',
    '/auth',
    body: {
      'access': {'valid_until': validUntil.toUtc().toIso8601String()},
      'aspsp': {'name': aspspName, 'country': country},
      'state': state,
      'redirect_url': redirectUrl,
      'psu_type': 'personal',
      'language': ?language,
    },
  );

  Future<Json> createSession(String code) => _send('POST', '/sessions', body: {'code': code});

  Future<Json> getSession(String sessionId) => _get('/sessions/$sessionId');

  Future<void> deleteSession(String sessionId) => _send('DELETE', '/sessions/$sessionId');

  Future<List<Json>> balances(String accountUid) async {
    final res = await _get('/accounts/$accountUid/balances');
    return (res['balances'] as List? ?? const []).cast<Json>();
  }

  /// All transactions from [dateFrom], following `continuation_key` pages.
  Future<List<Json>> transactions(String accountUid, {required DateTime dateFrom, bool longest = false}) async {
    final out = <Json>[];
    String? key;
    var pages = 0;
    do {
      final res = await _get('/accounts/$accountUid/transactions', {
        'date_from': _date(dateFrom),
        if (longest) 'strategy': 'longest',
        'continuation_key': ?key,
      });
      out.addAll((res['transactions'] as List? ?? const []).cast<Json>());
      key = res['continuation_key'] as String?;
      if (++pages > 500) throw const BankSyncException('The bank returned too many pages of transactions.');
    } while (key != null && key.isNotEmpty);
    return out;
  }

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<Json> _get(String path, [Map<String, String>? query]) => _send('GET', path, query: query);

  Future<Json> _send(String method, String path, {Map<String, String>? query, Json? body}) async {
    final uri = _base.replace(path: path, queryParameters: query?.isEmpty ?? true ? null : query);
    final jwt = EnableBankingJwt.sign(applicationId: applicationId, privateKeyPem: privateKeyPem);
    final req = http.Request(method, uri)
      ..headers['Authorization'] = 'Bearer $jwt'
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(body);
    }
    final http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req));
    } catch (e) {
      throw BankSyncException('Could not reach Enable Banking. Check your connection. ($e)');
    }
    final decoded = res.body.isEmpty ? <String, dynamic>{} : jsonDecode(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return decoded is Json ? decoded : <String, dynamic>{};
    }
    throw errorFrom(res.statusCode, decoded is Json ? decoded : const {});
  }

  /// Maps an Enable Banking error body to a user-facing exception.
  static BankSyncException errorFrom(int status, Json body) {
    final code = body['error'] as String?;
    final detail = body['message'] as String? ?? 'HTTP $status';
    return switch (code) {
      'EXPIRED_SESSION' || 'CLOSED_SESSION' || 'REVOKED_SESSION' || 'SESSION_DOES_NOT_EXIST' => BankSyncException(
        'Bank access has ended. Reconnect this bank.',
        code: code,
        needsReconnect: true,
      ),
      'ASPSP_RATE_LIMIT_EXCEEDED' => BankSyncException(
        'Your bank limits how often data can be refreshed. Try again in a few hours.',
        code: code,
      ),
      'REDIRECT_URI_NOT_ALLOWED' => BankSyncException(
        'The redirect URL is not registered in your Enable Banking application. Add it in the Enable Banking control panel.',
        code: code,
      ),
      'EXPIRED_AUTHORIZATION_CODE' || 'WRONG_AUTHORIZATION_CODE' || 'ALREADY_AUTHORIZED' => BankSyncException(
        'The bank authorisation expired or was already used. Connect again.',
        code: code,
      ),
      'NO_ACCOUNTS_ADDED' => BankSyncException(
        'No accounts were shared. In restricted mode only accounts linked in the Enable Banking control panel are available.',
        code: code,
      ),
      'ASPSP_ERROR' ||
      'ASPSP_TIMEOUT' => BankSyncException('Your bank did not respond correctly. Try again later.', code: code),
      _ when status == 401 || status == 403 => BankSyncException(
        'Enable Banking rejected the credentials. Check the application ID and private key in Settings → Keys. ($detail)',
        code: code,
      ),
      _ => BankSyncException('Enable Banking error: $detail', code: code),
    };
  }
}
