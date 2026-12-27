import 'package:expensetracker/screens/settings.dart';
import 'package:expensetracker/state.dart';
import 'package:expensetracker/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One screen on purpose: people want to log an expense, not swipe a tour.
class OnboardingScreen extends ConsumerWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final currency = ref.watch(settingsProvider).currency;
    final notifier = ref.read(settingsProvider.notifier);

    Widget point(IconData icon, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Icon(icon, color: scheme.primary),
              const SizedBox(width: 16),
              Expanded(child: Text(text, style: theme.textTheme.bodyLarge)),
            ],
          ),
        );

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(28, 56, 28, 16),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Icon(Icons.account_balance_wallet_rounded,
                          size: 48, color: scheme.onPrimaryContainer),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text('Know where your money goes',
                      style: theme.textTheme.headlineMedium
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 20),
                  point(Icons.bolt_rounded, 'Add an expense in seconds'),
                  point(Icons.savings_rounded,
                      'Set budgets and see what is left'),
                  point(Icons.lock_rounded,
                      'Private: nothing is uploaded unless you turn on backup'),
                  const SizedBox(height: 24),
                  Card(
                    child: ListTile(
                      title: const Text('Your currency'),
                      subtitle: Text('${currency.name} (${currency.symbol})'),
                      trailing: const Text('Change'),
                      onTap: () async {
                        final picked = await pickCurrency(context, currency);
                        if (picked == null || !context.mounted) return;
                        await guard(context, () => notifier.setCurrency(picked));
                      },
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 8, 28, 20),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => guard(context, notifier.finishOnboarding),
                  child: const Text('Get started'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
