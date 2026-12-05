CREATE TABLE IF NOT EXISTS pitm (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  type TEXT NOT NULL,
  site TEXT,
  path TEXT,
  title TEXT,
  ref TEXT,
  ua TEXT,
  tid TEXT,
  pi TEXT,
  ip TEXT,
  ts INTEGER,
  data TEXT,
  priority INTEGER DEFAULT 10,
  created_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_pitm_site ON pitm(site);
CREATE INDEX IF NOT EXISTS idx_pitm_tid ON pitm(tid);
CREATE INDEX IF NOT EXISTS idx_pitm_pi ON pitm(pi);
CREATE INDEX IF NOT EXISTS idx_pitm_ts ON pitm(ts);
CREATE INDEX IF NOT EXISTS idx_pitm_type ON pitm(type);
CREATE INDEX IF NOT EXISTS idx_pitm_pri ON pitm(priority);

CREATE TABLE IF NOT EXISTS pis (
  hostname TEXT PRIMARY KEY,
  public_ip TEXT,
  tailscale_ip TEXT,
  ssh TEXT,
  status TEXT,
  last_seen INTEGER,
  meta TEXT
);

CREATE INDEX IF NOT EXISTS idx_pis_last_seen ON pis(last_seen);
