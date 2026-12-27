import 'dart:convert';
import 'dart:io';

/// The signed-in state. Kept in one file, apart from the settings, so Android's
/// own backup can leave it out (see res/xml) and it never lands on another phone.
class Session {
  const Session({
    required this.token,
    required this.email,
    required this.device,
    this.baseRev = 0,
    this.backedUpId,
    this.backedUpAt,
    this.needsChoice = false,
    this.expired = false,
  });

  final String token;
  final String email;

  /// Random ID that keeps two phones' daily backups apart.
  final String device;

  /// The newest cloud backup this phone knows about.
  final int baseRev;

  /// [Snapshot.id] of the data last known to be in the cloud.
  final String? backedUpId;
  final DateTime? backedUpAt;

  /// The cloud holds data this phone has never seen. Nothing is uploaded
  /// until the user says what to keep.
  final bool needsChoice;
  final bool expired;

  bool get active => !needsChoice && !expired;

  Session copyWith({
    int? baseRev,
    String? Function()? backedUpId,
    DateTime? backedUpAt,
    bool? needsChoice,
    bool? expired,
  }) =>
      Session(
        token: token,
        email: email,
        device: device,
        baseRev: baseRev ?? this.baseRev,
        backedUpId: backedUpId == null ? this.backedUpId : backedUpId(),
        backedUpAt: backedUpAt ?? this.backedUpAt,
        needsChoice: needsChoice ?? this.needsChoice,
        expired: expired ?? this.expired,
      );
}

class SessionStore {
  SessionStore(this.path);
  final String path;

  /// Null when signed out. An unreadable file counts as signed out.
  Session? read() {
    try {
      final j = jsonDecode(File(path).readAsStringSync()) as Map;
      final at = j['backedUpAt'] as int?;
      return Session(
        token: j['token'] as String,
        email: j['email'] as String,
        device: j['device'] as String,
        baseRev: j['baseRev'] as int,
        backedUpId: j['backedUpId'] as String?,
        backedUpAt: at == null ? null : DateTime.fromMillisecondsSinceEpoch(at),
        needsChoice: j['needsChoice'] as bool,
        expired: j['expired'] as bool,
      );
    } catch (_) {
      return null;
    }
  }

  void write(Session s) {
    // Rename is atomic, so a crash can't leave half a file.
    File('$path.tmp')
      ..writeAsStringSync(
          jsonEncode({
            'token': s.token,
            'email': s.email,
            'device': s.device,
            'baseRev': s.baseRev,
            'backedUpId': s.backedUpId,
            'backedUpAt': s.backedUpAt?.millisecondsSinceEpoch,
            'needsChoice': s.needsChoice,
            'expired': s.expired,
          }),
          flush: true)
      ..renameSync(path);
  }

  /// Applies [change] to what is on disk now, unless the user has signed out
  /// or switched account since [token] was read.
  void update(String token, Session Function(Session) change) {
    final current = read();
    if (current != null && current.token == token) write(change(current));
  }

  void clear() {
    final file = File(path);
    if (file.existsSync()) file.deleteSync();
  }
}
