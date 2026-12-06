import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ploutos_theme.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.account_balance_outlined, color: PloutosColors.gold),
                title: const Text('Bank connections'),
                subtitle: const Text('Connect, sync and renew bank access'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/connections'),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.key_outlined, color: PloutosColors.gold),
                title: const Text('Keys'),
                subtitle: const Text('Enable Banking, Plaid and AI provider credentials'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/settings/keys'),
              ),
              const Divider(),
              const ListTile(
                leading: Icon(Icons.lock_outline, color: PloutosColors.gold),
                title: Text('Encrypted on this device'),
                subtitle: Text('Your ledger is stored in an encrypted database. Keys stay in the system keychain.'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: const Icon(Icons.info_outline, color: PloutosColors.gold),
            title: const Text('About Ploutos'),
            subtitle: const Text('Open source under the Apache License 2.0 · Promethean Works'),
            onTap: () => showLicensePage(context: context, applicationName: 'Ploutos'),
          ),
        ),
      ],
    ),
  );
}
