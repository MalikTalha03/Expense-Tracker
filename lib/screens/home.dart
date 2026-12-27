import 'package:expensetracker/backup/state.dart';
import 'package:expensetracker/models/summary.dart';
import 'package:expensetracker/screens/backup.dart';
import 'package:expensetracker/screens/budgets.dart';
import 'package:expensetracker/state.dart';
import 'package:expensetracker/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, required this.onSeeAll});
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final settings = ref.watch(settingsProvider);
    final currency = settings.currency;
    final txs = ref.watch(transactionsProvider);
    final now = DateTime.now();
    final month = MonthSummary.of(now, txs);
    final budget = settings.monthlyBudget;
    final overBudget = ref.watch(categoriesProvider).where((c) =>
        c.budgetMinor != null && (month.byCategory[c.id] ?? 0) > c.budgetMinor!);

    final backupWarning = ref.watch(backupProvider).warning(now);

    Widget figure(IconData icon, String label, int minor) => Expanded(
          child: Row(
            children: [
              Icon(icon, size: 20, color: scheme.onPrimaryContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: TextStyle(color: scheme.onPrimaryContainer)),
                    FittedBox(
                      child: Text(
                        currency.format(minor),
                        style: theme.textTheme.titleMedium?.copyWith(
                            color: scheme.onPrimaryContainer,
                            fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      children: [
        Text(DateFormat.yMMMM().format(now),
            style: theme.textTheme.titleMedium
                ?.copyWith(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 12),
        if (backupWarning != null)
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: Icon(Icons.cloud_off_rounded, color: scheme.error),
              title: Text(backupWarning),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const BackupScreen())),
            ),
          ),
        Card(
          color: scheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Balance this month',
                    style: TextStyle(color: scheme.onPrimaryContainer)),
                FittedBox(
                  child: Text(
                    currency.format(month.balance),
                    style: theme.textTheme.displaySmall?.copyWith(
                        color: scheme.onPrimaryContainer,
                        fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    figure(Icons.south_west_rounded, 'Income', month.income),
                    const SizedBox(width: 12),
                    figure(Icons.north_east_rounded, 'Spent', month.expense),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const BudgetsScreen())),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                          child: Text('Monthly budget',
                              style: theme.textTheme.titleMedium)),
                      const Icon(Icons.chevron_right_rounded),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (budget == null)
                    Text('Set a budget to see how much you can still spend.',
                        style: TextStyle(color: scheme.onSurfaceVariant))
                  else
                    BudgetBar(
                        spent: month.expense,
                        budget: budget,
                        currency: currency),
                  for (final c in overBudget)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Row(
                        children: [
                          Icon(Icons.warning_amber_rounded,
                              size: 20, color: scheme.error),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                                '${c.name} is ${currency.format(month.byCategory[c.id]! - c.budgetMinor!)} over budget'),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(child: Text('Recent', style: theme.textTheme.titleMedium)),
            if (txs.isNotEmpty)
              TextButton(onPressed: onSeeAll, child: const Text('See all')),
          ],
        ),
        if (txs.isEmpty)
          const EmptyState(
            icon: Icons.savings_rounded,
            title: 'Nothing here yet',
            message: 'Tap Add to record the first thing you spent today.',
          )
        else
          for (final tx in txs.take(5)) TxTile(tx),
      ],
    );
  }
}
