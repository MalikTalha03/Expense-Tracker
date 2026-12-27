import 'package:expensetracker/backup/snapshot.dart';
import 'package:expensetracker/models/models.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Schema changes, in order. The database version is the list length, so to
/// change the schema you append a step. Never edit one that has shipped.
final List<Future<void> Function(DatabaseExecutor db)> _migrations = [
  _v1Initial,
];

Future<void> _v1Initial(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE categories (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      icon TEXT NOT NULL,
      color INTEGER NOT NULL,
      type TEXT NOT NULL CHECK (type IN ('expense', 'income')),
      budget_minor INTEGER,
      archived INTEGER NOT NULL DEFAULT 0
    )''');
  await db.execute('''
    CREATE TABLE transactions (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
      date INTEGER NOT NULL,
      category_id INTEGER NOT NULL REFERENCES categories (id),
      type TEXT NOT NULL CHECK (type IN ('expense', 'income')),
      note TEXT NOT NULL DEFAULT ''
    )''');
  await db.execute('CREATE INDEX idx_tx_date ON transactions (date)');
  await db.execute('CREATE INDEX idx_tx_category ON transactions (category_id)');
  for (final category in _defaultCategories) {
    await db.insert('categories', category.toMap());
  }
}

const _defaultCategories = [
  Category(name: 'Food', iconKey: 'food', colorValue: 0xFFEF6C57, type: TxType.expense),
  Category(name: 'Groceries', iconKey: 'groceries', colorValue: 0xFF4CAF7A, type: TxType.expense),
  Category(name: 'Transport', iconKey: 'transport', colorValue: 0xFF3D8BD4, type: TxType.expense),
  Category(name: 'Bills', iconKey: 'bills', colorValue: 0xFFF2A541, type: TxType.expense),
  Category(name: 'Shopping', iconKey: 'shopping', colorValue: 0xFFD85A8A, type: TxType.expense),
  Category(name: 'Health', iconKey: 'health', colorValue: 0xFF2A9D8F, type: TxType.expense),
  Category(name: 'Fun', iconKey: 'fun', colorValue: 0xFFA65FC1, type: TxType.expense),
  Category(name: 'Other', iconKey: 'other', colorValue: 0xFF6B7C8C, type: TxType.expense),
  Category(name: 'Salary', iconKey: 'salary', colorValue: 0xFF4CAF7A, type: TxType.income),
  Category(name: 'Gift', iconKey: 'gift', colorValue: 0xFFD85A8A, type: TxType.income),
  Category(name: 'Other income', iconKey: 'savings', colorValue: 0xFF2A9D8F, type: TxType.income),
];

class AppDatabase {
  AppDatabase._(this._db);
  final Database _db;

  static Future<String> _dbPath(DatabaseFactory f) async =>
      p.join(await f.getDatabasesPath(), 'expensemate.db');

  /// Beside the database; res/xml names this file, so keep them in step.
  static Future<String> sessionPath() async =>
      p.join(await databaseFactory.getDatabasesPath(), 'backup_session.json');

  /// A separate connection for the background job.
  static Future<AppDatabase> openReadOnly() async => AppDatabase._(
      await openReadOnlyDatabase(await _dbPath(databaseFactory),
          singleInstance: false));

  static Future<AppDatabase> open({
    DatabaseFactory? factory,
    String? path,
    bool singleInstance = true,
  }) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? await _dbPath(f);
    final db = await f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: _migrations.length,
        singleInstance: singleInstance,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) => _migrate(db, 0, version),
        onUpgrade: _migrate,
      ),
    );
    return AppDatabase._(db);
  }

  static Future<void> _migrate(Database db, int from, int to) async {
    for (var version = from; version < to; version++) {
      await _migrations[version](db);
    }
  }

  Future<void> close() => _db.close();

  Future<List<Tx>> transactions() async {
    final rows =
        await _db.query('transactions', orderBy: 'date DESC, rowid DESC');
    return rows.map(Tx.fromMap).toList();
  }

  Future<void> saveTransaction(Tx tx) async {
    // Update first: REPLACE would change the rowid and so reorder the day.
    final changed = await _db.update('transactions', tx.toMap(),
        where: 'id = ?', whereArgs: [tx.id]);
    if (changed == 0) await _db.insert('transactions', tx.toMap());
  }

  Future<void> deleteTransaction(String id) =>
      _db.delete('transactions', where: 'id = ?', whereArgs: [id]);

  Future<List<Category>> categories() async {
    final rows = await _db.query('categories', orderBy: 'id');
    return rows.map(Category.fromMap).toList();
  }

  Future<void> saveCategory(Category category) async {
    if (category.id == null) {
      await _db.insert('categories', category.toMap());
    } else {
      await _db.update('categories', category.toMap(),
          where: 'id = ?', whereArgs: [category.id]);
    }
  }

  /// Swaps everything for [snapshot]. All or nothing.
  Future<void> replaceAll(Snapshot snapshot) => _db.transaction((txn) async {
        await txn.delete('transactions');
        await txn.delete('categories');
        final batch = txn.batch();
        for (final c in snapshot.categories) {
          batch.insert('categories', c.toMap());
        }
        // Oldest first, so that rowids keep the order within a day.
        for (final t in snapshot.transactions.reversed) {
          batch.insert('transactions', t.toMap());
        }
        await batch.commit(noResult: true);
      });

  /// Adds the transactions this phone doesn't have. Category IDs differ
  /// between phones, so categories are matched by type and name.
  Future<void> merge(Snapshot snapshot) => _db.transaction((txn) async {
        String key(Category c) => '${c.type.name} ${c.name.trim().toLowerCase()}';
        final ids = {
          for (final row in await txn.query('categories', orderBy: 'archived DESC'))
            key(Category.fromMap(row)): row['id'] as int
        };
        final localId = <int, int>{};
        for (final c in snapshot.categories) {
          localId[c.id!] = ids[key(c)] ??=
              await txn.insert('categories', c.toMap()..remove('id'));
        }
        final batch = txn.batch();
        for (final t in snapshot.transactions.reversed) {
          batch.insert(
              'transactions', {...t.toMap(), 'category_id': localId[t.categoryId]},
              conflictAlgorithm: ConflictAlgorithm.ignore);
        }
        await batch.commit(noResult: true);
      });

  /// Deletes an unused category, or archives it when transactions use it so
  /// that history is never lost. Returns true if it was fully deleted.
  Future<bool> removeCategory(int id) => _db.transaction((txn) async {
        final used = await txn.query('transactions',
            columns: ['id'],
            where: 'category_id = ?',
            whereArgs: [id],
            limit: 1);
        if (used.isEmpty) {
          await txn.delete('categories', where: 'id = ?', whereArgs: [id]);
          return true;
        }
        await txn.update('categories', {'archived': 1, 'budget_minor': null},
            where: 'id = ?', whereArgs: [id]);
        return false;
      });
}
