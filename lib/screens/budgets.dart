import 'package:expensetracker/models/models.dart';
import 'package:expensetracker/models/money.dart';
import 'package:expensetracker/models/summary.dart';
import 'package:expensetracker/state.dart';
import 'package:expensetracker/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class BudgetsScreen extends ConsumerWidget {
  const BudgetsScreen({super.key});

  Future<void> _edit(BuildContext context, String title, int? current,
      Currency currency, Future<void> Function(int? minor) save) async {
    final result = await showDialog<({int? minor})>(
      context: context,
      builder: (_) =>
          _BudgetDialog(title: title, current: current, currency: currency),
    );
    if (result == null || !context.mounted) return;
    await guard(context, () => save(result.minor));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final currency = settings.currency;
    final month =
        MonthSummary.of(DateTime.now(), ref.watch(transactionsProvider));
    final categories = ref
        .watch(categoriesProvider)
        .where((c) => c.type == TxType.expense && !c.archived);

    Widget row(Widget leading, String title, int spent, int? budget,
            VoidCallback onTap) =>
        Card(
          margin: const EdgeInsets.only(bottom: 10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  leading,
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 6),
                        if (budget == null)
                          Text('${currency.format(spent)} spent · Set a budget')
                        else
                          BudgetBar(
                              spent: spent, budget: budget, currency: currency),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Monthly budgets')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          row(
            const Icon(Icons.account_balance_wallet_rounded, size: 36),
            'Everything',
            month.expense,
            settings.monthlyBudget,
            () => _edit(context, 'Total budget', settings.monthlyBudget,
                currency, ref.read(settingsProvider.notifier).setMonthlyBudget),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
            child: Text('By category',
                style: Theme.of(context).textTheme.titleSmall),
          ),
          for (final c in categories)
            row(
              CategoryAvatar(c),
              c.name,
              month.byCategory[c.id] ?? 0,
              c.budgetMinor,
              () => _edit(
                context,
                '${c.name} budget',
                c.budgetMinor,
                currency,
                (minor) => ref.read(categoriesProvider.notifier).save(Category(
                      id: c.id,
                      name: c.name,
                      iconKey: c.iconKey,
                      colorValue: c.colorValue,
                      type: c.type,
                      budgetMinor: minor,
                    )),
              ),
            ),
        ],
      ),
    );
  }
}

class _BudgetDialog extends StatefulWidget {
  const _BudgetDialog(
      {required this.title, required this.current, required this.currency});
  final String title;
  final int? current;
  final Currency currency;

  @override
  State<_BudgetDialog> createState() => _BudgetDialogState();
}

class _BudgetDialogState extends State<_BudgetDialog> {
  late final _controller = TextEditingController(
      text: widget.current == null
          ? ''
          : widget.currency.toInput(widget.current!));
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final minor = widget.currency.parse(_controller.text);
    if (minor == null) {
      setState(() => _error = 'Enter an amount above zero');
    } else {
      Navigator.pop(context, (minor: minor));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onSubmitted: (_) => _save(),
          decoration: InputDecoration(
            labelText: 'Per month',
            prefixText: '${widget.currency.symbol} ',
            errorText: _error,
          ),
        ),
        actions: [
          if (widget.current != null)
            TextButton(
              onPressed: () => Navigator.pop(context, (minor: null)),
              child: const Text('Remove'),
            ),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          TextButton(onPressed: _save, child: const Text('Save')),
        ],
      );
}
