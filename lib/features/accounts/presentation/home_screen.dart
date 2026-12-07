import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/providers.dart';
import '../../../core/theme/ploutos_theme.dart';
import '../../../core/widgets/common.dart';
import '../../banking/data/enable_banking/enable_banking_connector.dart';
import '../../banking/domain/bank_models.dart';
import '../domain/account_models.dart';
import 'add_account_sheet.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsProvider);
    final base = ref.watch(baseCurrencyProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('PLOUTOS', style: TextStyle(letterSpacing: 3)),
        actions: [
          IconButton(
            tooltip: 'Bank connections',
            icon: const Icon(Icons.account_balance_outlined),
            onPressed: () => context.push('/connections'),
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showAddAccountSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('Account'),
      ),
      body: accounts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load accounts: $e')),
        data: (list) {
          if (list.isEmpty) {
            return EmptyState(
              icon: Icons.account_balance_outlined,
              title: 'Add your first account',
              message: 'Connect a bank to import accounts automatically, or track an account by hand.',
              action: Column(
                children: [
                  FilledButton.icon(
                    onPressed: () => context.push('/connect'),
                    icon: const Icon(Icons.add_link),
                    label: const Text('Connect bank'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => showAddAccountSheet(context),
                    icon: const Icon(Icons.add),
                    label: const Text('Add account'),
                  ),
                ],
              ),
            );
          }
          final netWorth = ref.watch(netWorthProvider).value!;
          final others = netWorth.byCurrency.entries.where((e) => e.key != base).toList();
          final groups = <String, List<AccountView>>{};
          for (final a in list) {
            final label = a.type.isLiability
                ? 'Credit & loans'
                : switch (a.type) {
                    AccountType.savings || AccountType.investment => 'Savings & investments',
                    _ => 'Everyday',
                  };
            groups.putIfAbsent(label, () => []).add(a);
          }

          final now = DateTime.now();
          final attention = [
            for (final c in ref.watch(connectionsProvider).value ?? const <Institution>[])
              if (c.lastError != null || (c.consentDaysLeft(now) ?? 99) <= 7) c,
          ];

          return RefreshIndicator(
            onRefresh: () async {
              final results = await ref.read(enableBankingProvider).syncDue(minInterval: Duration.zero);
              final failed = results.values.whereType<BankSyncException>().toList();
              if (context.mounted && failed.isNotEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failed.first.message)));
              }
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                for (final c in attention)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: const BorderSide(color: PloutosColors.outflow),
                      ),
                      child: ListTile(
                        leading: const Icon(Icons.warning_amber_rounded, color: PloutosColors.outflow),
                        title: Text(c.name),
                        subtitle: Text(
                          c.lastError ??
                              'Bank access ends in ${c.consentDaysLeft(now)} days. Reconnect to keep syncing.',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push('/connections'),
                      ),
                    ),
                  ),
                Text(
                  'NET WORTH',
                  style: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(color: PloutosColors.gold, letterSpacing: 1.2),
                ),
                const SizedBox(height: 4),
                AmountText(
                  netWorth.inCurrency(base),
                  signed: false,
                  neutral: true,
                  style: Theme.of(context).textTheme.displaySmall,
                ),
                for (final e in others)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: AmountText(e.value, signed: false, neutral: true),
                  ),
                for (final g in groups.entries) ...[
                  SectionHeader(g.key),
                  for (final a in g.value)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AccountTile(account: a),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class AccountTile extends StatelessWidget {
  const AccountTile({super.key, required this.account});
  final AccountView account;

  IconData get _icon => switch (account.type) {
    AccountType.checking => Icons.account_balance_outlined,
    AccountType.savings => Icons.savings_outlined,
    AccountType.creditCard => Icons.credit_card,
    AccountType.cash => Icons.payments_outlined,
    AccountType.investment => Icons.show_chart,
    AccountType.loan => Icons.request_quote_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final a = account;
    final mask = a.account.mask;
    final util = a.utilization;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: PloutosColors.surfaceHigh,
                  foregroundColor: PloutosColors.gold,
                  child: Icon(_icon, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(a.account.name, style: Theme.of(context).textTheme.titleSmall),
                      Text(
                        [
                          a.type.label,
                          if (mask != null) '•••• $mask',
                          if (a.account.institutionId != manualInstitutionId) a.institutionName,
                        ].join(' · '),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: PloutosColors.mutedInk),
                      ),
                    ],
                  ),
                ),
                AmountText(a.balance, signed: false, neutral: !a.balance.isNegative),
              ],
            ),
            if (util != null) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: util,
                  minHeight: 5,
                  backgroundColor: PloutosColors.surfaceHigh,
                  color: util > 0.3 ? PloutosColors.outflow : PloutosColors.gold,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Text(
                    '${(util * 100).round()}% utilization',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: PloutosColors.mutedInk),
                  ),
                  const Spacer(),
                  Text(
                    'Limit ${a.creditLimit!.format()}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: PloutosColors.mutedInk),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
