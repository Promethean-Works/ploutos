import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/database/app_database.dart';
import 'core/providers.dart';
import 'core/router.dart';
import 'core/security/key_vault.dart';
import 'core/theme/ploutos_theme.dart';
import 'features/banking/data/enable_banking/enable_banking_connector.dart';
import 'features/banking/domain/bank_models.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final vault = KeyVault(const SecureSecretStore());
  final db = AppDatabase.onDevice(await AppDatabase.defaultPath(), await vault.databaseKey());
  runApp(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), keyVaultProvider.overrideWithValue(vault)],
      child: PloutosApp(deepLinks: AppLinks().uriLinkStream),
    ),
  );
}

class PloutosApp extends ConsumerStatefulWidget {
  const PloutosApp({super.key, this.initialLocation = '/home', this.deepLinks, this.syncOnStart = true});
  final String initialLocation;

  /// Incoming `ploutos://` links (bank authorisation callbacks).
  final Stream<Uri>? deepLinks;

  /// Refresh bank connections that are due when the app opens.
  final bool syncOnStart;

  @override
  ConsumerState<PloutosApp> createState() => _PloutosAppState();
}

class _PloutosAppState extends ConsumerState<PloutosApp> with WidgetsBindingObserver {
  late final _router = buildRouter(initialLocation: widget.initialLocation);
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<Uri>? _links;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _links = widget.deepLinks?.listen(_onLink);
    if (widget.syncOnStart) WidgetsBinding.instance.addPostFrameCallback((_) => _syncDue());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.syncOnStart) _syncDue();
  }

  Future<void> _syncDue() async {
    try {
      await ref.read(bankingServiceProvider).syncDue();
    } catch (_) {
      // Errors are recorded on each connection and shown in Bank connections.
    }
  }

  Future<void> _onLink(Uri uri) async {
    if (!isEnableBankingCallback(uri)) return;
    _router.go('/home');
    _router.push('/connections');
    _toast('Finishing bank connection…');
    try {
      await ref.read(enableBankingProvider).completeConnect(uri);
      _toast('Bank connected');
    } on BankSyncException catch (e) {
      _toast(e.message);
    }
  }

  void _toast(String text) {
    _messenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _links?.cancel();
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Ploutos',
    debugShowCheckedModeBanner: false,
    theme: PloutosTheme.dark(),
    scaffoldMessengerKey: _messenger,
    routerConfig: _router,
  );
}
