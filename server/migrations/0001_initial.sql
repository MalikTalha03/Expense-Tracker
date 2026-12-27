-- id is Google's stable account number. No name or email is stored.
CREATE TABLE users (
  id TEXT PRIMARY KEY,
  created_at INTEGER NOT NULL
);

-- Only a hash of each session token is kept, so a leaked table can't sign in.
CREATE TABLE sessions (
  token_hash TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  expires_at INTEGER NOT NULL
);
CREATE INDEX idx_sessions_user ON sessions (user_id);
CREATE INDEX idx_sessions_expiry ON sessions (expires_at);

-- data is the phone's gzipped, base64 snapshot. rev counts up per user.
CREATE TABLE backups (
  user_id TEXT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  rev INTEGER NOT NULL,
  content_id TEXT NOT NULL,
  device TEXT NOT NULL,
  day TEXT NOT NULL,
  tx_count INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  data TEXT NOT NULL,
  PRIMARY KEY (user_id, rev)
);
