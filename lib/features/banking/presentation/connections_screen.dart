import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/providers.dart';
import '../../../core/theme/ploutos_theme.dart';
import '../../../core/widgets/common.dart';
import '../data/enable_banking/enable_banking_connector.dart';
import '../data/plaid/plaid_connector.dart';
import '../domain/bank_models.dart';
import 'connect_bank_screen.dart';

/// Bank connections: sync status, consent expiry, sync / reconnect / remove.
class ConnectionsScreen extends ConsumerWidget {
  const ConnectionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connections = ref.watch(connectionsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Bank connections')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/connect'),
        icon: const Icon(Icons.add_link),
        label: const Text('Connect bank'),
      ),
      body: connections.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (list) => list.isEmpty
            ? EmptyState(
                icon: Icons.account_balance_outlined,
                title: 'No banks connected',
                message: 'Connect a bank with your own Plaid or Enable Banking keys to import accounts and transactions automatically.',
                action: FilledButton.icon(
                  onPressed: () => context.push('/connect'),
                  icon: const Icon(Icons.add_link),
                  label: const Text('Connect bank'),
                ),
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                itemCount: list.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (_, i) => ConnectionCard(institution: list[i]),
              ),
      ),
    );
  }
}

class ConnectionCard extends ConsumerStatefulWidget {
  const ConnectionCard({super.key, required this.institution});
  final Institution institution;

  @override
  ConsumerState<ConnectionCard> createState() => _ConnectionCardState();
}

class _ConnectionCardState extends ConsumerState<ConnectionCard> {
  var _syncing = false;

  Future<void> _sync() async {
    setState(() => _syncing = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await ref.read(bankingServiceProvider).sync(widget.institution);
      messenger.showSnackBar(SnackBar(content: Text('Synced: ${r.inserted} new, ${r.updated} updated')));
    } on BankSyncException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _reconnect() async {
    final inst = widget.institution;
    if (inst.provider != PlaidConnector.provider) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ConnectBankScreen(reconnectInstitutionId: inst.id, reconnectBankName: inst.name),
        ),
      );
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _syncing = true);
    try {
      final done = await ref
          .read(plaidProvider)
          .reconnect(inst.id, ref.read(plaidLinkLauncherProvider), android: Platform.isAndroid);
      if (done) messenger.showSnackBar(const SnackBar(content: Text('Bank reconnected')));
    } on BankSyncException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _remove() async {
    final inst = widget.institution;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Remove ${inst.name}?'),
        content: const Text('Bank access is revoked and its accounts and transactions are deleted from this device.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok ?? false) await ref.read(bankingServiceProvider).disconnect(inst);
  }

  @override
  Widget build(BuildContext context) {
    final inst = widget.institution;
    final now = DateTime.now();
    final days = inst.consentDaysLeft(now);
    final expired = days != null && days < 0;
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: PloutosColors.mutedInk);
    final warn = Theme.of(context).textTheme.bodySmall?.copyWith(color: PloutosColors.outflow);

    final status = <Widget>[
      Text(
        inst.lastSyncedAt == null
            ? 'Not synced yet'
            : 'Last sync ${DateFormat.MMMd().add_Hm().format(inst.lastSyncedAt!)}',
        style: muted,
      ),
      if (days != null)
        Text(
          expired ? 'Access ended – reconnect' : 'Access for $days more day${days == 1 ? '' : 's'}',
          style: expired || days <= 7 ? warn : muted,
        ),
      if (inst.lastError != null) Text(inst.lastError!, style: warn),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                BankLogo(url: inst.logoUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(inst.name, style: Theme.of(context).textTheme.titleSmall),
                      ...status,
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: 4,
              children: [
                TextButton(onPressed: _remove, child: const Text('Remove')),
                TextButton(onPressed: _reconnect, child: const Text('Reconnect')),
                OutlinedButton.icon(
                  onPressed: _syncing || expired ? null : _sync,
                  icon: _syncing
                      ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.sync, size: 18),
                  label: const Text('Sync'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
