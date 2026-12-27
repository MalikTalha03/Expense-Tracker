/// Everything that can stop a backup, with the words the user sees.
enum BackupError implements Exception {
  offline("Can't reach the backup server. Check your connection and try again."),
  server('The backup service has a problem right now. Please try again later.'),
  signedOut('Please sign in again to keep backing up.'),
  google("Google sign-in didn't work. Please try again."),
  noAccount('Add a Google account in your phone settings, then try again.'),
  conflict('Another phone made a newer backup. Choose what to keep first.'),
  tooLarge('Your data is too large to back up.'),
  newerVersion('This backup needs a newer version. Please update ExpenseMate.'),
  damaged("This backup can't be read. Nothing on your phone was changed."),
  currency('This backup uses a different currency, so the two can\'t be combined.');

  const BackupError(this.message);
  final String message;
}
