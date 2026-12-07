import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/common.dart';

import 'tables.dart';

part 'app_database.g.dart';

/// Id of the built-in institution that owns manually tracked accounts.
const manualInstitutionId = 'manual';

@DriftDatabase(
  tables: [Institutions, Accounts, CategoryGroups, Categories, BudgetAllocations, Transactions, CategoryRules],
)
class AppDatabase extends _$AppDatabase {
  /// Use with `NativeDatabase.memory()` in tests.
  AppDatabase(super.e);

  /// Opens the encrypted on-device database at [path] with [key]
  /// (see `KeyVault.databaseKey`).
  AppDatabase.onDevice(String path, String key)
    : super(
        driftDatabase(
          name: 'ploutos',
          native: DriftNativeOptions(databasePath: () async => path, setup: (db) => applyEncryptionKey(db, key)),
        ),
      );

  static Future<String> defaultPath() async {
    final dir = await getApplicationSupportDirectory();
    return p.join(dir.path, 'ploutos.sqlite');
  }

  /// Unlocks the database with [key] and fails loudly if the bundled SQLite
  /// has no encryption support (Dart can silently fall back to the system
  /// SQLite when native assets fail to load).
  static void applyEncryptionKey(CommonDatabase db, String key) {
    if (!hasCipherSupport(db)) {
      throw StateError('SQLite3MultipleCiphers is not loaded; refusing to open an unencrypted database.');
    }
    db.execute("PRAGMA key = '${key.replaceAll("'", "''")}';");
    // Touch the schema so a wrong key fails here instead of on first query.
    db.select('SELECT count(*) FROM sqlite_master;');
  }

  static bool hasCipherSupport(CommonDatabase db) => db.select('PRAGMA cipher;').isNotEmpty;

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _seed();
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(institutions, institutions.country);
        await m.addColumn(institutions, institutions.logoUrl);
        await m.addColumn(institutions, institutions.lastError);
        await m.addColumn(accounts, accounts.providerRef);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  static const _seedGroups = <(String, String, String, List<(String, String)>)>[
    (
      'grp_income',
      'Income',
      'income',
      [('Salary', 'work'), ('Dividends & interest', 'interest'), ('Other income', 'income')],
    ),
    (
      'grp_needs',
      'Needs & obligations',
      'expense',
      [
        ('Rent & housing', 'home'),
        ('Groceries', 'groceries'),
        ('Utilities', 'utilities'),
        ('Transport', 'transport'),
        ('Health', 'health'),
        ('Insurance', 'insurance'),
      ],
    ),
    (
      'grp_wants',
      'Wants & lifestyle',
      'expense',
      [
        ('Dining out', 'dining'),
        ('Entertainment', 'entertainment'),
        ('Shopping', 'shopping'),
        ('Subscriptions', 'subscriptions'),
        ('Travel', 'travel'),
      ],
    ),
    ('grp_savings', 'Savings & debt', 'expense', [('Emergency fund', 'savings'), ('Debt payments', 'debt')]),
  ];

  Future<void> _seed() async {
    final now = DateTime.now();
    await batch((b) {
      b.insert(
        institutions,
        InstitutionsCompanion.insert(
          id: manualInstitutionId,
          provider: 'manual',
          name: 'Manual accounts',
          createdAt: now,
        ),
      );
      for (final (gi, g) in _seedGroups.indexed) {
        b.insert(categoryGroups, CategoryGroupsCompanion.insert(id: g.$1, name: g.$2, sortOrder: Value(gi)));
        for (final (ci, c) in g.$4.indexed) {
          b.insert(
            categories,
            CategoriesCompanion.insert(
              id: '${g.$1}_$ci',
              groupId: g.$1,
              name: c.$1,
              kind: g.$3,
              iconKey: Value(c.$2),
              sortOrder: Value(ci),
            ),
          );
        }
      }
    });
  }
}
