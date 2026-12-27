import 'dart:io';

import 'package:expensetracker/data/database.dart';
import 'package:expensetracker/models/models.dart';
import 'package:expensetracker/models/money.dart';
import 'package:expensetracker/models/summary.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Tx tx(String id, int amount, DateTime date,
        {int category = 1, TxType type = TxType.expense, String title = 'Lunch'}) =>
    Tx(
        id: id,
        title: title,
        amountMinor: amount,
        date: date,
        categoryId: category,
        type: type);

void main() {
  group('Currency', () {
    final usd = Currency.byCode('USD');

    test('parses to exact minor units', () {
      expect(usd.parse('19.99'), 1999);
      expect(usd.parse('1,250.5'), 125050);
      expect(usd.parse('.5'), 50);
    });

    test('rejects bad amounts', () {
      for (final bad in ['', '.', '0', '-5', 'abc', '1.999', '1e5']) {
        expect(usd.parse(bad), isNull, reason: bad);
      }
    });

    test('formats', () {
      expect(usd.format(125050), '\$1,250.50');
      expect(usd.format(-50000), '-\$500');
      expect(Currency.byCode('PKR').format(100000), 'Rs 1,000');
      expect(usd.toInput(1999), '19.99');
    });
  });

  test('month summary ignores other months and splits income', () {
    final s = MonthSummary.of(DateTime(2026, 12), [
      tx('a', 1000, DateTime(2026, 12, 1)),
      tx('b', 500, DateTime(2026, 12, 31, 23, 59), category: 2),
      tx('c', 9000, DateTime(2026, 12, 5), type: TxType.income),
      tx('d', 7777, DateTime(2026, 11, 30)),
    ]);
    expect((s.income, s.expense, s.balance), (9000, 1500, 7500));
    expect(s.topCategories.first.key, 1);
    expect(addMonths(DateTime(2026, 12), 1), DateTime(2027, 1));
  });

  test('filter matches text, category and inclusive dates', () {
    final t = tx('a', 100, DateTime(2026, 12, 5, 18));
    expect(const TxFilter(query: 'LUN').matches(t, 'Food'), isTrue);
    expect(const TxFilter(query: 'food').matches(t, 'Food'), isTrue);
    expect(const TxFilter(type: TxType.income).matches(t, 'Food'), isFalse);
    final day = DateTime(2026, 12, 5);
    expect(TxFilter(from: day, to: day).matches(t, 'Food'), isTrue);
  });

  group('AppDatabase', () {
    late Directory dir;
    late String path;
    setUpAll(sqfliteFfiInit);
    setUp(() {
      dir = Directory.systemTemp.createTempSync('expensemate_test');
      path = '${dir.path}/test.db';
    });
    tearDown(() => dir.deleteSync(recursive: true));

    Future<AppDatabase> open() =>
        AppDatabase.open(factory: databaseFactoryFfi, path: path);

    test('transactions survive a restart, and edits do not duplicate', () async {
      var db = await open();
      await db.saveTransaction(tx('a', 100, DateTime(2026, 12, 1)));
      await db.saveTransaction(tx('a', 250, DateTime(2026, 12, 1)));
      await db.close();
      db = await open();
      final all = await db.transactions();
      expect(all.single.amountMinor, 250);
      await db.deleteTransaction('a');
      expect(await db.transactions(), isEmpty);
      await db.close();
    });

    test('used categories are archived, unused ones deleted', () async {
      final db = await open();
      await db.saveTransaction(tx('a', 100, DateTime(2026, 12, 1)));
      expect(await db.removeCategory(1), isFalse);
      expect(await db.removeCategory(2), isTrue);
      final left = await db.categories();
      expect(left.firstWhere((c) => c.id == 1).archived, isTrue);
      expect(left.any((c) => c.id == 2), isFalse);
      expect(await db.transactions(), hasLength(1));
      await db.close();
    });
  });
}
