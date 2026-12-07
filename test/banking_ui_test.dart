import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ploutos/core/database/app_database.dart';
import 'package:ploutos/core/providers.dart';
import 'package:ploutos/core/security/key_vault.dart';
import 'package:ploutos/main.dart';

void main() {
  late AppDatabase db;
  late KeyVault vault;
  late String lastState;

  final fakeBank = MockClient((req) async {
    Map<String, dynamic> body;
    switch ((req.method, req.url.path)) {
      case ('GET', '/aspsps'):
        body = {
          'aspsps': [
            {'name': 'Millennium BCP', 'country': 'PT', 'maximum_consent_validity': 15552000},
            {'name': 'Caixa Geral', 'country': 'PT', 'maximum_consent_validity': 7776000},
          ],
        };
      case ('POST', '/auth'):
        lastState = (jsonDecode(req.body) as Map)['state'] as String;
        body = {'url': 'https://bank.example/auth', 'authorization_id': 'a'};
      case ('POST', '/sessions'):
        body = {
          'session_id': 's1',
          'access': {'valid_until': '2027-06-01T00:00:00+00:00'},
          'accounts': [
            {
              'uid': 'u1',
              'identification_hash': 'h1',
              'currency': 'EUR',
              'cash_account_type': 'CACC',
              'product': 'Conta Ordenado',
            },
          ],
        };
      case ('GET', '/accounts/u1/balances'):
        body = {
          'balances': [
            {
              'balance_type': 'CLBD',
              'balance_amount': {'currency': 'EUR', 'amount': '2500.00'},
            },
          ],
        };
      case ('GET', '/accounts/u1/transactions'):
        body = {'transactions': [], 'continuation_key': null};
      default:
        return http.Response('', 404);
    }
    return http.Response(jsonEncode(body), 200);
  });

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    vault = KeyVault(MemorySecretStore());
    await vault.write(Secret.enableBankingAppId, 'app');
    await vault.write(
      Secret.enableBankingPrivateKey,
      File('test/fixtures/test_rsa_private_pkcs8.pem').readAsStringSync(),
    );
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, {String location = '/home', Stream<Uri>? links}) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          keyVaultProvider.overrideWithValue(vault),
          httpClientProvider.overrideWithValue(fakeBank),
        ],
        child: PloutosApp(initialLocation: location, deepLinks: links, syncOnStart: false),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('connections starts empty and offers to connect', (tester) async {
    await pump(tester, location: '/connections');
    expect(find.text('No banks connected'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('connect screen lists and filters banks', (tester) async {
    await pump(tester, location: '/connect/enable-banking');
    expect(find.text('Millennium BCP'), findsOneWidget);
    expect(find.text('Caixa Geral'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Search banks'), 'caixa');
    await tester.pumpAndSettle();
    expect(find.text('Millennium BCP'), findsNothing);
    expect(find.text('Access for up to 90 days'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('bank callback deep link completes the connection', (tester) async {
    final links = StreamController<Uri>();
    addTearDown(links.close);
    await pump(tester, links: links.stream);

    // Start the consent as the Connect screen would (the browser part is skipped).
    final container = ProviderScope.containerOf(tester.element(find.byType(PloutosApp)));
    await tester.runAsync(() async {
      final c = container.read(enableBankingProvider);
      await c.startConnect((await c.banks('PT')).firstWhere((b) => b.name == 'Millennium BCP'));
    });

    links.add(Uri.parse('ploutos://callback/enable-banking?code=ok&state=${Uri.encodeQueryComponent(lastState)}'));
    // completeConnect runs real async work (HTTP mock, RSA signing, database).
    for (var i = 0; i < 50 && find.textContaining('Last sync').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();

    expect(find.text('Bank connections'), findsOneWidget);
    expect(find.text('Millennium BCP'), findsOneWidget);
    expect(find.textContaining('Last sync'), findsOneWidget);
    final acc = await tester.runAsync(() => db.select(db.accounts).getSingle());
    expect(acc!.reportedBalanceMinor, 250000);
    await unmount(tester);
  });
}
