import 'package:expensetracker/models/models.dart';
import 'package:expensetracker/models/money.dart';
import 'package:expensetracker/screens/transaction_form.dart';
import 'package:expensetracker/state.dart';
import 'package:expensetracker/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Runs a save, telling the user if it fails. Returns whether it worked.
Future<bool> guard(BuildContext context, Future<void> Function() action) =>
    guardWith(ScaffoldMessenger.of(context), action);

/// [guard] for callbacks that can outlive the widget that made them.
Future<bool> guardWith(
    ScaffoldMessengerState messenger, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } catch (error, stack) {
    FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack));
    messenger.showSnackBar(const SnackBar(
        content: Text("Couldn't save that change. Please try again.")));
    return false;
  }
}

class CategoryAvatar extends StatelessWidget {
  const CategoryAvatar(this.category, {super.key, this.size = 44});
  final Category? category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = category?.color ?? Theme.of(context).colorScheme.outline;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Icon(category?.icon ?? Icons.category_rounded,
          color: color, size: size * 0.52),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });
  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 52, color: theme.colorScheme.primary),
          const SizedBox(height: 16),
          Text(title,
              textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// A budget bar that says in words, not just colour, when it is over.
class BudgetBar extends StatelessWidget {
  const BudgetBar({
    super.key,
    required this.spent,
    required this.budget,
    required this.currency,
  });
  final int spent;
  final int budget;
  final Currency currency;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final left = budget - spent;
    final over = left < 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: (spent / budget).clamp(0.0, 1.0),
            minHeight: 10,
            color: over ? scheme.error : scheme.primary,
            backgroundColor: scheme.surfaceContainerHighest,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          over
              ? '${currency.format(-left)} over your ${currency.format(budget)} budget'
              : '${currency.format(left)} left of ${currency.format(budget)}',
          style: TextStyle(
            color: over ? scheme.error : scheme.onSurfaceVariant,
            fontWeight: over ? FontWeight.w600 : null,
          ),
        ),
      ],
    );
  }
}

/// A transaction row: tap to edit, swipe to delete with undo.
class TxTile extends ConsumerWidget {
  const TxTile(this.tx, {super.key});
  final Tx tx;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    // The row is gone once deleted, so undo can't rely on its ref.
    final notifier = ref.read(transactionsProvider.notifier);
    final deleted = await guard(context, () => notifier.delete(tx));
    if (!deleted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Deleted ${tx.title}'),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => guardWith(messenger, () => notifier.save(tx)),
        ),
      ));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final category = ref.watch(categoryMapProvider)[tx.categoryId];
    final currency = ref.watch(settingsProvider).currency;
    final scheme = Theme.of(context).colorScheme;
    final income = tx.type == TxType.income;
    final name = category?.name ?? 'Unknown';
    final subtitle = [if (tx.title != name) name, if (tx.note.isNotEmpty) tx.note];
    return Dismissible(
      key: ValueKey(tx.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => _delete(context, ref),
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: 24),
        color: scheme.errorContainer,
        child: Icon(Icons.delete_rounded, color: scheme.onErrorContainer),
      ),
      child: ListTile(
        onTap: () => showTransactionForm(context, existing: tx),
        leading: CategoryAvatar(category),
        title: Text(tx.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: subtitle.isEmpty
            ? null
            : Text(subtitle.join(' · '),
                maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: Text(
          '${income ? '+' : '-'}${currency.format(tx.amountMinor)}',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: income ? incomeColor(context) : scheme.onSurface,
          ),
        ),
      ),
    );
  }
}
