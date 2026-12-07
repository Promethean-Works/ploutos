import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers.dart';
import '../../../core/theme/ploutos_theme.dart';
import '../domain/bank_models.dart';

/// Pick how to connect: Plaid (US, Canada, UK) or Enable Banking (Europe).
class ChooseProviderScreen extends ConsumerStatefulWidget {
  const ChooseProviderScreen({super.key, this.isAndroid});

  /// Overrides platform detection (tests).
  final bool? isAndroid;

  @override
  ConsumerState<ChooseProviderScreen> createState() => _ChooseProviderScreenState();
}

class _ChooseProviderScreenState extends ConsumerState<ChooseProviderScreen> {
  var _plaidBusy = false;

  Future<void> _connectPlaid() async {
    final plaid = ref.read(plaidProvider);
    final messenger = ScaffoldMessenger.of(context);
    if (!await plaid.isConfigured()) {
      if (mounted) _askForKeys('Plaid');
      return;
    }
    setState(() => _plaidBusy = true);
    try {
      final id = await plaid.connect(
        ref.read(plaidLinkLauncherProvider),
        android: widget.isAndroid ?? Platform.isAndroid,
        language: mounted ? Localizations.localeOf(context).languageCode : 'en',
      );
      if (id != null && mounted) {
        messenger.showSnackBar(const SnackBar(content: Text('Bank connected')));
        context.pushReplacement('/connections');
      }
    } on BankSyncException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _plaidBusy = false);
    }
  }

  Future<void> _connectEnableBanking() async {
    if (!await ref.read(enableBankingProvider).isConfigured()) {
      if (mounted) _askForKeys('Enable Banking');
      return;
    }
    if (mounted) context.push('/connect/enable-banking');
  }

  void _askForKeys(String provider) => showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Add your $provider keys'),
      content: Text(
        'Ploutos connects to banks with your own $provider account. Add its keys in Settings → Keys first.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Not now')),
        TextButton(
          onPressed: () {
            Navigator.pop(c);
            context.push('/settings/keys');
          },
          child: const Text('Open Keys'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Connect bank')),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        Text(
          'Choose the service for your bank. Your keys, your connection: no Ploutos server sits in between.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: PloutosColors.mutedInk),
        ),
        const SizedBox(height: 16),
        _ProviderCard(
          region: 'United States, Canada, United Kingdom',
          name: 'Plaid',
          points: const ['Thousands of US and Canadian banks and card issuers', 'Checking, savings, cards and loans'],
          action: 'Connect with Plaid',
          busy: _plaidBusy,
          onTap: _plaidBusy ? null : _connectPlaid,
          highlighted: false,
        ),
        const SizedBox(height: 16),
        _ProviderCard(
          region: 'Europe (PSD2)',
          name: 'Enable Banking',
          points: const ['2,500+ European banks', 'Sign in with your bank app'],
          action: 'Connect with Enable Banking',
          busy: false,
          onTap: _connectEnableBanking,
          highlighted: true,
        ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: const Icon(Icons.lock_outline, color: PloutosColors.gold),
            title: const Text('Private by design'),
            subtitle: const Text(
              'Your bank login happens at your bank. Ploutos only stores the access it is given, encrypted on this phone.',
            ),
          ),
        ),
      ],
    ),
  );
}

class _ProviderCard extends StatelessWidget {
  const _ProviderCard({
    required this.region,
    required this.name,
    required this.points,
    required this.action,
    required this.busy,
    required this.onTap,
    required this.highlighted,
  });

  final String region;
  final String name;
  final List<String> points;
  final String action;
  final bool busy;
  final VoidCallback? onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: PloutosColors.mutedInk, letterSpacing: 1);
    final button = busy
        ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))
        : Text(action);
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: highlighted ? PloutosColors.gold : PloutosColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(region.toUpperCase(), style: muted),
            const SizedBox(height: 6),
            Text(name, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            for (final p in points) Text('•  $p'),
            const SizedBox(height: 16),
            highlighted
                ? FilledButton(onPressed: onTap, child: button)
                : OutlinedButton(onPressed: onTap, child: button),
          ],
        ),
      ),
    );
  }
}
