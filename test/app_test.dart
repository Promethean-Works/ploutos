import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ploutos/core/database/app_database.dart';
import 'package:ploutos/core/providers.dart';
import 'package:ploutos/core/security/key_vault.dart';
import 'package:ploutos/main.dart';

void main() {
  late AppDatabase db;
  late KeyVault vault;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    vault = KeyVault(MemorySecretStore());
  });

  Future<void> pumpApp(WidgetTester tester, {String location = '/home'}) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), keyVaultProvider.overrideWithValue(vault)],
        child: PloutosApp(initialLocation: location, syncOnStart: false),
      ),
    );
    await tester.pumpAndSettle();
  }

  tearDown(() => db.close());

  /// Unmounts the app so drift stream subscriptions are cancelled.
  Future<void> tearDownApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('add a manual account and see it in net worth', (tester) async {
    await pumpApp(tester);
    expect(find.text('Add your first account'), findsOneWidget);

    await tester.tap(find.text('Add account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Everyday');
    await tester.enterText(find.widgetWithText(TextFormField, 'Current balance'), '1.234,56');
    await tester.tap(find.widgetWithText(FilledButton, 'Add account').last);
    await tester.pumpAndSettle();

    expect(find.text('Everyday'), findsOneWidget);
    expect(find.text('€1,234.56'), findsWidgets);
    await tearDownApp(tester);
  });

  testWidgets('every tab opens', (tester) async {
    await pumpApp(tester);
    for (final (tab, title) in [
      ('Transactions', 'No transactions yet'),
      ('Budget', 'Needs & obligations'.toUpperCase()),
      ('Analytics', 'Net result'),
      ('Ploutos AI', 'Your financial assistant'),
    ]) {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget, reason: tab);
    }
    await tearDownApp(tester);
  });

  testWidgets('keys are saved to the vault and not shown again', (tester) async {
    await pumpApp(tester, location: '/settings/keys');
    await tester.enterText(find.widgetWithText(TextField, 'Application ID'), 'app-123');
    await tester.enterText(find.widgetWithText(TextField, 'Private key (PEM)'), 'PEM-DATA');
    await tester.tap(find.widgetWithText(OutlinedButton, 'Save').first);
    await tester.pumpAndSettle();

    expect(await vault.read(Secret.enableBankingAppId), 'app-123');
    expect(await vault.read(Secret.enableBankingPrivateKey), 'PEM-DATA');
    expect(find.text('PEM-DATA'), findsNothing);
    await tearDownApp(tester);
  });
}
