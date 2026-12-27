import 'dart:convert';
import 'dart:io';

import 'package:expensetracker/backup/api.dart';
import 'package:expensetracker/backup/background.dart';
import 'package:expensetracker/backup/errors.dart';
import 'package:expensetracker/backup/service.dart';
import 'package:expensetracker/backup/session.dart';
import 'package:expensetracker/backup/snapshot.dart';
import 'package:expensetracker/backup/state.dart';
import 'package:expensetracker/data/database.dart';
import 'package:expensetracker/main.dart';
import 'package:expensetracker/models/models.dart';
import 'package:expensetracker/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Follows the same rules as server/src/index.js, for one account.
class FakeServer {
  final backups = <Map<String, Object?>>[];
  final tokens = <String>{};
  bool offline = false;
  int? failWith;
  int uploads = 0;

  /// Runs after an upload is stored, before the answer is sent.
  Future<void> Function()? afterUpload;
  bool loseAnswer = false;

  late final client = MockClient((r) async {
    if (offline) throw const SocketException('offline');
    if (failWith != null) return http.Response('{"error":"x"}', failWith!);
    http.Response ok(Object body) => http.Response(jsonEncode(body), 200);
    Map meta(Map b) => {...b}..remove('data');
    final latest = backups.lastOrNull;
    if (r.method == 'POST' && r.url.path == '/v1/session') {
      final token = 'token${tokens.length}';
      tokens.add(token);
      return ok({'token': token, 'latest': latest == null ? null : meta(latest)});
    }
    final token = r.headers['Authorization']?.substring(7);
    if (!tokens.contains(token)) return http.Response('{}', 401);
    switch ((r.method, r.url.path)) {
      case ('DELETE', '/v1/session'):
        tokens.remove(token);
        return ok({});
      case ('DELETE', '/v1/account'):
        tokens.clear();
        backups.clear();
        return ok({});
      case ('GET', '/v1/backups'):
        return ok({'backups': [for (final b in backups.reversed) meta(b)]});
      case ('POST', '/v1/backups'):
        uploads++;
        final body = jsonDecode(r.body) as Map;
        final rev = latest?['rev'] as int? ?? 0;
        if (rev != body['base']) {
          return latest?['id'] == body['id']
              ? ok(meta(latest!))
              : http.Response('{}', 409);
        }
        backups.add({
          'rev': rev + 1,
          'id': body['id'],
          'count': body['count'],
          'createdAt': DateTime.now().millisecondsSinceEpoch,
          'data': body['data'],
        });
        await afterUpload?.call();
        if (loseAnswer) throw const SocketException('lost');
        return ok(meta(backups.last));
    }
    final rev = int.parse(r.url.pathSegments.last);
    return ok(backups.firstWhere((b) => b['rev'] == rev));
  });
}

class FakePlatform implements BackupPlatform {
  GoogleUser? user = (idToken: 'id', email: 'a@example.com');
  BackupError? error;
  int signIns = 0;
  bool scheduled = false;

  @override
  Future<GoogleUser?> signIn() async {
    signIns++;
    if (error != null) throw error!;
    return user;
  }

  @override
  Future<void> signOut() async {}
  @override
  Future<void> schedule() async => scheduled = true;
  @override
  Future<void> cancel() async => scheduled = false;
}

/// One phone: its own database, session file and settings.
class Phone {
  Phone(this.db, this.dir, FakeServer server) {
    service = BackupService(
      store: SessionStore('${dir.path}/session.json'),
      api: BackupApi(server.client, 'https://x'),
      readSnapshot: () async =>
          snapshotOf(db, await SharedPreferences.getInstance()),
      now: () => now,
    );
  }
  final AppDatabase db;
  final Directory dir;
  late final BackupService service;
  DateTime now = DateTime(2026, 12, 27, 12);

  Session? get session => service.store.read();
  Future<void> signIn() => service.signIn(idToken: 'id', email: 'a@example.com');
  Future<Snapshot> newest() async =>
      service.download((await service.list()).first.rev);
  Future<void> close() async {
    await db.close();
    dir.deleteSync(recursive: true);
  }
}

Tx tx(String id, {int amount = 100, int category = 1, String title = 'T'}) => Tx(
      id: id,
      title: title,
      amountMinor: amount,
      date: DateTime(2026, 12, 20),
      categoryId: category,
      type: TxType.expense,
    );

Matcher throwsBackup(BackupError e) => throwsA(e);

void main() {
  setUpAll(sqfliteFfiInit);
  late FakeServer server;
  late Phone a, b;

  Future<Phone> newPhone() async => Phone(
        await AppDatabase.open(
            // Separate in-memory databases for the two phones.
            factory: createDatabaseFactoryFfi(noIsolate: true),
            path: inMemoryDatabasePath,
            singleInstance: false),
        Directory.systemTemp.createTempSync('expensemate'),
        server,
      );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    server = FakeServer();
    a = await newPhone();
    b = await newPhone();
  });
  tearDown(() async {
    await a.close();
    await b.close();
  });

  group('when a backup is due', () {
    setUp(() async {
      await a.db.saveTransaction(tx('1'));
      await a.signIn();
    });
    void backedUp(DateTime at) => a.service.store
        .update(a.session!.token, (s) => s.copyWith(backedUpAt: at));

    test('D1 after 9 pm, once', () {
      backedUp(DateTime(2026, 12, 26, 21, 5));
      a.now = DateTime(2026, 12, 27, 20, 59);
      expect(a.service.isDue, isFalse);
      a.now = DateTime(2026, 12, 27, 21);
      expect(a.service.isDue, isTrue);
      backedUp(a.now);
      expect(a.service.isDue, isFalse);
    });
    test('D4 the next morning when 9 pm was missed', () {
      backedUp(DateTime(2026, 12, 25, 22));
      a.now = DateTime(2026, 12, 27, 8);
      expect(a.service.isDue, isTrue);
    });
    test('D11 when the clock was moved back', () {
      backedUp(DateTime(2027, 5, 1));
      expect(a.service.isDue, isTrue);
    });
  });

  test('D2, D5: sends only changes, and keeps what came in meanwhile', () async {
    await a.db.saveTransaction(tx('1'));
    await a.signIn();
    server.afterUpload = () => a.db.saveTransaction(tx('2'));
    await a.service.backUp();
    server.afterUpload = null;
    expect(await a.service.hasUnsavedChanges(), isTrue);
    await a.service.backUp();
    expect((await a.newest()).transactions, hasLength(2));
    await a.service.backUp();
    expect(server.uploads, 2);
  });

  test('D3, B4: failures change nothing and a retry works', () async {
    await a.db.saveTransaction(tx('1'));
    server.offline = true;
    await expectLater(a.signIn(), throwsBackup(BackupError.offline));
    expect(a.session, isNull);
    server.offline = false;
    await a.signIn();
    server.failWith = 500;
    await expectLater(a.service.backUp(), throwsBackup(BackupError.server));
    server.failWith = 413;
    await expectLater(a.service.backUp(), throwsBackup(BackupError.tooLarge));
    server.failWith = null;
    expect(a.service.isDue, isTrue);
    await a.service.backUp();
    expect(server.backups, hasLength(1));
  });

  test('D8: a lost answer does not cause a conflict', () async {
    await a.db.saveTransaction(tx('1'));
    await a.signIn();
    server.loseAnswer = true;
    await expectLater(a.service.backUp(), throwsBackup(BackupError.offline));
    server.loseAnswer = false;
    await a.service.backUp();
    expect(server.backups, hasLength(1));
    expect(a.session!.needsChoice, isFalse);
  });

  test('D6: the app and the background job do not trip over each other',
      () async {
    await a.db.saveTransaction(tx('1'));
    await a.signIn();
    final other = Phone(a.db, a.dir, server);
    await Future.wait([a.service.backUp(), other.service.backUp()]);
    expect(server.backups, hasLength(1));
    // The other half finishes, with newer data, while this one is mid-way.
    await a.db.saveTransaction(tx('2'));
    final slow = BackupService(
      store: a.service.store,
      api: a.service.api,
      readSnapshot: () async {
        final old = await a.service.readSnapshot();
        if (old.transactions.length == 2) {
          await a.service.backUp();
          await a.db.saveTransaction(tx('3'));
        }
        return old;
      },
    );
    await slow.backUp();
    expect(a.session!.needsChoice, isFalse);
    await a.service.backUp();
    expect((await a.newest()).transactions, hasLength(3));
  });

  test('D7: a second phone is never overwritten', () async {
    await a.db.saveTransaction(tx('1'));
    await a.signIn();
    await b.signIn();
    await a.service.backUp();
    await b.db.saveTransaction(tx('2'));
    await expectLater(b.service.backUp(), throwsBackup(BackupError.conflict));
    expect(b.session!.needsChoice, isTrue);
    expect(b.service.isDue, isFalse);
    await expectLater(b.service.backUp(), throwsBackup(BackupError.conflict));
    expect(server.backups, hasLength(1));
  });

  test('D9: emptied data is backed up on top of the older backup', () async {
    await a.db.saveTransaction(tx('1'));
    await a.signIn();
    await a.service.backUp();
    await a.db.deleteTransaction('1');
    await a.service.backUp();
    expect(server.backups.map((b) => b['count']), [1, 0]);
  });

  test('C1, C6: nothing is uploaded until the user chooses', () async {
    await a.db.saveTransaction(tx('1'));
    await a.signIn();
    await a.service.backUp();
    await b.signIn();
    expect(b.session!.needsChoice, isTrue);
    await expectLater(b.service.backUp(), throwsBackup(BackupError.conflict));
    expect(server.uploads, 1);
    await b.db.replaceAll(await b.newest());
    b.service.markSeen(1);
    expect((await b.db.transactions()).single.id, '1');
    await b.service.backUp();
    expect(b.session!.needsChoice, isFalse);
  });

  test('restore keeps IDs, archived categories and the order within a day',
      () async {
    for (final id in ['1', '2', '3']) {
      await a.db.saveTransaction(tx(id));
    }
    await a.db.removeCategory(1);
    final before = await a.service.readSnapshot();
    await b.db.replaceAll(Snapshot.unpack(before.pack()));
    expect((await b.service.readSnapshot()).id, before.id);
  });

  test('C3, C4, C5: combining matches transactions and categories', () async {
    const pets = Category(
        name: 'Pets', iconKey: 'pets', colorValue: 1, type: TxType.expense);
    const books = Category(
        name: 'Books', iconKey: 'other', colorValue: 1, type: TxType.expense);
    // The same category gets ID 12 on one phone and 13 on the other.
    await a.db.saveCategory(pets);
    await a.db.saveTransaction(tx('pets', category: 12));
    await a.db.saveTransaction(tx('both', title: 'cloud'));
    await b.db.saveCategory(books);
    await b.db.saveCategory(pets);
    await b.db.saveTransaction(tx('both', title: 'phone'));

    await b.db.merge(await a.service.readSnapshot());
    final txs = {for (final t in await b.db.transactions()) t.id: t};
    expect(txs.keys, unorderedEquals(['pets', 'both']));
    expect(txs['both']!.title, 'phone');
    expect(txs['pets']!.categoryId, 13);
    expect(await b.db.categories(), hasLength(13));
  });

  test('C7, C8: newer and damaged backups are refused', () async {
    String packed(Object json) =>
        base64Encode(gzip.encode(utf8.encode(jsonEncode(json))));
    expect(() => Snapshot.unpack(packed({'format': 2})),
        throwsBackup(BackupError.newerVersion));
    final good = {
      'format': 1,
      'currency': 'PKR',
      'monthlyBudget': null,
      'categories': <Object>[],
      'transactions': <Object>[],
    };
    expect(Snapshot.unpack(packed(good)).transactions, isEmpty);
    for (final bad in [
      'not base64!',
      packed({...good, 'currency': 'XXX'}),
      packed({...good, 'transactions': [tx('1').toMap()]}), // no such category
      packed({...good, 'categories': 5}),
    ]) {
      expect(() => Snapshot.unpack(bad), throwsBackup(BackupError.damaged));
    }
  });

  test('C9: a restore that fails half-way leaves the old data', () async {
    await a.db.saveTransaction(tx('old'));
    final broken = Snapshot(
      currency: 'PKR',
      monthlyBudget: null,
      categories: await a.db.categories(),
      transactions: [tx('new'), tx('bad', category: 999)],
    );
    await expectLater(a.db.replaceAll(broken), throwsA(isA<DatabaseException>()));
    expect((await a.db.transactions()).single.id, 'old');
  });

  test('E1, E3, E4: signing out and expired sessions', () async {
    await a.db.saveTransaction(tx('1'));
    await a.signIn();
    await a.service.backUp();
    server.tokens.clear();
    await a.db.saveTransaction(tx('2'));
    await expectLater(a.service.backUp(), throwsBackup(BackupError.signedOut));
    expect(a.session!.expired, isTrue);
    await a.signIn();
    expect(a.session!.expired, isFalse);
    server.offline = true;
    await a.service.signOut();
    expect(a.session, isNull);
    expect(await a.db.transactions(), hasLength(2));
    expect(server.backups, hasLength(1));
  });

  test('signing out during an upload stays signed out', () async {
    await a.db.saveTransaction(tx('1'));
    await a.signIn();
    server.afterUpload = () async => a.service.store.clear();
    await a.service.backUp();
    expect(a.session, isNull);
  });

  test('E6, E7: deleting the account', () async {
    await a.db.saveTransaction(tx('1'));
    await a.signIn();
    await a.service.backUp();
    server.offline = true;
    await expectLater(
        a.service.deleteAccount(), throwsBackup(BackupError.offline));
    expect(a.session, isNotNull);
    server.offline = false;
    await a.service.deleteAccount();
    expect(server.backups, isEmpty);
    expect(a.session, isNull);
    expect(await a.db.transactions(), hasLength(1));
  });

  test('D10: ten thousand transactions fit', () async {
    final big = Snapshot(
      currency: 'PKR',
      monthlyBudget: null,
      categories: await a.db.categories(),
      transactions: [
        for (var i = 0; i < 10000; i++)
          tx('${i.hashCode.toRadixString(16).padLeft(8, '0')}-0000-4000-8000-${(i * 7919).toString().padLeft(12, '0')}',
              amount: i + 1, title: 'Shop number $i')
      ],
    );
    expect(big.pack().length, lessThan(1700000));
  });

  test('A3, A4, A7: when to invite', () async {
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: [
      appDataProvider.overrideWithValue(AppData(a.db, prefs, [], [], ''))
    ]);
    addTearDown(container.dispose);
    final settings = container.read(settingsProvider.notifier);
    final now = DateTime(2026, 12, 27);
    expect(settings.shouldInvite(now), isTrue);
    await settings.postponeInvite(now);
    expect(settings.shouldInvite(now.add(const Duration(days: 6))), isFalse);
    expect(settings.shouldInvite(now.add(const Duration(days: 7))), isTrue);
    expect(settings.shouldInvite(DateTime(2025)), isTrue);
    await settings.stopInvites();
    expect(settings.shouldInvite(DateTime(2030)), isFalse);
  });

  group('screens', () {
    late FakePlatform platform;
    setUp(() => platform = FakePlatform());

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> tap(WidgetTester tester, String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.pump();
      await tester.tap(find.text(text));
      await settle(tester);
    }

    Future<void> open(WidgetTester tester, Phone phone, int count,
        {double textScale = 1}) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final data = (await tester.runAsync(() async {
        for (var i = 0; i < count; i++) {
          await phone.db.saveTransaction(tx('$i'));
        }
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('onboarded', true);
        return AppData(phone.db, prefs, await phone.db.transactions(),
            await phone.db.categories(), phone.service.store.path);
      }))!;
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          appDataProvider.overrideWithValue(data),
          backupServiceProvider.overrideWithValue(phone.service),
          backupPlatformProvider.overrideWithValue(platform),
        ],
        child: const ExpenseMateApp(),
      ));
      await settle(tester);
    }

    testWidgets('A1: no invitation without data', (tester) async {
      await open(tester, a, 4);
      expect(find.text('Set up backup'), findsNothing);
    });

    testWidgets('A2, A4, A5, A6: the invitation', (tester) async {
      await open(tester, a, 5);
      expect(find.text('Set up backup'), findsOneWidget);
      await tester.tapAt(const Offset(180, 20)); // outside
      await settle(tester);
      await open(tester, a, 5);
      expect(find.text('Set up backup'), findsNothing); // asked this week
      (await SharedPreferences.getInstance()).remove('backup_invite_after');
      await open(tester, a, 5);
      await tap(tester, "Don't show again");
      (await SharedPreferences.getInstance()).remove('backup_invite_after');
      await open(tester, a, 5);
      expect(find.text('Set up backup'), findsNothing);
    });

    testWidgets('sign in from the invitation, then sign out with changes',
        (tester) async {
      await open(tester, a, 5);
      await tap(tester, 'Set up backup');

      platform.user = null; // B2: cancelled
      await tap(tester, 'Continue with Google');
      expect(a.session, isNull);
      expect(find.byType(SnackBar), findsNothing);

      platform
        ..user = (idToken: 'id', email: 'a@example.com')
        ..signIns = 0;
      server.offline = true; // B3
      await tap(tester, 'Continue with Google');
      expect(find.text(BackupError.offline.message), findsOneWidget);
      expect(a.session, isNull);

      server.offline = false;
      platform.signIns = 0;
      final button = find.text('Continue with Google');
      await tester.tap(button);
      await tester.tap(button); // B6
      await settle(tester);
      expect(platform.signIns, 1);
      expect(platform.scheduled, isTrue);
      expect(server.backups.single['count'], 5);
      expect(find.textContaining('Last backup'), findsOneWidget);

      await tester.runAsync(() => a.db.saveTransaction(tx('new')));
      await tap(tester, 'Sign out'); // E2
      await tap(tester, 'Back up and sign out');
      expect(server.backups.last['count'], 6);
      expect(a.session, isNull);
      expect(platform.scheduled, isFalse);
    });

    testWidgets('C1: a new phone gets its data back', (tester) async {
      await tester.runAsync(() async {
        await a.db.saveTransaction(tx('1', title: 'From old phone'));
        await a.signIn();
        await a.service.backUp();
        await b.signIn();
      });
      await open(tester, b, 0);
      await tap(tester, 'You have another backup. Choose what to keep.');
      expect(find.textContaining('It has 1 transaction,'), findsOneWidget);
      await tap(tester, 'Restore my backup');
      await tester.pageBack();
      await settle(tester);
      expect(find.text('From old phone'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off_rounded), findsNothing);
    });

    testWidgets('C2, C10: combining, and refusing across currencies',
        (tester) async {
      await tester.runAsync(() async {
        await a.db.saveTransaction(tx('cloud', title: 'Cloud one'));
        await a.signIn();
        await a.service.backUp();
        await (await SharedPreferences.getInstance()).setString('currency', 'USD');
        await b.signIn();
      });
      await open(tester, b, 2);
      await tap(tester, 'You have another backup. Choose what to keep.');
      await tap(tester, 'Combine both (recommended)');
      expect(find.text(BackupError.currency.message), findsOneWidget);
      expect(await tester.runAsync(b.db.transactions), hasLength(2));

      await tap(tester, 'Use the backup');
      await tap(tester, 'Cancel');
      expect(await tester.runAsync(b.db.transactions), hasLength(2));
      await tap(tester, 'Use the backup');
      await tap(tester, 'Continue');
      expect(await tester.runAsync(b.db.transactions), hasLength(1));
      expect((await SharedPreferences.getInstance()).getString('currency'), 'PKR');
      expect(b.session!.needsChoice, isFalse);
    });

    testWidgets('deletes the account; all screens fit large text',
        (tester) async {
      await tester.runAsync(a.signIn);
      await open(tester, a, 5, textScale: 1.6);
      await tap(tester, 'Settings');
      await tap(tester, 'Backup');
      expect(tester.takeException(), isNull);
      await tap(tester, 'Restore an earlier backup');
      expect(find.text('5 transactions'), findsOneWidget);
      await tester.tapAt(const Offset(180, 20));
      await settle(tester);
      await tap(tester, 'Delete account');
      await tap(tester, 'Delete');
      expect(server.backups, isEmpty);
      expect(a.session, isNull);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
