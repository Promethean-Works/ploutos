import 'dart:convert';
import 'dart:io';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ploutos/core/database/app_database.dart';
import 'package:ploutos/core/money/money.dart';
import 'package:ploutos/core/security/key_vault.dart';
import 'package:ploutos/features/accounts/domain/account_models.dart';
import 'package:ploutos/features/banking/data/enable_banking/enable_banking_client.dart';
import 'package:ploutos/features/banking/data/enable_banking/enable_banking_connector.dart';
import 'package:ploutos/features/banking/data/enable_banking/enable_banking_jwt.dart';
import 'package:ploutos/features/banking/data/enable_banking/enable_banking_mapper.dart';
import 'package:ploutos/features/banking/domain/bank_models.dart';

final pkcs1 = File('test/fixtures/test_rsa_private.pem').readAsStringSync();
final pkcs8 = File('test/fixtures/test_rsa_private_pkcs8.pem').readAsStringSync();
final publicPem = File('test/fixtures/test_rsa_public.pem').readAsStringSync();

Json tx({
  String? ref,
  String amount = '10.00',
  String cdi = 'DBIT',
  String status = 'BOOK',
  String date = '2026-11-20',
  String? creditor,
  String? debtor,
  List<String>? remittance,
}) => {
  'entry_reference': ?ref,
  'transaction_amount': {'currency': 'EUR', 'amount': amount},
  'credit_debit_indicator': cdi,
  'status': status,
  'booking_date': date,
  if (creditor != null) 'creditor': {'name': creditor},
  if (debtor != null) 'debtor': {'name': debtor},
  'remittance_information': ?remittance,
};

void main() {
  group('JWT', () {
    for (final (label, pem) in [('PKCS#1', pkcs1), ('PKCS#8', pkcs8)]) {
      test('signs RS256 with kid and Enable Banking claims ($label)', () {
        final now = DateTime.utc(2026, 12, 6, 12);
        final token = EnableBankingJwt.sign(applicationId: 'app-1', privateKeyPem: pem, now: now);
        final header = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(token.split('.')[0]))));
        expect(header, containsPair('alg', 'RS256'));
        expect(header, containsPair('kid', 'app-1'));
        expect(header, containsPair('typ', 'JWT'));
        final verified = JWT.verify(token, RSAPublicKey(publicPem), checkExpiresIn: false);
        final p = verified.payload as Map;
        expect(p['iss'], 'enablebanking.com');
        expect(p['aud'], 'api.enablebanking.com');
        expect(p['exp'] - p['iat'], 3600);
        expect(p['iat'], now.millisecondsSinceEpoch ~/ 1000);
      });
    }

    test('rejects a non-key with a readable error', () {
      expect(() => EnableBankingJwt.sign(applicationId: 'a', privateKeyPem: 'nope'), throwsFormatException);
    });
  });

  group('mapper', () {
    test('debit is negative, payee is the creditor, remittance becomes description', () {
      final t = EnableBankingMapper.transaction(
        tx(ref: 'r1', amount: '4.80', creditor: 'STARBUCKS', remittance: ['Card 1234']),
        'EUR',
      )!;
      expect(t.amount, const Money(-480, 'EUR'));
      expect(t.payee, 'STARBUCKS');
      expect(t.description, 'Card 1234');
      expect(t.externalId, 'r1');
      expect(t.bookedOn, DateTime(2026, 11, 20));
    });

    test('credit is positive and uses the debtor', () {
      final t = EnableBankingMapper.transaction(tx(ref: 'r2', amount: '3200', cdi: 'CRDT', debtor: 'Employer'), 'EUR')!;
      expect(t.amount, const Money(320000, 'EUR'));
      expect(t.payee, 'Employer');
    });

    test('amount sign in the payload is ignored in favour of the indicator', () {
      final t = EnableBankingMapper.transaction(tx(ref: 'r', amount: '-12.5'), 'EUR')!;
      expect(t.amount, const Money(-1250, 'EUR'));
    });

    test('pending and cancelled statuses', () {
      expect(EnableBankingMapper.transaction(tx(status: 'PDNG'), 'EUR')!.status, BankTransactionStatus.pending);
      expect(EnableBankingMapper.transaction(tx(status: 'CNCL'), 'EUR'), isNull);
      expect(EnableBankingMapper.transaction(tx(status: 'RJCT'), 'EUR'), isNull);
    });

    test('booked without reference gets a stable synthetic id; pending gets none', () {
      final a = EnableBankingMapper.transaction(tx(creditor: 'X'), 'EUR')!;
      final b = EnableBankingMapper.transaction(tx(creditor: 'X'), 'EUR')!;
      expect(a.externalId, startsWith('syn:'));
      expect(a.externalId, b.externalId);
      expect(EnableBankingMapper.transaction(tx(status: 'PDNG'), 'EUR')!.externalId, isNull);
    });

    test('account: type, mask, name and preferred balance', () {
      final a = EnableBankingMapper.account(
        {
          'uid': 'u1',
          'identification_hash': 'h1',
          'account_id': {'iban': 'PT50000201231234567890154'},
          'cash_account_type': 'CARD',
          'product': 'Visa Gold',
          'currency': 'EUR',
        },
        [
          {
            'balance_type': 'ITAV',
            'balance_amount': {'currency': 'EUR', 'amount': '900.00'},
          },
          {
            'balance_type': 'CLBD',
            'balance_amount': {'currency': 'EUR', 'amount': '-142.00'},
          },
        ],
      )!;
      expect(a.externalId, 'h1');
      expect(a.providerRef, 'u1');
      expect(a.type, AccountType.creditCard);
      expect(a.mask, '0154');
      expect(a.name, 'Visa Gold');
      expect(a.balance, const Money(-14200, 'EUR'));
    });

    test('Money.fromDecimal', () {
      expect(Money.fromDecimal('12.30', 'EUR').minor, 1230);
      expect(Money.fromDecimal('-0.5', 'EUR').minor, -50);
      expect(Money.fromDecimal('7.000', 'EUR').minor, 700);
      expect(() => Money.fromDecimal('7.005', 'EUR'), throwsFormatException);
      expect(() => Money.fromDecimal('1,000.00', 'EUR'), throwsFormatException);
    });
  });

  group('connector against a fake Enable Banking', () {
    late AppDatabase db;
    late KeyVault vault;
    late List<Json> bankTxs;
    late List<http.Request> requests;
    late String sessionError;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      vault = KeyVault(MemorySecretStore());
      await vault.write(Secret.enableBankingAppId, 'app-1');
      await vault.write(Secret.enableBankingPrivateKey, pkcs8);
      requests = [];
      sessionError = '';
      bankTxs = [
        tx(ref: 'a', amount: '4.80', creditor: 'Starbucks'),
        tx(ref: 'b', amount: '3200.00', cdi: 'CRDT', debtor: 'Employer'),
        tx(amount: '20.00', status: 'PDNG', creditor: 'Pending shop'),
      ];
    });
    tearDown(() => db.close());

    EnableBankingConnector connector() => EnableBankingConnector(
      db: db,
      vault: vault,
      clock: () => DateTime(2026, 12, 6),
      httpClient: MockClient((req) async {
        requests.add(req);
        expect(req.headers['Authorization'], startsWith('Bearer '));
        Json body;
        switch ((req.method, req.url.path)) {
          case ('GET', '/aspsps'):
            body = {
              'aspsps': [
                {
                  'name': 'Millennium BCP',
                  'country': 'PT',
                  'logo': 'https://x/l.png',
                  'maximum_consent_validity': 15552000,
                },
              ],
            };
          case ('POST', '/auth'):
            final b = jsonDecode(req.body) as Json;
            expect(b['redirect_url'], defaultEnableBankingRedirectUrl);
            expect(b['aspsp'], {'name': 'Millennium BCP', 'country': 'PT'});
            body = {'url': 'https://bank.example/auth?id=1', 'authorization_id': 'auth-1'};
          case ('POST', '/sessions'):
            body = {
              'session_id': 'sess-1',
              'access': {'valid_until': '2027-06-04T00:00:00+00:00'},
              'accounts': [
                {
                  'uid': 'uid-1',
                  'identification_hash': 'hash-1',
                  'account_id': {'iban': 'PT50000201231234567890154'},
                  'cash_account_type': 'CACC',
                  'currency': 'EUR',
                  'product': 'Conta Ordenado',
                },
              ],
            };
          case ('GET', '/accounts/uid-1/balances'):
            body = {
              'balances': [
                {
                  'balance_type': 'CLBD',
                  'balance_amount': {'currency': 'EUR', 'amount': '1500.25'},
                },
              ],
            };
          case ('GET', '/accounts/uid-1/transactions'):
            if (sessionError.isNotEmpty) {
              return http.Response(jsonEncode({'error': sessionError, 'message': 'x', 'code': 401}), 401);
            }
            // Two pages to exercise continuation_key.
            final key = req.url.queryParameters['continuation_key'];
            body = key == null
                ? {'transactions': bankTxs.take(1).toList(), 'continuation_key': 'p2'}
                : {'transactions': bankTxs.skip(1).toList(), 'continuation_key': null};
          default:
            return http.Response('not found', 404);
        }
        return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});
      }),
    );

    Future<String> connectFlow(EnableBankingConnector c) async {
      final banks = await c.banks('PT');
      expect(banks.single.maxConsentDays, 180);
      final url = await c.startConnect(banks.single);
      expect(url.host, 'bank.example');
      final auth = jsonDecode(requests.firstWhere((r) => r.url.path == '/auth').body) as Json;
      return c.completeConnect(
        Uri.parse(
          'ploutos://callback/enable-banking?code=abc&state=${Uri.encodeQueryComponent(auth['state'] as String)}',
        ),
      );
    }

    test('connect stores the connection, accounts, balance and transactions', () async {
      final id = await connectFlow(connector());
      final inst = await (db.select(db.institutions)..where((i) => i.id.equals(id))).getSingle();
      expect(inst.provider, 'enable_banking');
      expect(inst.name, 'Millennium BCP');
      expect(inst.externalRef, 'sess-1');
      expect(inst.consentExpiresAt!.isAtSameMomentAs(DateTime.utc(2027, 6, 4)), isTrue);
      expect(inst.lastSyncedAt, isNotNull);

      final acc = await db.select(db.accounts).getSingle();
      expect(acc.externalId, 'hash-1');
      expect(acc.providerRef, 'uid-1');
      expect(acc.reportedBalanceMinor, 150025);
      expect(acc.mask, '0154');

      final txs = await db.select(db.transactions).get();
      expect(txs, hasLength(3));
      expect(txs.where((t) => t.status == 'pending'), hasLength(1));
      expect(txs.map((t) => t.amountMinor), containsAll([-480, 320000, -2000]));
    });

    test('re-sync is idempotent; pending is replaced when it books', () async {
      final c = connector();
      final id = await connectFlow(c);
      await c.sync(id);
      expect(await db.select(db.transactions).get(), hasLength(3));

      // The pending purchase books with a reference; a category the user set is kept.
      final starbucks = await (db.select(db.transactions)..where((t) => t.externalId.equals('a'))).getSingle();
      await (db.update(
        db.transactions,
      )..where((t) => t.id.equals(starbucks.id))).write(const TransactionsCompanion(categoryId: Value('grp_wants_0')));
      bankTxs[2] = tx(ref: 'c', amount: '20.00', creditor: 'Pending shop');
      final r = await c.sync(id);
      expect(r.inserted, 1);
      final all = await db.select(db.transactions).get();
      expect(all, hasLength(3));
      expect(all.where((t) => t.status == 'pending'), isEmpty);
      expect(all.firstWhere((t) => t.externalId == 'a').categoryId, 'grp_wants_0');
    });

    test('rejects a callback with the wrong state', () async {
      final c = connector();
      final banks = await c.banks('PT');
      await c.startConnect(banks.single);
      expect(
        () => c.completeConnect(Uri.parse('ploutos://callback/enable-banking?code=abc&state=forged')),
        throwsA(isA<BankSyncException>()),
      );
    });

    test('bank-denied consent surfaces the reason', () async {
      final c = connector();
      await c.startConnect((await c.banks('PT')).single);
      final auth = jsonDecode(requests.firstWhere((r) => r.url.path == '/auth').body) as Json;
      expect(
        () => c.completeConnect(
          Uri.parse(
            'ploutos://callback/enable-banking?error=access_denied&error_description=Cancelled%20by%20user&state=${Uri.encodeQueryComponent(auth['state'] as String)}',
          ),
        ),
        throwsA(isA<BankSyncException>().having((e) => e.message, 'message', contains('Cancelled by user'))),
      );
    });

    test('expired session is recorded and asks to reconnect', () async {
      final c = connector();
      final id = await connectFlow(c);
      sessionError = 'EXPIRED_SESSION';
      await expectLater(
        c.sync(id),
        throwsA(isA<BankSyncException>().having((e) => e.needsReconnect, 'reconnect', true)),
      );
      final inst = await (db.select(db.institutions)..where((i) => i.id.equals(id))).getSingle();
      expect(inst.lastError, contains('Reconnect'));
    });

    test('reconnect keeps the same accounts (matched by identification_hash)', () async {
      final c = connector();
      final id = await connectFlow(c);
      requests.clear();
      await c.startConnect((await c.banks('PT')).single, reconnectInstitutionId: id);
      final auth = jsonDecode(requests.firstWhere((r) => r.url.path == '/auth').body) as Json;
      final again = await c.completeConnect(
        Uri.parse(
          'ploutos://callback/enable-banking?code=xyz&state=${Uri.encodeQueryComponent(auth['state'] as String)}',
        ),
      );
      expect(again, id);
      expect(await db.select(db.institutions).get(), hasLength(2)); // manual + this one
      expect(await db.select(db.accounts).get(), hasLength(1));
      expect(await db.select(db.transactions).get(), hasLength(3));
    });

    test('error codes map to user messages', () {
      expect(EnableBankingClient.errorFrom(429, {'error': 'ASPSP_RATE_LIMIT_EXCEEDED'}).message, contains('few hours'));
      expect(
        EnableBankingClient.errorFrom(400, {'error': 'REDIRECT_URI_NOT_ALLOWED'}).message,
        contains('redirect URL'),
      );
      expect(EnableBankingClient.errorFrom(401, {}).message, contains('Settings → Keys'));
    });

    test('callback link detection', () {
      expect(isEnableBankingCallback(Uri.parse('ploutos://callback/enable-banking?code=1')), isTrue);
      expect(isEnableBankingCallback(Uri.parse('https://evil.example/enable-banking')), isFalse);
    });
  });
}
