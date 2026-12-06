import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers.dart';
import '../../../core/theme/ploutos_theme.dart';
import '../../../core/widgets/category_icon.dart';
import '../../../core/widgets/common.dart';
import '../../transactions/domain/transaction_models.dart';

/// What you earned and spent per category in a month, and the result.
class CashFlowScreen extends ConsumerWidget {
  const CashFlowScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(analyticsMonthProvider);
    final statement = ref.watch(cashFlowProvider);
    final now = DateTime.now();
    final isCurrent = month.year == now.year && month.month == now.month;

    return Scaffold(
      appBar: AppBar(title: const Text('Analytics')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Previous month',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => ref.read(analyticsMonthProvider.notifier).shift(-1),
              ),
              SizedBox(
                width: 160,
                child: Text(
                  DateFormat.yMMMM().format(month),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                icon: const Icon(Icons.chevron_right),
                onPressed: isCurrent ? null : () => ref.read(analyticsMonthProvider.notifier).shift(1),
              ),
            ],
          ),
          statement.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Text('Could not compute: $e'),
            data: (s) => _Statement(s),
          ),
        ],
      ),
    );
  }
}

class _Statement extends StatelessWidget {
  const _Statement(this.s);
  final CashFlowStatement s;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: PloutosColors.mutedInk);
    final total = s.earned.minor.abs() + s.spent.minor.abs();
    final earnedFlex = total == 0 ? 1 : (s.earned.minor.abs() * 1000 ~/ total).clamp(1, 999);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: PloutosColors.gold),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Text('Net result', style: muted),
                const SizedBox(height: 4),
                AmountText(s.net, style: Theme.of(context).textTheme.displaySmall),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          Text('Earned', style: muted),
                          AmountText(s.earned),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Text('Spent', style: muted),
                          AmountText(-s.spent),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: SizedBox(
                    height: 6,
                    child: Row(
                      children: [
                        Expanded(
                          flex: earnedFlex,
                          child: const ColoredBox(color: PloutosColors.inflow, child: SizedBox.expand()),
                        ),
                        Expanded(
                          flex: 1000 - earnedFlex,
                          child: const ColoredBox(color: PloutosColors.outflow, child: SizedBox.expand()),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SectionHeader('Earnings'),
        if (s.income.isEmpty) Text('No income recorded this month.', style: muted),
        for (final l in s.income) _Line(l, inflow: true),
        SectionHeader('Spending by category'),
        if (s.spending.isEmpty) Text('No spending recorded this month.', style: muted),
        for (final l in s.spending) _Line(l, inflow: false),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.l, {required this.inflow});
  final CategoryTotal l;
  final bool inflow;

  @override
  Widget build(BuildContext context) {
    final color = inflow ? PloutosColors.inflow : PloutosColors.outflow;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(l.categoryId == null ? Icons.help_outline : categoryIcon(l.iconKey), color: PloutosColors.gold),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(l.name)),
                    AmountText(inflow ? l.total : -l.total),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: l.share,
                          minHeight: 4,
                          color: color,
                          backgroundColor: PloutosColors.surfaceHigh,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 44,
                      child: Text(
                        '${(l.share * 100).toStringAsFixed(1)}%',
                        textAlign: TextAlign.end,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: PloutosColors.mutedInk),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
