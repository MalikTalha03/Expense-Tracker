import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:expensetracker/backup/errors.dart';
import 'package:expensetracker/models/models.dart';
import 'package:expensetracker/models/money.dart';

/// Everything worth backing up. The same data always encodes to the same
/// text, so [id] tells whether anything changed.
class Snapshot {
  Snapshot({
    required this.currency,
    required this.monthlyBudget,
    required this.categories,
    required this.transactions,
  });

  /// Raise this when older app versions could no longer read the result.
  static const format = 1;

  final String currency;
  final int? monthlyBudget;
  final List<Category> categories;
  final List<Tx> transactions;

  late final String _text = jsonEncode({
    'format': format,
    'currency': currency,
    'monthlyBudget': monthlyBudget,
    'categories': [for (final c in categories) c.toMap()],
    'transactions': [for (final t in transactions) t.toMap()],
  });

  late final String id = sha256.convert(utf8.encode(_text)).toString();

  /// Compressed text, ready to upload.
  String pack() => base64Encode(gzip.encode(utf8.encode(_text)));

  /// Checks everything before returning, so that a bad backup is refused
  /// before it can touch the database.
  static Snapshot unpack(String data) {
    try {
      final json = jsonDecode(utf8.decode(gzip.decode(base64Decode(data)))) as Map;
      if ((json['format'] as int) > format) throw BackupError.newerVersion;
      final categories = [
        for (final c in json['categories'] as List)
          Category.fromMap((c as Map).cast<String, Object?>())
      ];
      final transactions = [
        for (final t in json['transactions'] as List)
          Tx.fromMap((t as Map).cast<String, Object?>())
      ];
      final currency = json['currency'] as String;
      final snapshot = Snapshot(
        currency: currency,
        monthlyBudget: json['monthlyBudget'] as int?,
        categories: categories,
        transactions: transactions,
      );
      if (!snapshot.isConsistent ||
          !Currency.all.any((c) => c.code == currency)) {
        throw BackupError.damaged;
      }
      return snapshot;
    } on BackupError {
      rethrow;
    } catch (_) {
      throw BackupError.damaged;
    }
  }

  bool get isConsistent {
    final ids = {for (final c in categories) c.id};
    return ids.length == categories.length &&
        {for (final t in transactions) t.id}.length == transactions.length &&
        transactions.every((t) => t.amountMinor > 0 && ids.contains(t.categoryId));
  }
}
