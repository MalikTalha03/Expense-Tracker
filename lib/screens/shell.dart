import 'package:expensetracker/backup/state.dart';
import 'package:expensetracker/screens/activity.dart';
import 'package:expensetracker/screens/backup.dart';
import 'package:expensetracker/screens/home.dart';
import 'package:expensetracker/screens/insights.dart';
import 'package:expensetracker/screens/settings.dart';
import 'package:expensetracker/screens/transaction_form.dart';
import 'package:expensetracker/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});

  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  int _tab = 0;
  bool _inviting = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _opened);
    WidgetsBinding.instance.addPostFrameCallback((_) => _opened());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _opened() async {
    if (!mounted) return;
    if (ref.read(backupProvider).session != null) {
      await ref.read(backupProvider.notifier).catchUp();
      return;
    }
    // Only once there is something worth losing, and never over other screens.
    final settings = ref.read(settingsProvider.notifier);
    final now = DateTime.now();
    if (_inviting ||
        ref.read(transactionsProvider).length < 5 ||
        !settings.shouldInvite(now) ||
        !(ModalRoute.of(context)?.isCurrent ?? false)) {
      return;
    }
    _inviting = true;
    try {
      await settings.postponeInvite(now);
      if (mounted) await showBackupInvite(context);
    } finally {
      _inviting = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          bottom: false,
          child: IndexedStack(
            index: _tab,
            children: [
              HomeScreen(onSeeAll: () => setState(() => _tab = 1)),
              const ActivityScreen(),
              const InsightsScreen(),
              const SettingsScreen(),
            ],
          ),
        ),
        floatingActionButton: _tab > 1
            ? null
            : FloatingActionButton.extended(
                onPressed: () => showTransactionForm(context),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add'),
              ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: 'Home'),
            NavigationDestination(
                icon: Icon(Icons.receipt_long_outlined),
                selectedIcon: Icon(Icons.receipt_long_rounded),
                label: 'Activity'),
            NavigationDestination(
                icon: Icon(Icons.bar_chart_outlined),
                selectedIcon: Icon(Icons.bar_chart_rounded),
                label: 'Insights'),
            NavigationDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings_rounded),
                label: 'Settings'),
          ],
        ),
      );
}
