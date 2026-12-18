-- Existing first-request table is retained for the v1 client.
CREATE TABLE IF NOT EXISTS events (id TEXT PRIMARY KEY, first_request INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS retention ON events(first_request);
CREATE TABLE IF NOT EXISTS activity (
  id TEXT NOT NULL, at INTEGER NOT NULL, prefetch INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY(id,at)
);
CREATE INDEX IF NOT EXISTS by_time ON activity(at);
CREATE TABLE IF NOT EXISTS suppression (id TEXT PRIMARY KEY, until_time INTEGER NOT NULL);
INSERT OR IGNORE INTO activity(id,at) SELECT id,first_request FROM events;
