import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/accounts/presentation/home_screen.dart';
import '../features/analytics/presentation/cash_flow_screen.dart';
import '../features/assistant/presentation/assistant_screen.dart';
import '../features/banking/presentation/choose_provider_screen.dart';
import '../features/banking/presentation/connect_bank_screen.dart';
import '../features/banking/presentation/connections_screen.dart';
import '../features/budget/presentation/budget_screen.dart';
import '../features/import/presentation/csv_import_screen.dart';
import '../features/settings/presentation/keys_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/transactions/presentation/transactions_screen.dart';

GoRouter buildRouter({String initialLocation = '/home'}) {
  final rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');
  return GoRouter(
    navigatorKey: rootKey,
    initialLocation: initialLocation,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: '/home', builder: (_, _) => const HomeScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/transactions', builder: (_, _) => const TransactionsScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/budget', builder: (_, _) => const BudgetScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/analytics', builder: (_, _) => const CashFlowScreen())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/ai', builder: (_, _) => const AssistantScreen())],
          ),
        ],
      ),
      GoRoute(path: '/import', parentNavigatorKey: rootKey, builder: (_, _) => const CsvImportScreen()),
      GoRoute(path: '/connections', parentNavigatorKey: rootKey, builder: (_, _) => const ConnectionsScreen()),
      GoRoute(
        path: '/connect',
        parentNavigatorKey: rootKey,
        builder: (_, _) => const ChooseProviderScreen(),
        routes: [
          GoRoute(path: 'enable-banking', parentNavigatorKey: rootKey, builder: (_, _) => const ConnectBankScreen()),
        ],
      ),
      GoRoute(
        path: '/settings',
        parentNavigatorKey: rootKey,
        builder: (_, _) => const SettingsScreen(),
        routes: [GoRoute(path: 'keys', parentNavigatorKey: rootKey, builder: (_, _) => const KeysScreen())],
      ),
    ],
  );
}

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: shell,
    bottomNavigationBar: NavigationBar(
      selectedIndex: shell.currentIndex,
      onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
      destinations: const [
        NavigationDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: 'Home'),
        NavigationDestination(icon: Icon(Icons.swap_vert), label: 'Transactions'),
        NavigationDestination(
          icon: Icon(Icons.pie_chart_outline),
          selectedIcon: Icon(Icons.pie_chart),
          label: 'Budget',
        ),
        NavigationDestination(
          icon: Icon(Icons.bar_chart_outlined),
          selectedIcon: Icon(Icons.bar_chart),
          label: 'Analytics',
        ),
        NavigationDestination(
          icon: Icon(Icons.auto_awesome_outlined),
          selectedIcon: Icon(Icons.auto_awesome),
          label: 'Ploutos AI',
        ),
      ],
    ),
  );
}
