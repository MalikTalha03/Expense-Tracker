import 'package:expensetracker/screens/activity.dart';
import 'package:expensetracker/screens/home.dart';
import 'package:expensetracker/screens/insights.dart';
import 'package:expensetracker/screens/settings.dart';
import 'package:expensetracker/screens/transaction_form.dart';
import 'package:flutter/material.dart';

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;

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
