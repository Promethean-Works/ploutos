import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart' show manualInstitutionId;
import '../../../core/providers.dart';
import '../../../core/theme/ploutos_theme.dart';
import '../../../core/widgets/category_icon.dart';
import '../../../core/widgets/common.dart';
import '../domain/transaction_models.dart';
import 'add_transaction_sheet.dart';
import 'category_picker.dart';

class TransactionsScreen extends ConsumerWidget {
  const TransactionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final txs = ref.watch(transactionsProvider);
    final accounts = ref.watch(accountsProvider).value ?? const [];
    final hasAccounts = accounts.isNotEmpty;
    final hasManual = accounts.any((a) => a.account.institutionId == manualInstitutionId);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Transactions'),
        actions: [
          IconButton(
            tooltip: 'Import CSV',
            icon: const Icon(Icons.upload_file_outlined),
            onPressed: () => context.push('/import'),
          ),
        ],
      ),
      floatingActionButton: hasManual
          ? FloatingActionButton(
              tooltip: 'Add transaction',
              onPressed: () => showAddTransactionSheet(context),
              child: const Icon(Icons.add),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'Search payee or description',
                prefixIcon: Icon(Icons.search),
                isDense: true,
              ),
              onChanged: ref.read(transactionSearchProvider.notifier).set,
            ),
          ),
          Expanded(
            child: txs.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Could not load transactions: $e')),
              data: (list) => list.isEmpty
                  ? EmptyState(
                      icon: Icons.receipt_long_outlined,
                      title: 'No transactions yet',
                      message: hasAccounts
                          ? 'Add one with the + button, or connect a bank.'
                          : 'Add an account on Home first.',
                    )
                  : _GroupedList(list),
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupedList extends StatelessWidget {
  const _GroupedList(this.items);
  final List<TransactionView> items;

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    String label(DateTime d) {
      final diff = today.difference(DateUtils.dateOnly(d)).inDays;
      if (diff == 0) return 'Today, ${DateFormat.MMMd().format(d)}';
      if (diff == 1) return 'Yesterday, ${DateFormat.MMMd().format(d)}';
      return DateFormat.yMMMd().format(d);
    }

    final children = <Widget>[];
    DateTime? current;
    for (final t in items) {
      final day = DateUtils.dateOnly(t.tx.bookedOn);
      if (day != current) {
        current = day;
        children.add(SectionHeader(label(day)));
      }
      children.add(Padding(padding: const EdgeInsets.only(bottom: 8), child: TransactionTile(t)));
    }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 96), children: children);
  }
}

class TransactionTile extends ConsumerWidget {
  const TransactionTile(this.t, {super.key});
  final TransactionView t;

  Future<void> _pickCategory(BuildContext context, WidgetRef ref) async {
    final picked = await showCategoryPicker(context, incoming: !t.amount.isNegative);
    if (picked == null) return;
    await ref.read(transactionsRepositoryProvider).setCategory(t.tx.id, picked.categoryId);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: PloutosColors.mutedInk);
    final uncategorized = t.isUncategorized;
    final subtitle = t.isTransfer ? 'Transfer' : t.category?.name ?? 'Uncategorized';

    return Card(
      shape: uncategorized
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: PloutosColors.gold),
            )
          : null,
      child: InkWell(
        onTap: () => _pickCategory(context, ref),
        onLongPress: () => _confirmDelete(context, ref),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: PloutosColors.surfaceHigh,
                foregroundColor: uncategorized ? PloutosColors.gold : PloutosColors.mutedInk,
                child: Icon(uncategorized ? Icons.help_outline : categoryIcon(t.category?.iconKey), size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.tx.payee, style: Theme.of(context).textTheme.titleSmall),
                    Text(
                      '$subtitle · ${t.accountName}${t.tx.status == 'pending' ? ' · pending' : ''}',
                      style: uncategorized ? muted?.copyWith(color: PloutosColors.gold) : muted,
                    ),
                  ],
                ),
              ),
              AmountText(t.amount),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete transaction?'),
        content: Text('${t.tx.payee} · ${t.amount.format()}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok ?? false) await ref.read(transactionsRepositoryProvider).delete(t.tx.id);
  }
}
