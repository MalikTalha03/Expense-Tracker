import 'dart:io';

import 'package:expensetracker/data/database.dart';
import 'package:expensetracker/main.dart';
import 'package:expensetracker/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late AppDatabase db;
  setUpAll(sqfliteFfiInit);
  setUp(() async {
    db = await AppDatabase.open(
        factory: databaseFactoryFfi, path: inMemoryDatabasePath);
  });
  tearDown(() => db.close());

  /// Lets real database work finish while animations stay on the test clock.
  Future<void> settleDatabase(WidgetTester tester) async {
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tapAndSave(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await settleDatabase(tester);
    await tester.pumpAndSettle();
  }

  Future<void> launch(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final data = (await tester.runAsync(() async => AppData(
        db,
        await SharedPreferences.getInstance(),
        await db.transactions(),
        await db.categories(),
        '${Directory.systemTemp.path}/expensemate-no-session.json')))!;
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [appDataProvider.overrideWithValue(data)],
      child: const ExpenseMateApp(),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('onboard, validate, add, relaunch, delete and undo',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await launch(tester);
    await tapAndSave(tester, find.text('Get started'));
    expect(find.text('Nothing here yet'), findsOneWidget);

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter an amount'), findsOneWidget);
    expect(find.text('Pick a category'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '1250.50');
    await tester.tap(find.text('Food'));
    await tester.pumpAndSettle();
    await tapAndSave(tester, find.text('Save'));
    expect(find.text('-Rs 1,250.50'), findsNWidgets(2)); // balance and row

    // A new launch reads it back from the database and skips onboarding.
    await launch(tester);
    expect(find.text('Food'), findsOneWidget);

    await tester.drag(find.text('Food'), const Offset(-600, 0));
    await settleDatabase(tester);
    expect(find.text('Nothing here yet'), findsOneWidget);
    await tapAndSave(tester, find.text('Undo'));
    expect(find.text('Food'), findsOneWidget);
  });

  testWidgets('every tab lays out with large text in dark mode',
      (tester) async {
    SharedPreferences.setMockInitialValues(
        {'onboarded': true, 'theme': 'dark', 'monthly_budget': 5000000});
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await launch(tester);
    for (final tab in ['Activity', 'Insights', 'Settings', 'Home']) {
      await tester.tap(find.descendant(
          of: find.byType(NavigationBar), matching: find.text(tab)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
  });
}
