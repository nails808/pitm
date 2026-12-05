CREATE TABLE IF NOT EXISTS harvest (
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

CREATE INDEX IF NOT EXISTS idx_harvest_site ON harvest(site);
CREATE INDEX IF NOT EXISTS idx_harvest_tid ON harvest(tid);
CREATE INDEX IF NOT EXISTS idx_harvest_pi ON harvest(pi);
CREATE INDEX IF NOT EXISTS idx_harvest_ts ON harvest(ts);
CREATE INDEX IF NOT EXISTS idx_harvest_type ON harvest(type);
CREATE INDEX IF NOT EXISTS idx_harvest_pri ON harvest(priority);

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
