import 'package:expensetracker/screens/onboarding.dart';
import 'package:expensetracker/screens/shell.dart';
import 'package:expensetracker/state.dart';
import 'package:expensetracker/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await start();
}

Future<void> start() async {
  try {
    final data = await AppData.load();
    runApp(ProviderScope(
      overrides: [appDataProvider.overrideWithValue(data)],
      child: const ExpenseMateApp(),
    ));
  } catch (error, stack) {
    FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack));
    runApp(const StartupErrorApp());
  }
}

class ExpenseMateApp extends ConsumerWidget {
  const ExpenseMateApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    return MaterialApp(
      title: 'ExpenseMate',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: settings.themeMode,
      // Keeps the clock and battery readable on screens without an app bar.
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: (Theme.of(context).brightness == Brightness.dark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark)
            .copyWith(statusBarColor: Colors.transparent),
        child: child!,
      ),
      home: settings.onboarded ? const Shell() : const OnboardingScreen(),
    );
  }
}

/// Shown when saved data can't be opened. It never resets the data.
class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        home: const Scaffold(
          body: SafeArea(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.error_outline_rounded, size: 48),
                  SizedBox(height: 16),
                  Text(
                    "ExpenseMate couldn't open your saved data. Nothing has "
                    'been deleted. Check that your phone has free storage, '
                    'then try again.',
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: 24),
                  FilledButton(onPressed: start, child: Text('Try again')),
                ],
              ),
            ),
          ),
        ),
      );
}
