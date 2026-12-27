import 'package:expensetracker/data/database.dart';
import 'package:expensetracker/models/models.dart';
import 'package:expensetracker/models/money.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Everything read from disk before the first frame, so that screens never
/// need loading states.
class AppData {
  const AppData(this.db, this.prefs, this.transactions, this.categories,
      this.sessionPath);

  final AppDatabase db;
  final SharedPreferences prefs;
  final List<Tx> transactions;
  final List<Category> categories;
  final String sessionPath;

  static Future<AppData> load() async {
    final db = await AppDatabase.open();
    return AppData(
      db,
      await SharedPreferences.getInstance(),
      await db.transactions(),
      await db.categories(),
      await AppDatabase.sessionPath(),
    );
  }
}

/// Overridden in main() with the loaded data.
final appDataProvider =
    Provider<AppData>((ref) => throw UnimplementedError('AppData not loaded'));

class TransactionsNotifier extends Notifier<List<Tx>> {
  AppDatabase get _db => ref.read(appDataProvider).db;

  @override
  List<Tx> build() => ref.read(appDataProvider).transactions;

  Future<void> reload() async => state = await _db.transactions();

  Future<void> save(Tx tx) async {
    await _db.saveTransaction(tx);
    await reload();
  }

  /// Leaves the list at once, as a swiped-away row must, and comes back if
  /// the database refuses.
  Future<void> delete(Tx tx) async {
    final before = state;
    state = [
      for (final t in state)
        if (t.id != tx.id) t
    ];
    try {
      await _db.deleteTransaction(tx.id);
    } catch (_) {
      state = before;
      rethrow;
    }
  }
}

final transactionsProvider =
    NotifierProvider<TransactionsNotifier, List<Tx>>(TransactionsNotifier.new);

class CategoriesNotifier extends Notifier<List<Category>> {
  AppDatabase get _db => ref.read(appDataProvider).db;

  @override
  List<Category> build() => ref.read(appDataProvider).categories;

  Future<void> reload() async => state = await _db.categories();

  Future<void> save(Category category) async {
    await _db.saveCategory(category);
    await reload();
  }

  /// Returns true when deleted, false when archived because it is in use.
  Future<bool> remove(Category category) async {
    final deleted = await _db.removeCategory(category.id!);
    await reload();
    return deleted;
  }
}

/// All categories, archived ones included.
final categoriesProvider =
    NotifierProvider<CategoriesNotifier, List<Category>>(CategoriesNotifier.new);

final categoryMapProvider = Provider<Map<int, Category>>(
    (ref) => {for (final c in ref.watch(categoriesProvider)) c.id!: c});

@immutable
class Settings {
  const Settings({
    required this.currency,
    required this.themeMode,
    required this.monthlyBudget,
    required this.onboarded,
  });

  final Currency currency;
  final ThemeMode themeMode;

  /// Overall monthly budget in minor units, or null when none is set.
  final int? monthlyBudget;
  final bool onboarded;
}

class SettingsNotifier extends Notifier<Settings> {
  SharedPreferences get _prefs => ref.read(appDataProvider).prefs;

  @override
  Settings build() => _read();

  Settings _read() => Settings(
        currency: Currency.byCode(_prefs.getString('currency')),
        themeMode: ThemeMode.values.asNameMap()[_prefs.getString('theme')] ??
            ThemeMode.system,
        monthlyBudget: _prefs.getInt('monthly_budget'),
        onboarded: _prefs.getBool('onboarded') ?? false,
      );

  Future<void> setCurrency(Currency currency) async {
    await _prefs.setString('currency', currency.code);
    state = _read();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await _prefs.setString('theme', mode.name);
    state = _read();
  }

  Future<void> setMonthlyBudget(int? minor) async {
    if (minor == null) {
      await _prefs.remove('monthly_budget');
    } else {
      await _prefs.setInt('monthly_budget', minor);
    }
    state = _read();
  }

  static const _askAgainAfter = Duration(days: 7);

  /// Whether to invite the user to turn on backup. A date further away than
  /// we ever set means the clock was changed, so it is ignored.
  bool shouldInvite(DateTime now) {
    if (_prefs.getBool('backup_invite_never') ?? false) return false;
    final at = _prefs.getInt('backup_invite_after');
    if (at == null) return true;
    final wait = DateTime.fromMillisecondsSinceEpoch(at).difference(now);
    return wait <= Duration.zero || wait > _askAgainAfter;
  }

  Future<void> postponeInvite(DateTime now) => _prefs.setInt(
      'backup_invite_after', now.add(_askAgainAfter).millisecondsSinceEpoch);

  Future<void> stopInvites() => _prefs.setBool('backup_invite_never', true);

  Future<void> finishOnboarding() async {
    await _prefs.setBool('onboarded', true);
    state = _read();
  }
}

final settingsProvider =
    NotifierProvider<SettingsNotifier, Settings>(SettingsNotifier.new);
