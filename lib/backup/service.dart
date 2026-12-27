import 'package:expensetracker/backup/api.dart';
import 'package:expensetracker/backup/errors.dart';
import 'package:expensetracker/backup/session.dart';
import 'package:expensetracker/backup/snapshot.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

/// The hour, local time, after which a day's backup is made.
const backupHour = 21;

/// The backup rules, shared by the open app and the background job. Both work
/// from the session file, which is re-read around every upload because the
/// other one may have changed it.
class BackupService {
  BackupService({
    required this.store,
    required this.api,
    required this.readSnapshot,
    this.now = DateTime.now,
  });

  final SessionStore store;
  final BackupApi api;
  final Future<Snapshot> Function() readSnapshot;
  final DateTime Function() now;

  /// Whether the last 9 pm has passed without a backup. A backup dated in the
  /// future means the clock was changed, so it doesn't count.
  bool get isDue {
    final session = store.read();
    if (session == null || !session.active) return false;
    final last = session.backedUpAt;
    final t = now();
    if (last == null || last.isAfter(t)) return true;
    var cutoff = DateTime(t.year, t.month, t.day, backupHour);
    if (cutoff.isAfter(t)) {
      cutoff = DateTime(t.year, t.month, t.day - 1, backupHour);
    }
    return last.isBefore(cutoff);
  }

  Future<bool> hasUnsavedChanges() async {
    final session = store.read();
    return session != null && (await readSnapshot()).id != session.backedUpId;
  }

  Future<void> signIn({required String idToken, required String email}) async {
    final result = await api.signIn(idToken);
    final latest = result.latest;
    final local = await readSnapshot();
    final same = latest != null && latest.id == local.id;
    store.write(Session(
      token: result.token,
      email: email,
      device: const Uuid().v4(),
      baseRev: latest?.rev ?? 0,
      backedUpId: same ? latest.id : null,
      backedUpAt: same ? latest.createdAt : null,
      needsChoice: latest != null && latest.count > 0 && !same,
    ));
  }

  /// Uploads the data if it changed. Throws a [BackupError] on failure.
  Future<void> backUp() async {
    for (var attempt = 0;; attempt++) {
      final session = store.read();
      if (session == null || session.expired) throw BackupError.signedOut;
      if (session.needsChoice) throw BackupError.conflict;

      final snapshot = await readSnapshot();
      final nothingYet = session.baseRev == 0 && snapshot.transactions.isEmpty;
      if (nothingYet || snapshot.id == session.backedUpId) {
        store.update(session.token, (s) => s.copyWith(backedUpAt: now()));
        return;
      }
      try {
        final saved = await api.upload(session.token, {
          'id': snapshot.id,
          'base': session.baseRev,
          'device': session.device,
          'day': DateFormat('yyyy-MM-dd', 'en_US').format(now()),
          'count': snapshot.transactions.length,
          'data': snapshot.pack(),
        });
        store.update(
            session.token,
            (s) => s.copyWith(
                baseRev: saved.rev,
                backedUpId: () => snapshot.id,
                backedUpAt: now()));
        return;
      } on BackupError catch (error) {
        if (error == BackupError.conflict) {
          // If this phone's other half just backed up, simply go again.
          if (store.read()?.baseRev != session.baseRev && attempt < 2) continue;
          store.update(session.token, (s) => s.copyWith(needsChoice: true));
        } else if (error == BackupError.signedOut) {
          store.update(session.token, (s) => s.copyWith(expired: true));
        }
        rethrow;
      }
    }
  }

  /// Runs [action] with the session token, noting if it is no longer valid.
  Future<T> withToken<T>(Future<T> Function(String token) action) async {
    final session = store.read();
    if (session == null || session.expired) throw BackupError.signedOut;
    try {
      return await action(session.token);
    } on BackupError catch (error) {
      if (error == BackupError.signedOut) {
        store.update(session.token, (s) => s.copyWith(expired: true));
      }
      rethrow;
    }
  }

  Future<List<BackupMeta>> list() => withToken(api.list);

  Future<Snapshot> download(int rev) =>
      withToken((token) async => Snapshot.unpack(await api.download(token, rev)));

  /// Records that the user has dealt with everything up to cloud backup [rev],
  /// so this phone's data may go on top of it.
  void markSeen(int rev) => store.update(
      store.read()!.token,
      (s) => s.copyWith(
          baseRev: rev, needsChoice: false, backedUpId: () => null));

  /// Always works on the phone, even when the server can't be told.
  Future<void> signOut() async {
    final session = store.read();
    store.clear();
    if (session == null) return;
    try {
      await api.signOut(session.token);
    } on BackupError {
      // The session simply expires on the server.
    }
  }

  Future<void> deleteAccount() async {
    await withToken(api.deleteAccount);
    store.clear();
  }
}
