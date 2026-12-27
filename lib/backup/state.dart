import 'package:expensetracker/backup/api.dart';
import 'package:expensetracker/backup/background.dart';
import 'package:expensetracker/backup/config.dart';
import 'package:expensetracker/backup/errors.dart';
import 'package:expensetracker/backup/service.dart';
import 'package:expensetracker/backup/session.dart';
import 'package:expensetracker/backup/snapshot.dart';
import 'package:expensetracker/models/money.dart';
import 'package:expensetracker/state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:workmanager/workmanager.dart';

typedef GoogleUser = ({String idToken, String email});

/// The parts that need a real phone, replaced in tests.
class BackupPlatform {
  const BackupPlatform();
  static Future<void>? _ready;

  /// Null when the user backs out.
  Future<GoogleUser?> signIn() async {
    try {
      await (_ready ??= GoogleSignIn.instance
          .initialize(serverClientId: googleServerClientId));
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) throw BackupError.google;
      return (idToken: idToken, email: account.email);
    } on GoogleSignInException catch (error) {
      debugPrint('Google sign-in: ${error.code} ${error.description}');
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      final description = error.description?.toLowerCase() ?? '';
      throw description.contains('no credential')
          ? BackupError.noAccount
          : BackupError.google;
    }
  }

  Future<void> signOut() async {
    await (_ready ??= GoogleSignIn.instance
        .initialize(serverClientId: googleServerClientId));
    await GoogleSignIn.instance.signOut();
  }

  Future<void> schedule() async {
    await Workmanager().initialize(backupDispatcher);
    await scheduleBackups();
  }

  Future<void> cancel() async {
    await Workmanager().initialize(backupDispatcher);
    await cancelBackups();
  }
}

final backupPlatformProvider =
    Provider<BackupPlatform>((ref) => const BackupPlatform());

final backupServiceProvider = Provider<BackupService>((ref) {
  final data = ref.read(appDataProvider);
  final client = http.Client();
  ref.onDispose(client.close);
  return BackupService(
    store: SessionStore(data.sessionPath),
    api: BackupApi(client, backupServer),
    readSnapshot: () => snapshotOf(data.db, data.prefs),
  );
});

@immutable
class BackupState {
  const BackupState(this.session, {this.busy = false});

  /// Null when signed out.
  final Session? session;
  final bool busy;

  /// What Home should warn about, if anything.
  String? warning(DateTime now) {
    final s = session;
    if (s == null) return null;
    if (s.expired) return 'Backup is off. Sign in again to turn it on.';
    if (s.needsChoice) return 'You have another backup. Choose what to keep.';
    final last = s.backedUpAt;
    if (last == null) return "Your data hasn't been backed up yet.";
    if (now.difference(last).inDays >= 3) {
      return "Your data hasn't been backed up for ${now.difference(last).inDays} days.";
    }
    return null;
  }
}

class BackupNotifier extends Notifier<BackupState> {
  BackupService get _service => ref.read(backupServiceProvider);
  BackupPlatform get _platform => ref.read(backupPlatformProvider);

  @override
  BackupState build() => BackupState(ref.watch(backupServiceProvider).store.read());

  /// One thing at a time: a second tap while busy does nothing.
  Future<T?> _run<T>(Future<T> Function() action) async {
    if (state.busy) return null;
    state = BackupState(state.session, busy: true);
    try {
      return await action();
    } finally {
      if (ref.mounted) state = BackupState(_service.store.read());
    }
  }

  /// Returns whether the user is now signed in.
  Future<bool> signIn() async =>
      await _run(() async {
        final user = await _platform.signIn();
        if (user == null) return false;
        await _service.signIn(idToken: user.idToken, email: user.email);
        await _schedule();
        // Signed in either way; a failed first backup is retried later.
        if (_service.store.read()!.active) await _quietBackUp();
        return true;
      }) ??
      false;

  Future<void> _schedule() async {
    try {
      await _platform.schedule();
    } catch (error, stack) {
      // Backups still run whenever the app is opened.
      FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack));
    }
  }

  Future<void> _quietBackUp() async {
    try {
      await _service.backUp();
    } on BackupError {
      // Shown by [BackupState.warning] if it goes on.
    }
  }

  /// On every open and return to the app: catches up on a missed backup.
  Future<void> catchUp() => _run(() async {
        if (_service.store.read() == null) return;
        await _schedule();
        if (_service.isDue) await _quietBackUp();
      });

  Future<void> backUpNow() => _run(_service.backUp);

  Future<List<BackupMeta>> list() => _service.list();

  Future<bool> hasUnsavedChanges() => _service.hasUnsavedChanges();

  Future<void> restoreNewest() => _restore(null);

  /// Replaces this phone's data with backup [rev].
  Future<void> restore(int rev) => _restore(rev);

  Future<void> _restore(int? rev) => _run(() async {
        final latest = (await _service.list()).first.rev;
        final snapshot = await _service.download(rev ?? latest);
        await ref.read(appDataProvider).db.replaceAll(snapshot);
        await _applySettings(snapshot, replace: true);
        _service.markSeen(latest);
        await _quietBackUp();
      });

  /// Adds what this phone doesn't have from the newest backup.
  Future<void> combine() => _run(() async {
        final latest = (await _service.list()).first.rev;
        final snapshot = await _service.download(latest);
        if (snapshot.currency != ref.read(settingsProvider).currency.code) {
          throw BackupError.currency;
        }
        await ref.read(appDataProvider).db.merge(snapshot);
        await _applySettings(snapshot, replace: false);
        _service.markSeen(latest);
        await _quietBackUp();
      });

  Future<void> keepPhone() => _run(() async {
        final backups = await _service.list();
        _service.markSeen(backups.isEmpty ? 0 : backups.first.rev);
        await _quietBackUp();
      });

  Future<void> _applySettings(Snapshot s, {required bool replace}) async {
    final settings = ref.read(settingsProvider.notifier);
    if (replace) {
      await settings.setCurrency(Currency.byCode(s.currency));
      await settings.setMonthlyBudget(s.monthlyBudget);
    } else if (ref.read(settingsProvider).monthlyBudget == null) {
      await settings.setMonthlyBudget(s.monthlyBudget);
    }
    await ref.read(categoriesProvider.notifier).reload();
    await ref.read(transactionsProvider.notifier).reload();
  }

  Future<void> signOut() => _run(() async {
        await _service.signOut();
        await _forget();
      });

  Future<void> deleteAccount() => _run(() async {
        await _service.deleteAccount();
        await _forget();
      });

  /// Tidying up; the user is already signed out if any of it fails.
  Future<void> _forget() async {
    try {
      await _platform.cancel();
      await _platform.signOut();
    } catch (error) {
      debugPrint('Sign-out clean-up: $error');
    }
  }
}

final backupProvider =
    NotifierProvider<BackupNotifier, BackupState>(BackupNotifier.new);
