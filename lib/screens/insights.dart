import 'dart:math';

import 'package:expensetracker/models/money.dart';
import 'package:expensetracker/models/summary.dart';
import 'package:expensetracker/state.dart';
import 'package:expensetracker/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

class InsightsScreen extends ConsumerStatefulWidget {
  const InsightsScreen({super.key});

  @override
  ConsumerState<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends ConsumerState<InsightsScreen> {
  DateTime _month = monthOf(DateTime.now());

  String _comparison(MonthSummary current, MonthSummary previous, Currency c) {
    final name = DateFormat.MMMM().format(previous.month);
    if (previous.expense == 0) return 'No spending in $name to compare with';
    final change = current.expense - previous.expense;
    if (change == 0) return 'The same as $name';
    return '${c.format(change.abs())} ${change > 0 ? 'more' : 'less'} than $name';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final currency = ref.watch(settingsProvider).currency;
    final categories = ref.watch(categoryMapProvider);
    final txs = ref.watch(transactionsProvider);
    final thisMonth = monthOf(DateTime.now());
    final trend = [
      for (var i = 5; i >= 0; i--) MonthSummary.of(addMonths(_month, -i), txs)
    ];
    final current = trend.last;
    final top = current.topCategories;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous month',
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: () => setState(() => _month = addMonths(_month, -1)),
            ),
            Expanded(
              child: Text(DateFormat.yMMMM().format(_month),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge),
            ),
            IconButton(
              tooltip: 'Next month',
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: _month.isBefore(thisMonth)
                  ? () => setState(() => _month = addMonths(_month, 1))
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Spent', style: theme.textTheme.titleSmall),
                FittedBox(
                  child: Text(currency.format(current.expense),
                      style: theme.textTheme.headlineMedium
                          ?.copyWith(fontWeight: FontWeight.w800)),
                ),
                Text(_comparison(current, trend[4], currency),
                    style: TextStyle(color: scheme.onSurfaceVariant)),
                const SizedBox(height: 20),
                _TrendBars(
                  months: trend,
                  currency: currency,
                  onTap: (m) => setState(() => _month = m),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Where it went', style: theme.textTheme.titleMedium),
                if (top.isEmpty)
                  const EmptyState(
                    icon: Icons.bar_chart_rounded,
                    title: 'No spending this month',
                    message: 'Add an expense to see it broken down here.',
                  ),
                for (final entry in top)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Row(
                      children: [
                        CategoryAvatar(categories[entry.key], size: 40),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                        categories[entry.key]?.name ??
                                            'Unknown',
                                        overflow: TextOverflow.ellipsis),
                                  ),
                                  Text(
                                    '${currency.format(entry.value)} · ${(entry.value / current.expense * 100).round()}%',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              FractionallySizedBox(
                                widthFactor:
                                    max(entry.value / top.first.value, 0.01),
                                child: Container(
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: scheme.primary,
                                    borderRadius:
                                        const BorderRadiusDirectional.horizontal(
                                            end: Radius.circular(4)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Six months of spending, each labelled with its total. Tap one to open it.
class _TrendBars extends StatelessWidget {
  const _TrendBars(
      {required this.months, required this.currency, required this.onTap});
  final List<MonthSummary> months;
  final Currency currency;
  final ValueChanged<DateTime> onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final highest = months.map((m) => m.expense).reduce(max);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final m in months)
          Expanded(
            child: Semantics(
              button: true,
              label:
                  '${DateFormat.yMMMM().format(m.month)}, spent ${currency.format(m.expense)}',
              excludeSemantics: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => onTap(m.month),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Column(
                    children: [
                      FittedBox(
                        child: Text(
                          m.expense == 0
                              ? '–'
                              : NumberFormat.compact().format(m.expense / 100),
                          style: TextStyle(
                              fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        width: 24,
                        height:
                            highest == 0 ? 2 : max(2, 110 * m.expense / highest),
                        decoration: BoxDecoration(
                          color: m == months.last
                              ? scheme.primary
                              : scheme.outlineVariant,
                          borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(4)),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        DateFormat.MMM().format(m.month),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              m == months.last ? FontWeight.w700 : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
