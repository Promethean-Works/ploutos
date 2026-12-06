import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/database/app_database.dart';
import 'core/providers.dart';
import 'core/router.dart';
import 'core/security/key_vault.dart';
import 'core/theme/ploutos_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final vault = KeyVault(const SecureSecretStore());
  final db = AppDatabase.onDevice(await AppDatabase.defaultPath(), await vault.databaseKey());
  runApp(ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      keyVaultProvider.overrideWithValue(vault),
    ],
    child: const PloutosApp(),
  ));
}

class PloutosApp extends StatefulWidget {
  const PloutosApp({super.key, this.initialLocation = '/home'});
  final String initialLocation;

  @override
  State<PloutosApp> createState() => _PloutosAppState();
}

class _PloutosAppState extends State<PloutosApp> {
  late final _router = buildRouter(initialLocation: widget.initialLocation);

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
        title: 'Ploutos',
        debugShowCheckedModeBanner: false,
        theme: PloutosTheme.dark(),
        routerConfig: _router,
      );
}
