-- Lit windows: friends see what plays at each other's place. A window
-- belongs to one profile and stays closed until its owner opens it.
CREATE TABLE windows (
  id TEXT PRIMARY KEY,
  account_id TEXT NOT NULL,
  profile_id TEXT NOT NULL,
  -- A kanji and four digits, what someone gives a friend.
  code TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  mark TEXT NOT NULL DEFAULT '',
  color INTEGER NOT NULL DEFAULT 0,
  open INTEGER NOT NULL DEFAULT 0,
  created INTEGER NOT NULL
);
CREATE UNIQUE INDEX windows_profile ON windows (account_id, profile_id);

-- One row in each direction once two are friends (state "friend"). Before
-- that only the row of the one who asked: "asked", "no" after a no, which
-- the one who asked never learns, and "gone" when they stopped waiting then.
CREATE TABLE friends (
  window_id TEXT NOT NULL,
  friend_id TEXT NOT NULL,
  state TEXT NOT NULL,
  created INTEGER NOT NULL,
  PRIMARY KEY (window_id, friend_id)
);
CREATE INDEX friends_friend ON friends (friend_id);
