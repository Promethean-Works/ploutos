import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ploutos/core/database/app_database.dart';
import 'package:ploutos/core/providers.dart';
import 'package:ploutos/core/security/key_vault.dart';
import 'package:ploutos/features/banking/data/plaid/plaid_connector.dart';
import 'package:ploutos/main.dart';

class FakeLink implements PlaidLinkLauncher {
  @override
  Future<PlaidLinkResult> open(String linkToken) async =>
      const PlaidLinkSuccess(publicToken: 'pub', institutionName: 'Chase');
}

void main() {
  late AppDatabase db;
  late KeyVault vault;

  final fakePlaid = MockClient((req) async {
    final res = switch (req.url.path) {
      '/link/token/create' => {'link_token': 'link'},
      '/item/public_token/exchange' => {'access_token': 'acc', 'item_id': 'item'},
      '/accounts/get' => {
        'accounts': [
          {
            'account_id': 'a',
            'type': 'depository',
            'subtype': 'checking',
            'name': 'Total Checking',
            'balances': {'current': 1200, 'iso_currency_code': 'USD'},
          },
        ],
      },
      '/transactions/sync' => {'added': [], 'modified': [], 'removed': [], 'next_cursor': 'c', 'has_more': false},
      _ => <String, Object>{},
    };
    return http.Response(jsonEncode(res), 200);
  });

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    vault = KeyVault(MemorySecretStore());
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          keyVaultProvider.overrideWithValue(vault),
          httpClientProvider.overrideWithValue(fakePlaid),
          plaidLinkLauncherProvider.overrideWithValue(FakeLink()),
        ],
        child: const PloutosApp(initialLocation: '/connect', syncOnStart: false),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> settle(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 50 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await tester.pumpAndSettle();
  }

  testWidgets('without keys, asks to add them', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Connect with Plaid'));
    await settle(tester, () => find.text('Add your Plaid keys').evaluate().isNotEmpty);
    expect(find.text('Add your Plaid keys'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Plaid connect ends on Bank connections with the new bank', (tester) async {
    await tester.runAsync(() async {
      await vault.write(Secret.plaidClientId, 'c');
      await vault.write(Secret.plaidSecret, 's');
    });
    await pump(tester);
    await tester.tap(find.text('Connect with Plaid'));
    await settle(tester, () => find.text('Chase').evaluate().isNotEmpty);
    expect(find.text('Bank connections'), findsOneWidget);
    expect(find.text('Chase'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
