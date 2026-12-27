import 'package:expensetracker/models/money.dart';
import 'package:expensetracker/screens/budgets.dart';
import 'package:expensetracker/screens/categories.dart';
import 'package:expensetracker/state.dart';
import 'package:expensetracker/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<Currency?> pickCurrency(BuildContext context, Currency current) =>
    showModalBottomSheet<Currency>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          for (final c in Currency.all)
            ListTile(
              title: Text(c.name),
              subtitle: Text('${c.code} · ${c.symbol}'),
              selected: c.code == current.code,
              trailing:
                  c.code == current.code ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(ctx, c),
            ),
        ],
      ),
    );

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    void open(Widget screen) => Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => screen));

    return ListView(
      padding: const EdgeInsets.all(8),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Text('Settings',
              style: Theme.of(context)
                  .textTheme
                  .headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700)),
        ),
        ListTile(
          leading: const Icon(Icons.payments_outlined),
          title: const Text('Currency'),
          subtitle: Text(
              '${settings.currency.name}. Changing it does not convert amounts.'),
          onTap: () async {
            final picked = await pickCurrency(context, settings.currency);
            if (picked == null || !context.mounted) return;
            await guard(context, () => notifier.setCurrency(picked));
          },
        ),
        ListTile(
          leading: const Icon(Icons.savings_outlined),
          title: const Text('Monthly budgets'),
          onTap: () => open(const BudgetsScreen()),
        ),
        ListTile(
          leading: const Icon(Icons.category_outlined),
          title: const Text('Categories'),
          onTap: () => open(const CategoriesScreen()),
        ),
        const ListTile(
          leading: Icon(Icons.dark_mode_outlined),
          title: Text('Appearance'),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
              ButtonSegment(value: ThemeMode.light, label: Text('Light')),
              ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
            ],
            selected: {settings.themeMode},
            onSelectionChanged: (s) =>
                guard(context, () => notifier.setThemeMode(s.first)),
          ),
        ),
        const SizedBox(height: 16),
        const ListTile(
          leading: Icon(Icons.lock_outline_rounded),
          title: Text('Your data stays on this phone'),
          subtitle: Text('No account needed. ExpenseMate never uploads your '
              'transactions.'),
        ),
      ],
    );
  }
}
