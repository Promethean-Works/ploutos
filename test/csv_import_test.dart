import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ploutos/core/database/app_database.dart';
import 'package:ploutos/core/money/money.dart';
import 'package:ploutos/core/providers.dart';
import 'package:ploutos/core/security/key_vault.dart';
import 'package:ploutos/features/accounts/data/accounts_repository.dart';
import 'package:ploutos/features/accounts/domain/account_models.dart';
import 'package:ploutos/features/import/data/csv_import_service.dart';
import 'package:ploutos/features/import/domain/csv_mapping.dart';
import 'package:ploutos/features/import/domain/csv_parser.dart';
import 'package:ploutos/features/import/presentation/csv_import_screen.dart';
import 'package:ploutos/main.dart';

const ptCsv = '''Data;Descrição;Débito;Crédito
03/02/2026;"Pingo Doce; Lisboa";23,45;
05/02/2026;Salário;;1.850,00
14/02/2026;Netflix;7,99;
''';

const usCsv = '''Date,Payee,Amount
02/13/2026,Coffee Shop,-4.50
02/14/2026,Paycheck,2000.00
''';

void main() {
  group('CsvParser', () {
    test('quotes, escaped quotes, embedded newlines and CRLF', () {
      final rows = CsvParser.parse('a,"b, c","say ""hi"""\r\n1,"two\nlines",3\r\n\r\n', delimiter: ',');
      expect(rows, [
        ['a', 'b, c', 'say "hi"'],
        ['1', 'two\nlines', '3'],
      ]);
    });

    test('detects semicolon, tab and comma', () {
      expect(CsvParser.detectDelimiter(ptCsv), ';');
      expect(CsvParser.detectDelimiter('a\tb\tc\n1\t2\t3'), '\t');
      expect(CsvParser.detectDelimiter(usCsv), ',');
    });

    test('decodes UTF-8 with BOM and falls back to Latin-1', () {
      expect(CsvParser.decode([0xEF, 0xBB, 0xBF, ...utf8.encode('Descrição')]), 'Descrição');
      expect(CsvParser.decode(latin1.encode('Descrição')), 'Descrição');
    });
  });

  group('CsvDateFormat', () {
    test('parses layouts and rejects impossible dates', () {
      expect(CsvDateFormat.dmy.parse('31.12.25'), DateTime(2025, 12, 31));
      expect(CsvDateFormat.mdy.parse('02/13/2026'), DateTime(2026, 2, 13));
      expect(CsvDateFormat.isoYmd.parse('2026-02-03T10:00:00'), DateTime(2026, 2, 3));
      expect(CsvDateFormat.dmy.parse('31/02/2026'), isNull);
      expect(CsvDateFormat.dmy.parse('Salário'), isNull);
    });
  });

  group('CsvMappingGuesser', () {
    test('Portuguese debit/credit file', () {
      final m = CsvMappingGuesser.guess(CsvParser.parse(ptCsv));
      expect(m.hasHeader, isTrue);
      expect(m.dateColumn, 0);
      expect(m.dateFormat, CsvDateFormat.dmy);
      expect(m.amountColumn, isNull);
      expect(m.debitColumn, 2);
      expect(m.creditColumn, 3);
      expect(m.payeeColumn, 1);
    });

    test('US single amount file with MM/DD dates', () {
      final m = CsvMappingGuesser.guess(CsvParser.parse(usCsv));
      expect(m.dateFormat, CsvDateFormat.mdy);
      expect(m.amountColumn, 2);
      expect(m.payeeColumn, 1);
    });

    test('headerless file found by content', () {
      final m = CsvMappingGuesser.guess(CsvParser.parse('2026-01-02,Rent,-900.00\n2026-01-03,Shop,-12.00\n'));
      expect(m.hasHeader, isFalse);
      expect(m.dateColumn, 0);
      expect(m.amountColumn, 2);
      expect(m.payeeColumn, 1);
    });
  });

  group('CsvConverter', () {
    final rows = CsvParser.parse(ptCsv);
    final mapping = CsvMappingGuesser.guess(rows);

    test('debit is outflow, credit is inflow, exact minor units', () {
      final c = CsvConverter.convert(rows, mapping, 'EUR');
      expect(c.errors, isEmpty);
      expect(c.transactions.map((t) => t.amount), [
        const Money(-2345, 'EUR'),
        const Money(185000, 'EUR'),
        const Money(-799, 'EUR'),
      ]);
      expect(c.transactions.first.payee, 'Pingo Doce; Lisboa');
      expect(c.transactions.first.bookedOn, DateTime(2026, 2, 3));
    });

    test('invert sign for card statements', () {
      final r = CsvParser.parse('Date,Payee,Amount\n2026-01-02,Shop,12.00\n2026-01-03,Refund,-2.00\n');
      final c = CsvConverter.convert(r, CsvMappingGuesser.guess(r).copyWith(invertSign: true), 'USD');
      expect(c.transactions.map((t) => t.amount.minor), [-1200, 200]);
    });

    test('bad rows are reported with their line, the rest still convert', () {
      final r = CsvParser.parse('Date,Payee,Amount\n2026-01-02,Shop,abc\nnope,X,1.00\n2026-01-04,Ok,-1.00\n');
      final c = CsvConverter.convert(r, CsvMappingGuesser.guess(r), 'USD');
      expect(c.transactions, hasLength(1));
      expect(c.errors.map((e) => e.line), [2, 3]);
    });

    test('ids are stable and identical rows stay distinct', () {
      final r = CsvParser.parse('Date,Payee,Amount\n2026-01-02,Coffee,-2.00\n2026-01-02,Coffee,-2.00\n');
      final m = CsvMappingGuesser.guess(r);
      final a = CsvConverter.convert(r, m, 'EUR').transactions.map((t) => t.externalId).toList();
      final b = CsvConverter.convert(r, m, 'EUR').transactions.map((t) => t.externalId).toList();
      expect(a, b);
      expect(a.toSet(), hasLength(2));
      expect(a.every((id) => id!.startsWith('csv:')), isTrue);
    });
  });

  group('CsvImportService', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('re-importing an overlapping file adds only new rows and keeps user edits', () async {
      final accountId = await AccountsRepository(db)
          .createManualAccount(name: 'Wallet', type: AccountType.checking, startingBalance: Money.zero('EUR'));
      final service = CsvImportService(db);
      final rows = CsvParser.parse(ptCsv);
      final mapping = CsvMappingGuesser.guess(rows);
      final first = CsvConverter.convert(rows.take(3).toList(), mapping, 'EUR').transactions;
      expect(await service.import(accountId, first), 2);

      // The user recategorises an imported row.
      final row = await (db.select(db.transactions)..limit(1)).getSingle();
      await (db.update(db.transactions)..where((t) => t.id.equals(row.id))).write(
        const TransactionsCompanion(categoryId: Value('grp_needs_1'), categorySource: Value('user')),
      );

      final all = CsvConverter.convert(rows, mapping, 'EUR').transactions;
      expect(await service.countExisting(accountId, all), 2);
      expect(await service.import(accountId, all), 1);
      expect(await db.transactions.count().getSingle(), 3);
      final kept = await (db.select(db.transactions)..where((t) => t.id.equals(row.id))).getSingle();
      expect(kept.categoryId, 'grp_needs_1');
      expect(kept.categorySource, 'user');
    });

    test('refuses transactions in another currency', () async {
      final accountId = await AccountsRepository(db)
          .createManualAccount(name: 'Wallet', type: AccountType.checking, startingBalance: Money.zero('EUR'));
      final rows = CsvParser.parse(usCsv);
      final usd = CsvConverter.convert(rows, CsvMappingGuesser.guess(rows), 'USD').transactions;
      expect(() => CsvImportService(db).import(accountId, usd), throwsArgumentError);
    });
  });

  group('CsvImportScreen', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    testWidgets('choose file, preview, import, then nothing new', (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.runAsync(
        () =>
            AccountsRepository(db)
                .createManualAccount(name: 'Wallet', type: AccountType.checking, startingBalance: Money.zero('EUR')),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            keyVaultProvider.overrideWithValue(KeyVault(MemorySecretStore())),
            csvFileReaderProvider.overrideWithValue(() async => (name: 'extrato.csv', text: ptCsv)),
          ],
          child: const PloutosApp(initialLocation: '/transactions', syncOnStart: false),
        ),
      );
      Future<void> settle(bool Function() done) async {
        for (var i = 0; i < 50 && !done(); i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
          await tester.pump(const Duration(milliseconds: 30));
        }
        await tester.pumpAndSettle();
      }

      await settle(() => find.byTooltip('Import CSV').evaluate().isNotEmpty);
      await tester.tap(find.byTooltip('Import CSV'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose file'));
      await settle(() => find.text('Import 3 transactions').evaluate().isNotEmpty);
      expect(find.text('Wallet (EUR)'), findsOneWidget);
      expect(find.text('3 new · 0 already imported'), findsOneWidget);
      expect(find.text('Pingo Doce; Lisboa'), findsOneWidget);

      await tester.tap(find.text('Import 3 transactions'));
      await settle(() => find.text('Imported 3 transactions').evaluate().isNotEmpty);
      expect(find.text('Imported 3 transactions'), findsOneWidget);
      expect(await tester.runAsync(() => db.transactions.count().getSingle()), 3);

      await tester.tap(find.byTooltip('Import CSV'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose file'));
      await settle(() => find.text('Nothing new to import').evaluate().isNotEmpty);
      expect(find.text('0 new · 3 already imported'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
