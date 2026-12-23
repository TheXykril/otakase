-- Problem reports sent from the app in the last day: enough to limit how
-- many one sender files and to file a repeated send only once. The report
-- itself is not kept here. sender is a keyed hash, never the address.
CREATE TABLE reports (
  id TEXT PRIMARY KEY,
  sender TEXT NOT NULL,
  number INTEGER NOT NULL DEFAULT 0,
  created INTEGER NOT NULL
);
CREATE INDEX reports_created ON reports (created);
