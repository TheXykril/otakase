-- The newest release and dev build as the update site last told them. file is
-- latest.json or dev.json, version is empty until one was found, at is when it
-- was published and checked when the site was last asked.
CREATE TABLE releases (
  file TEXT PRIMARY KEY,
  version TEXT NOT NULL DEFAULT '',
  at INTEGER NOT NULL DEFAULT 0,
  checked INTEGER NOT NULL DEFAULT 0
);
