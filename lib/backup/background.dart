import 'dart:ui';

import 'package:expensetracker/backup/api.dart';
import 'package:expensetracker/backup/config.dart';
import 'package:expensetracker/backup/errors.dart';
import 'package:expensetracker/backup/service.dart';
import 'package:expensetracker/backup/session.dart';
import 'package:expensetracker/backup/snapshot.dart';
import 'package:expensetracker/data/database.dart';
import 'package:expensetracker/models/money.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

const _taskName = 'daily-backup';

@pragma('vm:entry-point')
void backupDispatcher() {
  Workmanager().executeTask((_, _) => runBackgroundBackup());
}

/// Returns false to have Android try again later, waiting longer each time.
Future<bool> runBackgroundBackup() async {
  DartPluginRegistrant.ensureInitialized();
  final client = http.Client();
  try {
    final service = BackupService(
      store: SessionStore(await AppDatabase.sessionPath()),
      api: BackupApi(client, backupServer),
      readSnapshot: _readSnapshot,
    );
    if (service.isDue) await service.backUp();
    return true;
  } on BackupError catch (error) {
    // Only trouble that passes by itself is worth retrying.
    return error != BackupError.offline && error != BackupError.server;
  } catch (_) {
    return false;
  } finally {
    client.close();
  }
}

Future<Snapshot> _readSnapshot() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  // Its own read-only connection: closing it can't disturb the open app.
  final db = await AppDatabase.openReadOnly();
  try {
    return await snapshotOf(db, prefs);
  } finally {
    await db.close();
  }
}

/// Reads the whole of the user's data in a consistent state.
Future<Snapshot> snapshotOf(AppDatabase db, SharedPreferences prefs) async {
  for (var attempt = 0; attempt < 3; attempt++) {
    final snapshot = Snapshot(
      currency: Currency.byCode(prefs.getString('currency')).code,
      monthlyBudget: prefs.getInt('monthly_budget'),
      transactions: await db.transactions(),
      categories: await db.categories(),
    );
    // Something was saved between the two reads; read again.
    if (snapshot.isConsistent) return snapshot;
  }
  throw StateError('data kept changing');
}

/// Wakes every few hours instead of once at 9 pm: Android may skip or delay a
/// run, and each run does nothing unless a backup is due.
Future<void> scheduleBackups() => Workmanager().registerPeriodicTask(
      _taskName,
      _taskName,
      frequency: const Duration(hours: 3),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      backoffPolicy: BackoffPolicy.exponential,
      backoffPolicyDelay: const Duration(minutes: 15),
    );

Future<void> cancelBackups() => Workmanager().cancelByUniqueName(_taskName);
