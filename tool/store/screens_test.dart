// Renders the app's real screens, with made-up data, for the Play listing:
//   flutter test tool/store/screens_test.dart
// then: node tool/store/compose.mjs <output folder>
import 'dart:io';
import 'dart:ui' as ui;

import 'package:expensetracker/backup/session.dart';
import 'package:expensetracker/data/database.dart';
import 'package:expensetracker/models/models.dart';
import 'package:expensetracker/screens/backup.dart';
import 'package:expensetracker/screens/shell.dart';
import 'package:expensetracker/state.dart';
import 'package:expensetracker/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _out = 'build/store/raw';

/// Days ago, title, category, rupees.
const _recent = [
  (0, 'Lunch with Sana', 'Food', 1450),
  (0, 'Ride to office', 'Transport', 620),
  (1, 'Weekly groceries', 'Groceries', 7850),
  (1, 'Movie night', 'Fun', 2400),
  (2, 'Electricity bill', 'Bills', 9300),
  (3, 'Pharmacy', 'Health', 1780),
  (4, 'Winter jacket', 'Shopping', 8900),
  (5, 'Fuel', 'Transport', 5500),
  (7, 'Family dinner', 'Food', 6200),
  (9, 'Groceries', 'Groceries', 8120),
  (12, 'Internet', 'Bills', 3500),
  (14, 'Coffee beans', 'Food', 2350),
  (17, 'Fuel', 'Transport', 5200),
  (20, 'Vegetables and fruit', 'Groceries', 3940),
];

Future<void> _seed(AppDatabase db) async {
  final ids = {for (final c in await db.categories()) c.name: c.id!};
  final now = DateTime.now();
  var n = 0;
  Future<void> add(DateTime date, String title, String category, int rupees) =>
      db.saveTransaction(Tx(
        id: 'sample-${n++}',
        title: title,
        amountMinor: rupees * 100,
        date: date,
        categoryId: ids[category]!,
        type: category == 'Salary' || category == 'Gift'
            ? TxType.income
            : TxType.expense,
      ));
  for (final (days, title, category, rupees) in _recent.reversed) {
    await add(DateTime(now.year, now.month, now.day - days, 12), title,
        category, rupees);
  }
  await add(DateTime(now.year, now.month, 1, 9), 'Salary', 'Salary', 145000);
  const totals = [71200, 78400, 69800, 83600, 74900];
  for (final (i, total) in totals.indexed) {
    final month = DateTime(now.year, now.month - 5 + i, 6);
    await add(month, 'Groceries', 'Groceries', total * 6 ~/ 10);
    await add(month, 'Bills', 'Bills', total - total * 6 ~/ 10);
  }
  const budgets = {
    'Food': 12000,
    'Groceries': 25000,
    'Transport': 14000,
    'Bills': 15000,
    'Shopping': 8000,
  };
  for (final c in await db.categories()) {
    final budget = budgets[c.name];
    if (budget == null) continue;
    await db.saveCategory(Category(
      id: c.id,
      name: c.name,
      iconKey: c.iconKey,
      colorValue: c.colorValue,
      type: c.type,
      budgetMinor: budget * 100,
    ));
  }
}

Future<void> _loadFonts() async {
  final flutter = Platform.environment['FLUTTER_ROOT']!;
  final dir = '$flutter/bin/cache/artifacts/material_fonts';
  Future<ByteData> file(String name) async =>
      ByteData.sublistView(await File('$dir/$name').readAsBytes());
  final roboto = FontLoader('Roboto');
  for (final w in ['regular', 'medium', 'bold', 'black']) {
    roboto.addFont(file('roboto-$w.ttf'));
  }
  await roboto.load();
  await (FontLoader('MaterialIcons')
        ..addFont(file('materialicons-regular.otf')))
      .load();
}

/// The app's theme. Tests draw text that names no font as boxes, so name it.
ThemeData _theme(Brightness brightness) {
  final theme = buildTheme(brightness);
  return theme.copyWith(
    appBarTheme: theme.appBarTheme.copyWith(
        titleTextStyle:
            theme.appBarTheme.titleTextStyle!.copyWith(fontFamily: 'Roboto')),
    filledButtonTheme: FilledButtonThemeData(
        style: theme.filledButtonTheme.style!.copyWith(
            textStyle: const WidgetStatePropertyAll(TextStyle(
                fontFamily: 'Roboto',
                fontSize: 16,
                fontWeight: FontWeight.w600)))),
  );
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await _loadFonts();
    Directory(_out).createSync(recursive: true);
  });

  Future<void> shot(WidgetTester tester, String name) async {
    await tester.pumpAndSettle();
    final view = tester.binding.renderViews.first;
    await tester.runAsync(() async {
      // ignore: invalid_use_of_protected_member
      final image = await (view.layer! as OffsetLayer)
          .toImage(Offset.zero & tester.view.physicalSize);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$_out/$name.png').writeAsBytes(png!.buffer.asUint8List());
    });
  }

  Future<void> screens(WidgetTester tester, String prefix, Size size,
      double ratio, double statusBar) async {
    debugDisableShadows = false;
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = ratio
      ..padding = FakeViewPadding(top: statusBar * ratio)
      ..viewPadding = FakeViewPadding(top: statusBar * ratio);
    addTearDown(tester.view.reset);
    final sessionFile =
        File('${Directory.systemTemp.path}/expensemate-store-$prefix.json');
    addTearDown(() {
      if (sessionFile.existsSync()) sessionFile.deleteSync();
    });
    late final AppDatabase db;

    Future<void> launch({String theme = 'light', Widget? screen}) async {
      SharedPreferences.setMockInitialValues({
        'onboarded': true,
        'backup_invite_never': true,
        'theme': theme,
        'monthly_budget': 9000000,
      });
      final data = (await tester.runAsync(() async => AppData(
          db,
          await SharedPreferences.getInstance(),
          await db.transactions(),
          await db.categories(),
          sessionFile.path)))!;
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [appDataProvider.overrideWithValue(data)],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: _theme(theme == 'dark' ? Brightness.dark : Brightness.light),
          home: screen ?? const Shell(),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> tab(String name) async {
      await tester.tap(find.descendant(
          of: find.byType(NavigationBar), matching: find.text(name)));
      await tester.pumpAndSettle();
    }

    await tester.runAsync(() async {
      db = await AppDatabase.open(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
          singleInstance: false);
      await _seed(db);
    });

    await launch();
    await shot(tester, '$prefix-home');
    await tab('Activity');
    await shot(tester, '$prefix-activity');
    await tab('Insights');
    await shot(tester, '$prefix-insights');
    await tab('Home');
    await tester.tap(find.text('Monthly budget'));
    await shot(tester, '$prefix-budgets');
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '1450');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Food'));
    await tester.enterText(find.byType(TextField).at(1), 'Lunch with Sana');
    FocusManager.instance.primaryFocus?.unfocus();
    await shot(tester, '$prefix-add');

    await launch(theme: 'dark');
    await shot(tester, '$prefix-dark');

    final now = DateTime.now();
    SessionStore(sessionFile.path).write(Session(
      token: 'sample',
      email: 'you@example.com',
      device: 'sample',
      baseRev: 1,
      backedUpId: 'sample',
      backedUpAt: DateTime(now.year, now.month, now.day - 1, 21, 4),
    ));
    await launch(screen: const BackupScreen());
    await shot(tester, '$prefix-backup');

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(db.close);
    debugDisableShadows = true;
  }

  testWidgets('phone',
      (t) => screens(t, 'phone', const Size(1080, 2280), 3, 32));
  testWidgets('7-inch tablet',
      (t) => screens(t, 'tablet7', const Size(1200, 1800), 2, 24));
  testWidgets('10-inch tablet',
      (t) => screens(t, 'tablet10', const Size(1600, 2240), 2, 24));
}
