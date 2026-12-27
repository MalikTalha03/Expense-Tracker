import 'package:expensetracker/backup/api.dart';
import 'package:expensetracker/backup/config.dart';
import 'package:expensetracker/backup/errors.dart';
import 'package:expensetracker/backup/state.dart';
import 'package:expensetracker/state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

final _when = DateFormat('d MMM yyyy').add_jm();

String _count(int n) => n == 1 ? '1 transaction' : '$n transactions';

/// Runs [action], showing what went wrong if it fails.
Future<bool> _try(
    ScaffoldMessengerState messenger, Future<void> Function() action) async {
  var message = 'Something went wrong. Your data on this phone is safe.';
  try {
    await action();
    return true;
  } on BackupError catch (error) {
    message = error.message;
  } catch (error, stack) {
    FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack));
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
  return false;
}

Future<void> openPrivacyPolicy(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  var opened = false;
  try {
    opened = await launchUrl(Uri.parse('$backupServer/privacy'),
        mode: LaunchMode.externalApplication);
  } catch (_) {
    // Reported below, the same as a refusal.
  }
  if (!opened) {
    messenger.showSnackBar(const SnackBar(
        content: Text('Open $backupServer/privacy in your browser.')));
  }
}

Future<bool> _confirm(BuildContext context, String title, String message,
        String action) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    ) ??
    false;

/// Invites a signed-out user to turn on backup. Closing it any other way than
/// "Don't show again" asks again in a week; the caller has already noted that.
Future<void> showBackupInvite(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final theme = Theme.of(ctx);
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.cloud_done_rounded,
                    size: 48, color: theme.colorScheme.primary),
                const SizedBox(height: 16),
                Text('Keep your data safe',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                const Text(
                  'If you lose or change your phone, a backup brings '
                  'everything back. Sign in once and ExpenseMate backs up '
                  'every day.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () {
                    final navigator = Navigator.of(ctx)..pop();
                    navigator.push(
                        MaterialPageRoute(builder: (_) => const BackupScreen()));
                  },
                  child: const Text('Set up backup'),
                ),
                const SizedBox(height: 4),
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Not now')),
                TextButton(
                  onPressed: () {
                    ref.read(settingsProvider.notifier).stopInvites();
                    Navigator.pop(ctx);
                  },
                  child: const Text("Don't show again"),
                ),
              ],
            ),
          );
        },
      ),
    );

class BackupScreen extends ConsumerWidget {
  const BackupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(backupProvider);
    final session = state.session;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Backup'),
        bottom: state.busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator())
            : null,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: session == null || session.expired
            ? _signedOut(context, ref, state)
            : session.needsChoice
                ? _choose(context, ref, state)
                : _signedIn(context, ref, state),
      ),
    );
  }

  List<Widget> _signedOut(BuildContext context, WidgetRef ref, BackupState state) {
    final messenger = ScaffoldMessenger.of(context);
    final expired = state.session != null;
    Widget point(IconData icon, String text) => ListTile(
        contentPadding: EdgeInsets.zero, leading: Icon(icon), title: Text(text));
    return [
      Text(expired ? 'Sign in again' : 'Keep your data safe',
          style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 8),
      point(Icons.schedule_rounded, 'Backs up every evening when you are online'),
      point(Icons.phonelink_setup_rounded,
          'Sign in on a new phone to get everything back'),
      point(Icons.lock_outline_rounded,
          'Only used to restore your data. Delete it whenever you like.'),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: state.busy
            ? null
            : () => _try(messenger, () async {
                  final done = await ref.read(backupProvider.notifier).signIn();
                  final session = ref.read(backupProvider).session;
                  if (!done || session!.needsChoice) return;
                  messenger.showSnackBar(SnackBar(
                      content: Text(session.backedUpAt == null
                          ? "You're signed in. The first backup will run "
                              "when you're online."
                          : 'Backup is on.')));
                }),
        child: const Text('Continue with Google'),
      ),
      TextButton(
          onPressed: () => openPrivacyPolicy(context),
          child: const Text('Privacy policy')),
      if (expired)
        TextButton(
          onPressed: state.busy
              ? null
              : () => _try(messenger, ref.read(backupProvider.notifier).signOut),
          child: const Text('Sign out on this phone'),
        ),
    ];
  }

  List<Widget> _choose(BuildContext context, WidgetRef ref, BackupState state) {
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(backupProvider.notifier);
    final mine = ref.watch(transactionsProvider).length;

    Widget option(IconData icon, String title, String text,
            Future<void> Function() action, String done,
            {String? warning}) =>
        Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            contentPadding: const EdgeInsets.all(16),
            leading: Icon(icon),
            title: Text(title),
            subtitle: Text(text),
            enabled: !state.busy,
            onTap: () async {
              if (warning != null &&
                  !await _confirm(context, '$title?', warning, 'Continue')) {
                return;
              }
              if (await _try(messenger, action)) {
                messenger.showSnackBar(SnackBar(content: Text(done)));
              }
            },
          ),
        );

    return [
      Text('We found your backup', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 8),
      _BackupList(builder: (list) {
        final newest = list.firstOrNull;
        return Text(newest == null
            ? 'Your backup is empty.'
            : 'It has ${_count(newest.count)}, saved ${_when.format(newest.createdAt)}. '
                'This phone has ${_count(mine)}.');
      }),
      const SizedBox(height: 16),
      if (mine == 0)
        option(Icons.cloud_download_outlined, 'Restore my backup',
            'Bring everything back to this phone.',
            () => notifier.restoreNewest(), 'Your data is back.')
      else ...[
        option(Icons.merge_rounded, 'Combine both (recommended)',
            'Keep everything from this phone and add what is missing.',
            notifier.combine, 'Combined.'),
        option(Icons.cloud_download_outlined, 'Use the backup',
            'Replace what is on this phone.',
            () => notifier.restoreNewest(), 'Your backup is restored.',
            warning: '${_count(mine)} on this phone will be replaced. '
                "This can't be undone."),
      ],
      option(
          Icons.smartphone_rounded,
          mine == 0 ? 'Start fresh' : "Use this phone's data",
          'New backups will come from this phone. Your older backup stays '
          'available for a while.',
          notifier.keepPhone,
          'Backup is on.'),
      _signOutTile(context, ref, state),
    ];
  }

  List<Widget> _signedIn(BuildContext context, WidgetRef ref, BackupState state) {
    final messenger = ScaffoldMessenger.of(context);
    final session = state.session!;
    final last = session.backedUpAt;
    return [
      Card(
        child: ListTile(
          contentPadding: const EdgeInsets.all(16),
          leading: Icon(last == null
              ? Icons.cloud_queue_rounded
              : Icons.cloud_done_rounded),
          title: Text(last == null
              ? 'Not backed up yet'
              : 'Last backup ${_when.format(last)}'),
          subtitle: Text('${session.email}\nBacks up every evening after 9 pm. '
              "If you're offline, it tries again later."),
        ),
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: state.busy
            ? null
            : () async {
                if (await _try(
                    messenger, ref.read(backupProvider.notifier).backUpNow)) {
                  messenger.showSnackBar(
                      const SnackBar(content: Text('Your data is backed up.')));
                }
              },
        child: Text(state.busy ? 'Working…' : 'Back up now'),
      ),
      const SizedBox(height: 12),
      ListTile(
        leading: const Icon(Icons.history_rounded),
        title: const Text('Restore an earlier backup'),
        enabled: !state.busy,
        onTap: () => _restoreEarlier(context, ref),
      ),
      _signOutTile(context, ref, state),
      ListTile(
        leading: Icon(Icons.delete_outline_rounded,
            color: Theme.of(context).colorScheme.error),
        title: const Text('Delete account'),
        subtitle: const Text('Removes your account and all backups'),
        enabled: !state.busy,
        onTap: () async {
          if (!await _confirm(
              context,
              'Delete account?',
              'Your account and all its backups will be deleted for good. '
                  'The data on this phone stays.',
              'Delete')) {
            return;
          }
          if (await _try(
              messenger, ref.read(backupProvider.notifier).deleteAccount)) {
            messenger.showSnackBar(
                const SnackBar(content: Text('Your account is deleted.')));
          }
        },
      ),
    ];
  }

  Widget _signOutTile(BuildContext context, WidgetRef ref, BackupState state) =>
      ListTile(
        leading: const Icon(Icons.logout_rounded),
        title: const Text('Sign out'),
        subtitle: const Text('Your data stays on this phone'),
        enabled: !state.busy,
        onTap: () => _signOut(context, ref),
      );

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final notifier = ref.read(backupProvider.notifier);
    final active = ref.read(backupProvider).session?.active ?? false;
    if (active && await notifier.hasUnsavedChanges()) {
      if (!context.mounted) return;
      final backUpFirst = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Back up before signing out?'),
          content: const Text("Your latest changes aren't in your backup yet."),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Just sign out')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Back up and sign out')),
          ],
        ),
      );
      if (backUpFirst == null) return;
      if (backUpFirst && !await _try(messenger, notifier.backUpNow)) return;
    }
    await _try(messenger, notifier.signOut);
  }

  Future<void> _restoreEarlier(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final chosen = await showModalBottomSheet<BackupMeta>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: _BackupList(
          builder: (list) => list.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(24), child: Text('No backups yet.'))
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final b in list)
                      ListTile(
                        title: Text(_when.format(b.createdAt)),
                        subtitle: Text(_count(b.count)),
                        onTap: () => Navigator.pop(ctx, b),
                      ),
                  ],
                ),
        ),
      ),
    );
    if (chosen == null || !context.mounted) return;
    if (!await _confirm(
        context,
        'Restore this backup?',
        "Everything on this phone will be replaced with the backup from "
            "${_when.format(chosen.createdAt)}. This can't be undone.",
        'Restore')) {
      return;
    }
    if (await _try(messenger,
        () => ref.read(backupProvider.notifier).restore(chosen.rev))) {
      messenger.showSnackBar(
          const SnackBar(content: Text('Your backup is restored.')));
    }
  }
}

/// Loads the list of cloud backups, with a way to try again.
class _BackupList extends ConsumerStatefulWidget {
  const _BackupList({required this.builder});
  final Widget Function(List<BackupMeta>) builder;

  @override
  ConsumerState<_BackupList> createState() => _BackupListState();
}

class _BackupListState extends ConsumerState<_BackupList> {
  late Future<List<BackupMeta>> _list = _load();

  Future<List<BackupMeta>> _load() => ref.read(backupProvider.notifier).list();

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _list,
        builder: (context, snapshot) {
          final error = snapshot.error;
          if (error != null) {
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              title: Text(error is BackupError
                  ? error.message
                  : BackupError.server.message),
              trailing: TextButton(
                  onPressed: () => setState(() => _list = _load()),
                  child: const Text('Retry')),
            );
          }
          final list = snapshot.data;
          return list == null
              ? const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()))
              : widget.builder(list);
        },
      );
}
