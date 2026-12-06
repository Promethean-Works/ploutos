import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers.dart';
import '../../../core/theme/ploutos_theme.dart';
import '../../../core/widgets/category_icon.dart';
import '../../../core/widgets/common.dart';

/// Envelope budget. M0 lists the category structure; assigning money per
/// month ("Ready to Assign") arrives with the budgeting milestone.
class BudgetScreen extends ConsumerWidget {
  const BudgetScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(categoriesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Budget')),
      body: groups.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (list) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            for (final g in list)
              if (g.categories.isNotEmpty && g.categories.first.kind == 'expense') ...[
                SectionHeader(g.group.name),
                Card(
                  child: Column(
                    children: [
                      for (final c in g.categories)
                        ListTile(
                          leading: Icon(categoryIcon(c.iconKey), color: PloutosColors.gold),
                          title: Text(c.name),
                        ),
                    ],
                  ),
                ),
              ],
          ],
        ),
      ),
    );
  }
}
