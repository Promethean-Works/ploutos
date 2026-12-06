import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/providers.dart';
import '../../../core/theme/ploutos_theme.dart';
import '../../../core/widgets/common.dart';
import '../domain/bank_models.dart';

/// EEA countries plus the UK, Norway, Iceland and Liechtenstein.
const enableBankingCountries = <String, String>{
  'AT': 'Austria',
  'BE': 'Belgium',
  'BG': 'Bulgaria',
  'HR': 'Croatia',
  'CY': 'Cyprus',
  'CZ': 'Czechia',
  'DK': 'Denmark',
  'EE': 'Estonia',
  'FI': 'Finland',
  'FR': 'France',
  'DE': 'Germany',
  'GR': 'Greece',
  'HU': 'Hungary',
  'IS': 'Iceland',
  'IE': 'Ireland',
  'IT': 'Italy',
  'LV': 'Latvia',
  'LI': 'Liechtenstein',
  'LT': 'Lithuania',
  'LU': 'Luxembourg',
  'MT': 'Malta',
  'NL': 'Netherlands',
  'NO': 'Norway',
  'PL': 'Poland',
  'PT': 'Portugal',
  'RO': 'Romania',
  'SK': 'Slovakia',
  'SI': 'Slovenia',
  'ES': 'Spain',
  'SE': 'Sweden',
  'GB': 'United Kingdom',
};

final _countryProvider = NotifierProvider<_Country, String>(_Country.new);

class _Country extends Notifier<String> {
  @override
  String build() => 'PT';
  void set(String c) => state = c;
}

final _banksProvider = FutureProvider.autoDispose<List<Bank>>((ref) {
  final country = ref.watch(_countryProvider);
  return ref.watch(enableBankingProvider).banks(country);
});

/// Choose a European bank and start the PSD2 consent in the browser.
/// [reconnectInstitutionId] renews an existing connection.
class ConnectBankScreen extends ConsumerStatefulWidget {
  const ConnectBankScreen({super.key, this.reconnectInstitutionId, this.reconnectBankName});
  final String? reconnectInstitutionId;
  final String? reconnectBankName;

  @override
  ConsumerState<ConnectBankScreen> createState() => _ConnectBankScreenState();
}

class _ConnectBankScreenState extends ConsumerState<ConnectBankScreen> {
  var _query = '';
  String? _opening;

  Future<void> _connect(Bank bank) async {
    setState(() => _opening = bank.name);
    try {
      final url = await ref
          .read(enableBankingProvider)
          .startConnect(
            bank,
            reconnectInstitutionId: widget.reconnectInstitutionId,
            language: Localizations.localeOf(context).languageCode,
          );
      // The default browser, not a web view, so bank-app (SCA) switching works.
      final ok = await launchUrl(url, mode: LaunchMode.externalApplication);
      if (!ok) throw const BankSyncException('Could not open the browser.');
    } on BankSyncException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final country = ref.watch(_countryProvider);
    final banks = ref.watch(_banksProvider);
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: PloutosColors.mutedInk);

    return Scaffold(
      appBar: AppBar(title: Text(widget.reconnectInstitutionId == null ? 'Connect bank' : 'Reconnect bank')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                SizedBox(
                  width: 150,
                  child: DropdownButtonFormField<String>(
                    initialValue: country,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Country', isDense: true),
                    items: [
                      for (final e in enableBankingCountries.entries)
                        DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (c) => ref.read(_countryProvider.notifier).set(c!),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    decoration: const InputDecoration(
                      hintText: 'Search banks',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: banks.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => EmptyState(
                icon: Icons.key_off_outlined,
                title: 'Cannot list banks',
                message: e is BankSyncException ? e.message : '$e',
                action: OutlinedButton(onPressed: () => context.push('/settings/keys'), child: const Text('Open Keys')),
              ),
              data: (list) {
                var shown = list.where((b) => _query.isEmpty || b.name.toLowerCase().contains(_query)).toList();
                final hint = widget.reconnectBankName?.toLowerCase();
                if (hint != null && _query.isEmpty) {
                  shown = [
                    ...shown.where((b) => b.name.toLowerCase() == hint),
                    ...shown.where((b) => b.name.toLowerCase() != hint),
                  ];
                }
                if (shown.isEmpty) {
                  return const EmptyState(
                    icon: Icons.search_off,
                    title: 'No banks found',
                    message: 'Try another name or country.',
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final b = shown[i];
                    return Card(
                      child: ListTile(
                        leading: BankLogo(url: b.logoUrl),
                        title: Text(b.name),
                        subtitle: Text('Access for up to ${b.maxConsentDays.clamp(1, 180)} days', style: muted),
                        trailing: _opening == b.name
                            ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.chevron_right),
                        onTap: _opening == null ? () => _connect(b) : null,
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class BankLogo extends StatelessWidget {
  const BankLogo({super.key, this.url, this.size = 40});
  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = CircleAvatar(
      radius: size / 2,
      backgroundColor: PloutosColors.surfaceHigh,
      foregroundColor: PloutosColors.gold,
      child: Icon(Icons.account_balance_outlined, size: size / 2),
    );
    if (url == null) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size / 4),
      child: Container(
        color: Colors.white,
        width: size,
        height: size,
        padding: const EdgeInsets.all(4),
        child: Image.network(url!, fit: BoxFit.contain, errorBuilder: (_, _, _) => fallback),
      ),
    );
  }
}
