-- Notifications the owner sends to the apps. key is the draft it was sent
-- from, so a repeated send makes one notice. platforms is a comma list
-- (empty = every one), account is set for a test only that account sees.
-- AUTOINCREMENT: an id is never used twice, because apps remember the ids
-- they already showed.
CREATE TABLE notices (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  key TEXT NOT NULL UNIQUE,
  title TEXT NOT NULL,
  body TEXT NOT NULL DEFAULT '',
  action TEXT NOT NULL DEFAULT '',
  platforms TEXT NOT NULL DEFAULT '',
  from_version TEXT NOT NULL DEFAULT '',
  to_version TEXT NOT NULL DEFAULT '',
  account TEXT NOT NULL DEFAULT '',
  created INTEGER NOT NULL,
  expires INTEGER NOT NULL
);
CREATE INDEX notices_expires ON notices (expires);
