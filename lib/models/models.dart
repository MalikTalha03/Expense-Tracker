import 'package:flutter/material.dart';

enum TxType { expense, income }

/// Icons a category can use, keyed by a stable name saved in the database.
/// Never rename a key: existing rows refer to it.
const categoryIcons = <String, IconData>{
  'food': Icons.restaurant_rounded,
  'groceries': Icons.shopping_basket_rounded,
  'transport': Icons.directions_car_rounded,
  'travel': Icons.flight_takeoff_rounded,
  'home': Icons.home_rounded,
  'bills': Icons.receipt_long_rounded,
  'shopping': Icons.shopping_bag_rounded,
  'health': Icons.favorite_rounded,
  'fun': Icons.movie_rounded,
  'education': Icons.school_rounded,
  'work': Icons.work_rounded,
  'salary': Icons.payments_rounded,
  'gift': Icons.card_giftcard_rounded,
  'savings': Icons.savings_rounded,
  'phone': Icons.smartphone_rounded,
  'pets': Icons.pets_rounded,
  'fitness': Icons.fitness_center_rounded,
  'coffee': Icons.local_cafe_rounded,
  'family': Icons.family_restroom_rounded,
  'other': Icons.category_rounded,
};

const categoryColors = <int>[
  0xFFEF6C57,
  0xFFF2A541,
  0xFF4CAF7A,
  0xFF2A9D8F,
  0xFF3D8BD4,
  0xFF6C6BD1,
  0xFFA65FC1,
  0xFFD85A8A,
  0xFF8D6E63,
  0xFF6B7C8C,
];

@immutable
class Category {
  const Category({
    this.id,
    required this.name,
    required this.iconKey,
    required this.colorValue,
    required this.type,
    this.budgetMinor,
    this.archived = false,
  });

  final int? id;
  final String name;
  final String iconKey;
  final int colorValue;
  final TxType type;

  /// Monthly budget in minor units, or null when none is set.
  final int? budgetMinor;

  /// Archived categories stay on old transactions but can't be picked.
  final bool archived;

  IconData get icon => categoryIcons[iconKey] ?? Icons.category_rounded;
  Color get color => Color(colorValue);

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'icon': iconKey,
        'color': colorValue,
        'type': type.name,
        'budget_minor': budgetMinor,
        'archived': archived ? 1 : 0,
      };

  factory Category.fromMap(Map<String, Object?> map) => Category(
        id: map['id'] as int,
        name: map['name'] as String,
        iconKey: map['icon'] as String,
        colorValue: map['color'] as int,
        type: TxType.values.byName(map['type'] as String),
        budgetMinor: map['budget_minor'] as int?,
        archived: map['archived'] == 1,
      );
}

@immutable
class Tx {
  const Tx({
    required this.id,
    required this.title,
    required this.amountMinor,
    required this.date,
    required this.categoryId,
    required this.type,
    this.note = '',
  });

  final String id;
  final String title;

  /// Always positive; [type] says which way the money went.
  final int amountMinor;
  final DateTime date;
  final int categoryId;
  final TxType type;
  final String note;

  int get signedMinor => type == TxType.income ? amountMinor : -amountMinor;
  DateTime get day => DateTime(date.year, date.month, date.day);

  Map<String, Object?> toMap() => {
        'id': id,
        'title': title,
        'amount_minor': amountMinor,
        'date': date.millisecondsSinceEpoch,
        'category_id': categoryId,
        'type': type.name,
        'note': note,
      };

  factory Tx.fromMap(Map<String, Object?> map) => Tx(
        id: map['id'] as String,
        title: map['title'] as String,
        amountMinor: map['amount_minor'] as int,
        date: DateTime.fromMillisecondsSinceEpoch(map['date'] as int),
        categoryId: map['category_id'] as int,
        type: TxType.values.byName(map['type'] as String),
        note: map['note'] as String,
      );
}
