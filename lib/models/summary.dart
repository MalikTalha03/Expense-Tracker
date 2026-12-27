import 'package:expensetracker/models/models.dart';

DateTime monthOf(DateTime date) => DateTime(date.year, date.month);
DateTime addMonths(DateTime month, int count) =>
    DateTime(month.year, month.month + count);

/// Totals for one calendar month.
class MonthSummary {
  MonthSummary._(this.month, this.income, this.expense, this.byCategory);

  factory MonthSummary.of(DateTime month, Iterable<Tx> all) {
    var income = 0;
    var expense = 0;
    final byCategory = <int, int>{};
    for (final tx in all) {
      if (monthOf(tx.date) != monthOf(month)) continue;
      if (tx.type == TxType.income) {
        income += tx.amountMinor;
      } else {
        expense += tx.amountMinor;
        byCategory.update(tx.categoryId, (v) => v + tx.amountMinor,
            ifAbsent: () => tx.amountMinor);
      }
    }
    return MonthSummary._(monthOf(month), income, expense, byCategory);
  }

  final DateTime month;
  final int income;
  final int expense;

  /// Expense totals by category id.
  final Map<int, int> byCategory;

  int get balance => income - expense;

  List<MapEntry<int, int>> get topCategories =>
      byCategory.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
}

/// What to show in the transaction list.
class TxFilter {
  const TxFilter({this.query = '', this.type, this.categoryId, this.from, this.to});

  final String query;
  final TxType? type;
  final int? categoryId;

  /// Inclusive days.
  final DateTime? from;
  final DateTime? to;

  bool matches(Tx tx, String categoryName) {
    if (type != null && tx.type != type) return false;
    if (categoryId != null && tx.categoryId != categoryId) return false;
    if (from != null && tx.day.isBefore(from!)) return false;
    if (to != null && tx.day.isAfter(to!)) return false;
    final q = query.trim().toLowerCase();
    return q.isEmpty ||
        tx.title.toLowerCase().contains(q) ||
        tx.note.toLowerCase().contains(q) ||
        categoryName.toLowerCase().contains(q);
  }
}

/// Groups transactions by day, keeping their order.
Map<DateTime, List<Tx>> groupByDay(Iterable<Tx> txs) {
  final groups = <DateTime, List<Tx>>{};
  for (final tx in txs) {
    groups.putIfAbsent(tx.day, () => []).add(tx);
  }
  return groups;
}
