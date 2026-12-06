import 'package:material_ui/material_ui.dart';

import '../money/money.dart';
import '../theme/ploutos_theme.dart';

/// Signed amount coloured green for inflows, red for outflows.
class AmountText extends StatelessWidget {
  const AmountText(this.amount, {super.key, this.style, this.signed = true, this.neutral = false});

  final Money amount;
  final TextStyle? style;
  final bool signed;

  /// Use the normal text colour (e.g. balances that are not flows).
  final bool neutral;

  @override
  Widget build(BuildContext context) {
    final color = neutral
        ? null
        : amount.isNegative
            ? PloutosColors.outflow
            : amount.isZero
                ? null
                : PloutosColors.inflow;
    return Text(
      amount.format(signed: signed),
      style: (style ?? Theme.of(context).textTheme.bodyLarge)?.copyWith(
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text.toUpperCase(),
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: PloutosColors.mutedInk,
                      letterSpacing: 1.1,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
            ?trailing,
          ],
        ),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48, color: PloutosColors.gold),
              const SizedBox(height: 16),
              Text(title, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: PloutosColors.mutedInk)),
              if (action != null) ...[const SizedBox(height: 24), action!],
            ],
          ),
        ),
      );
}
