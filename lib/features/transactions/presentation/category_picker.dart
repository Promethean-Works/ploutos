import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers.dart';
import '../../../core/theme/ploutos_theme.dart';
import '../../../core/widgets/category_icon.dart';

/// Result of the picker; `categoryId == null` means "clear the category".
typedef CategoryPick = ({String? categoryId});

/// Lets the user choose a category. Income categories are listed first for
/// [incoming] amounts.
Future<CategoryPick?> showCategoryPicker(BuildContext context, {required bool incoming}) =>
    showModalBottomSheet<CategoryPick>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CategoryPicker(incoming: incoming),
    );

class _CategoryPicker extends ConsumerWidget {
  const _CategoryPicker({required this.incoming});
  final bool incoming;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(categoriesProvider).value ?? const [];
    final ordered = [...groups]
      ..sort((a, b) {
        int rank(String kind) => (kind == 'income') == incoming ? 0 : 1;
        final ka = a.categories.isEmpty ? 'expense' : a.categories.first.kind;
        final kb = b.categories.isEmpty ? 'expense' : b.categories.first.kind;
        return rank(ka).compareTo(rank(kb));
      });

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text('Category', style: Theme.of(context).textTheme.headlineSmall),
          for (final g in ordered)
            if (g.categories.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 4),
                child: Text(g.group.name, style: const TextStyle(color: PloutosColors.gold)),
              ),
              for (final c in g.categories)
                ListTile(
                  leading: Icon(categoryIcon(c.iconKey)),
                  title: Text(c.name),
                  onTap: () => Navigator.pop(context, (categoryId: c.id)),
                ),
            ],
          const Divider(),
          ListTile(
            leading: const Icon(Icons.clear),
            title: const Text('Uncategorized'),
            onTap: () => Navigator.pop(context, (categoryId: null)),
          ),
        ],
      ),
    );
  }
}
