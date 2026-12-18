CREATE TABLE trackers (
 id TEXT PRIMARY KEY NOT NULL,
 owner TEXT NOT NULL,
 image TEXT NOT NULL,
 created INTEGER NOT NULL,
 muted_until INTEGER NOT NULL DEFAULT 0,
 stopped INTEGER NOT NULL DEFAULT 0
);
--> statement-breakpoint
CREATE INDEX trackers_owner ON trackers(owner,created);
--> statement-breakpoint
CREATE INDEX trackers_creation ON trackers(created);
--> statement-breakpoint
CREATE TABLE loads (
 id TEXT NOT NULL REFERENCES trackers(id) ON DELETE CASCADE,
 at INTEGER NOT NULL,
 prefetch INTEGER NOT NULL,
 PRIMARY KEY(id,at)
);
