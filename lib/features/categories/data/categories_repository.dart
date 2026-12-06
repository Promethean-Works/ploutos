import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';

typedef CategoryGroupWithCategories = ({CategoryGroup group, List<Category> categories});

class CategoriesRepository {
  CategoriesRepository(this._db);
  final AppDatabase _db;

  Stream<List<CategoryGroupWithCategories>> watchGrouped() {
    final q = _db.select(_db.categoryGroups).join([
      leftOuterJoin(
        _db.categories,
        _db.categories.groupId.equalsExp(_db.categoryGroups.id) & _db.categories.isArchived.equals(false),
      ),
    ])
      ..orderBy([OrderingTerm.asc(_db.categoryGroups.sortOrder), OrderingTerm.asc(_db.categories.sortOrder)]);
    return q.watch().map((rows) {
      final out = <String, CategoryGroupWithCategories>{};
      for (final r in rows) {
        final g = r.readTable(_db.categoryGroups);
        final entry = out.putIfAbsent(g.id, () => (group: g, categories: <Category>[]));
        final c = r.readTableOrNull(_db.categories);
        if (c != null) entry.categories.add(c);
      }
      return out.values.toList();
    });
  }
}
