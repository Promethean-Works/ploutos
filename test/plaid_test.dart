import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ploutos/core/database/app_database.dart';
import 'package:ploutos/core/money/money.dart';
import 'package:ploutos/core/security/key_vault.dart';
import 'package:ploutos/features/accounts/data/accounts_repository.dart';
import 'package:ploutos/features/accounts/domain/account_models.dart';
import 'package:ploutos/features/banking/data/banking_service.dart';
import 'package:ploutos/features/banking/data/enable_banking/enable_banking_connector.dart';
import 'package:ploutos/features/banking/data/plaid/plaid_client.dart';
import 'package:ploutos/features/banking/data/plaid/plaid_connector.dart';
import 'package:ploutos/features/banking/data/plaid/plaid_mapper.dart';
import 'package:ploutos/features/banking/domain/bank_models.dart';

Json ptx(
  String id, {
  String account = 'acc-chk',
  num amount = 4.8,
  bool pending = false,
  String date = '2026-11-20',
  String name = 'STARBUCKS #123',
  String? merchant = 'Starbucks',
  String? pfc,
  String? pfcDetailed,
}) => {
  'transaction_id': id,
  'account_id': account,
  'amount': amount,
  'iso_currency_code': 'USD',
  'date': date,
  'name': name,
  'merchant_name': merchant,
  'pending': pending,
  if (pfc != null) 'personal_finance_category': {'primary': pfc, 'detailed': pfcDetailed ?? pfc},
};

class FakeLink implements PlaidLinkLauncher {
  FakeLink(this.result);
  PlaidLinkResult result;
  final tokens = <String>[];
  @override
  Future<PlaidLinkResult> open(String linkToken) async {
    tokens.add(linkToken);
    return result;
  }
}

void main() {
  group('mapper', () {
    test('Plaid outflow (positive) becomes negative; merchant is the payee', () {
      final t = PlaidMapper.transaction(ptx('t1', amount: 4.8), 'USD');
      expect(t.amount, const Money(-480, 'USD'));
      expect(t.payee, 'Starbucks');
      expect(t.description, 'STARBUCKS #123');
      expect(t.status, BankTransactionStatus.booked);
    });

    test('Plaid inflow (negative) becomes positive', () {
      final t = PlaidMapper.transaction(ptx('t2', amount: -3200, merchant: null, name: 'ACME PAYROLL'), 'USD');
      expect(t.amount, const Money(320000, 'USD'));
      expect(t.payee, 'ACME PAYROLL');
      expect(t.description, '');
    });

    test('float amounts are converted exactly', () {
      expect(PlaidMapper.transaction(ptx('t', amount: 0.1 + 0.2), 'USD').amount, const Money(-30, 'USD'));
      expect(PlaidMapper.transaction(ptx('t', amount: 1234.56), 'USD').amount, const Money(-123456, 'USD'));
    });

    test('credit card balance is negative and keeps its limit', () {
      final a = PlaidMapper.account({
        'account_id': 'cc',
        'type': 'credit',
        'subtype': 'credit card',
        'name': 'Sapphire',
        'mask': '4321',
        'balances': {'current': 3589.83, 'limit': 12000, 'iso_currency_code': 'USD'},
      });
      expect(a.type, AccountType.creditCard);
      expect(a.balance, const Money(-358983, 'USD'));
      expect(a.creditLimit, const Money(1200000, 'USD'));
      expect(a.mask, '4321');
    });

    test('savings subtype and depository default', () {
      expect(PlaidMapper.accountType('depository', 'savings'), AccountType.savings);
      expect(PlaidMapper.accountType('depository', 'checking'), AccountType.checking);
      expect(PlaidMapper.accountType('loan', 'mortgage'), AccountType.loan);
    });

    test('personal finance category hints', () {
      expect(
        PlaidMapper.categoryFor({'primary': 'FOOD_AND_DRINK', 'detailed': 'FOOD_AND_DRINK_GROCERIES'}),
        'grp_needs_1',
      );
      expect(
        PlaidMapper.categoryFor({'primary': 'FOOD_AND_DRINK', 'detailed': 'FOOD_AND_DRINK_COFFEE'}),
        'grp_wants_0',
      );
      expect(PlaidMapper.categoryFor({'primary': 'INCOME', 'detailed': 'INCOME_WAGES'}), 'grp_income_0');
      expect(PlaidMapper.categoryFor({'primary': 'TRANSFER_OUT', 'detailed': 'TRANSFER_OUT_ACCOUNT_TRANSFER'}), isNull);
      expect(PlaidMapper.categoryFor(null), isNull);
    });

    test('error codes', () {
      expect(PlaidClient.errorFrom({'error_code': 'ITEM_LOGIN_REQUIRED'}).needsReconnect, isTrue);
      expect(PlaidClient.errorFrom({'error_code': 'INVALID_API_KEYS'}).message, contains('Settings → Keys'));
      expect(
        PlaidClient.errorFrom({'error_code': 'INVALID_ANDROID_PACKAGE_NAME'}).message,
        contains('works.promethean.ploutos'),
      );
      expect(
        PlaidClient.errorFrom({'error_code': 'X', 'display_message': 'Bank is down'}).message,
        'Plaid: Bank is down',
      );
    });
  });

  group('connector against a fake Plaid', () {
    late AppDatabase db;
    late KeyVault vault;
    late List<http.Request> requests;
    // Each /transactions/sync call pops the next page for the given cursor.
    late Map<String?, List<Json>> pages;
    late String? accountsError;
    late int mutationErrors;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      vault = KeyVault(MemorySecretStore());
      await vault.write(Secret.plaidClientId, 'cid');
      await vault.write(Secret.plaidSecret, 'sec');
      requests = [];
      accountsError = null;
      mutationErrors = 0;
      pages = {
        null: [
          {
            'added': [
              ptx('t1', pfc: 'FOOD_AND_DRINK', pfcDetailed: 'FOOD_AND_DRINK_COFFEE'),
              ptx('p1', amount: 20, pending: true, merchant: 'Target'),
            ],
            'modified': [],
            'removed': [],
            'next_cursor': 'c1',
            'has_more': true,
          },
        ],
        'c1': [
          {
            'added': [
              ptx(
                't2',
                amount: -3200,
                merchant: null,
                name: 'ACME PAYROLL',
                pfc: 'INCOME',
                pfcDetailed: 'INCOME_WAGES',
              ),
            ],
            'modified': [],
            'removed': [],
            'next_cursor': 'c2',
            'has_more': false,
          },
        ],
      };
    });
    tearDown(() => db.close());

    PlaidConnector connector() => PlaidConnector(
      db: db,
      vault: vault,
      clock: () => DateTime(2026, 12, 7, 12),
      httpClient: MockClient((req) async {
        requests.add(req);
        expect(req.headers['PLAID-CLIENT-ID'], 'cid');
        expect(req.headers['PLAID-SECRET'], 'sec');
        expect(req.url.host, 'sandbox.plaid.com');
        final body = jsonDecode(req.body) as Json;
        Json res;
        switch (req.url.path) {
          case '/link/token/create':
            res = {'link_token': body.containsKey('access_token') ? 'link-update' : 'link-new'};
          case '/item/public_token/exchange':
            expect(body['public_token'], 'public-1');
            res = {'access_token': 'access-1', 'item_id': 'item-1'};
          case '/accounts/get':
            if (accountsError != null) {
              return http.Response(jsonEncode({'error_code': accountsError, 'error_type': 'ITEM_ERROR'}), 400);
            }
            res = {
              'accounts': [
                {
                  'account_id': 'acc-chk',
                  'type': 'depository',
                  'subtype': 'checking',
                  'name': 'Plaid Checking',
                  'mask': '0000',
                  'balances': {'current': 110.5, 'iso_currency_code': 'USD'},
                },
              ],
            };
          case '/transactions/sync':
            if (mutationErrors > 0) {
              mutationErrors--;
              return http.Response(jsonEncode({'error_code': 'TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION'}), 400);
            }
            final queue = pages[body['cursor'] as String?];
            res = queue == null || queue.isEmpty
                ? {'added': [], 'modified': [], 'removed': [], 'next_cursor': body['cursor'], 'has_more': false}
                : queue.removeAt(0);
          case '/item/remove':
            res = {};
          default:
            return http.Response('', 404);
        }
        return http.Response(jsonEncode(res), 200);
      }),
    );

    Future<String> connect(PlaidConnector c) async {
      final link = FakeLink(const PlaidLinkSuccess(publicToken: 'public-1', institutionName: 'Chase'));
      final id = await c.connect(link, android: true);
      expect(link.tokens, ['link-new']);
      return id!;
    }

    test('connect stores the item, token, accounts and paged transactions', () async {
      final c = connector();
      final id = await connect(c);
      final linkReq = jsonDecode(requests.first.body) as Json;
      expect(linkReq['android_package_name'], 'works.promethean.ploutos');
      expect(linkReq['products'], ['transactions']);

      final inst = await (db.select(db.institutions)..where((i) => i.id.equals(id))).getSingle();
      expect(inst.provider, 'plaid');
      expect(inst.name, 'Chase');
      expect(inst.externalRef, 'item-1');
      expect(inst.syncCursor, 'c2');
      expect(await vault.readToken(id), 'access-1');

      final acc = await db.select(db.accounts).getSingle();
      expect(acc.reportedBalanceMinor, 11050);
      final txs = await db.select(db.transactions).get();
      expect(txs, hasLength(3));
      final coffee = txs.firstWhere((t) => t.externalId == 't1');
      expect(coffee.categoryId, 'grp_wants_0');
      expect(coffee.categorySource, 'bank');
      expect(txs.firstWhere((t) => t.externalId == 't2').categoryId, 'grp_income_0');
      expect(txs.firstWhere((t) => t.externalId == 'p1').status, 'pending');
    });

    test('incremental sync: pending posts, modified updates, removed deletes; user category kept', () async {
      final c = connector();
      final id = await connect(c);
      await (db.update(db.transactions)..where((t) => t.externalId.equals('t2'))).write(
        const TransactionsCompanion(categoryId: Value('grp_income_2'), categorySource: Value('user')),
      );
      pages['c2'] = [
        {
          'added': [ptx('t3', amount: 20, merchant: 'Target')], // posted version of p1
          'modified': [ptx('t2', amount: -3250, merchant: null, name: 'ACME PAYROLL')],
          'removed': [
            {'transaction_id': 'p1'},
          ],
          'next_cursor': 'c3',
          'has_more': false,
        },
      ];
      final r = await c.sync(id);
      expect((r.inserted, r.updated), (1, 1));
      final txs = await db.select(db.transactions).get();
      expect(txs.map((t) => t.externalId), unorderedEquals(['t1', 't2', 't3']));
      final pay = txs.firstWhere((t) => t.externalId == 't2');
      expect(pay.amountMinor, 325000);
      expect(pay.categoryId, 'grp_income_2');
      expect(txs.every((t) => t.status == 'booked'), isTrue);
    });

    test('user rules win over Plaid categories', () async {
      await db
          .into(db.categoryRules)
          .insert(
            CategoryRulesCompanion.insert(
              id: 'r',
              field: 'payee',
              operator: 'contains',
              pattern: 'starbucks',
              categoryId: 'grp_needs_1',
            ),
          );
      await connect(connector());
      final coffee = await (db.select(db.transactions)..where((t) => t.externalId.equals('t1'))).getSingle();
      expect(coffee.categoryId, 'grp_needs_1');
      expect(coffee.categorySource, 'rule');
    });

    test('restarts paging when Plaid reports a mutation', () async {
      final c = connector();
      mutationErrors = 1;
      await connect(c);
      expect(await db.select(db.transactions).get(), hasLength(3));
    });

    test('login required is recorded; reconnect uses update mode', () async {
      final c = connector();
      final id = await connect(c);
      accountsError = 'ITEM_LOGIN_REQUIRED';
      await expectLater(
        c.sync(id),
        throwsA(isA<BankSyncException>().having((e) => e.needsReconnect, 'reconnect', true)),
      );
      expect((await db.select(db.institutions).get()).firstWhere((i) => i.id == id).lastError, contains('Reconnect'));

      accountsError = null;
      final link = FakeLink(const PlaidLinkSuccess(publicToken: 'unused'));
      expect(await c.reconnect(id, link, android: false), isTrue);
      expect(link.tokens, ['link-update']);
      expect((await db.select(db.institutions).get()).firstWhere((i) => i.id == id).lastError, isNull);
    });

    test('closing Link connects nothing; a Link error is shown', () async {
      final c = connector();
      expect(await c.connect(FakeLink(const PlaidLinkExit()), android: false), isNull);
      expect(await db.select(db.institutions).get(), hasLength(1)); // only manual
      expect(
        () => c.connect(FakeLink(const PlaidLinkExit(message: 'Institution not supported')), android: false),
        throwsA(isA<BankSyncException>()),
      );
    });

    test('disconnect removes the item, token and data', () async {
      final c = connector();
      final id = await connect(c);
      await c.disconnect(id);
      expect(requests.last.url.path, '/item/remove');
      expect(await vault.readToken(id), isNull);
      expect(await db.select(db.accounts).get(), isEmpty);
      expect(await db.select(db.transactions).get(), isEmpty);
    });

    test('BankingService.syncDue respects intervals per provider and skips manual', () async {
      final c = connector();
      final id = await connect(c);
      var now = DateTime(2026, 12, 7, 12, 30);
      final service = BankingService(
        db: db,
        plaid: c,
        enableBanking: EnableBankingConnector(
          db: db,
          vault: vault,
          httpClient: MockClient((_) async => http.Response('', 500)),
        ),
        clock: () => now,
      );
      expect(await service.syncDue(), isEmpty); // synced 30 min ago (clock of connector is 12:00)
      now = DateTime(2026, 12, 7, 13, 30);
      expect((await service.syncDue()).keys, [id]);
      expect((await service.syncDue(force: true)).keys, [id]);
      // Manual accounts are never synced.
      await AccountsRepository(db)
          .createManualAccount(name: 'Cash', type: AccountType.cash, startingBalance: const Money.zero('USD'));
      expect((await service.syncDue(force: true)).keys, [id]);
    });
  });
}
