import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import {
  api,
  loadConfig,
  saveConfig,
  loadUi,
  saveUi,
  fmtTs,
  copyText,
  cookiesToNetscape,
  cookieMapToHeader,
  curlReplay,
} from "./api.js";
import {
  Button,
  Card,
  Divider,
  Icon,
  IconButton,
  LinearProgress,
  List,
  ListItem,
  Select,
  Switch,
  TextField,
} from "./m3.jsx";

const VIEWS = [
  { id: "dashboard", label: "Dashboard", icon: "dashboard" },
  { id: "pis", label: "Fleet", icon: "dns" },
  { id: "data", label: "Telemetry", icon: "monitoring" },
  { id: "cookies", label: "Cookies", icon: "cookie" },
  { id: "dossier", label: "Dossier", icon: "folder_shared" },
  { id: "stats", label: "Stats", icon: "bar_chart" },
  { id: "notes", label: "Lab notes", icon: "science" },
  { id: "settings", label: "Settings", icon: "settings" },
];

const TYPE_OPTIONS = [
  { value: "", label: "All types" },
  { value: "keys", label: "Keys" },
  { value: "creds", label: "Credentials" },
  { value: "field", label: "Field" },
  { value: "otp", label: "OTP" },
  { value: "cookies", label: "Cookies" },
  { value: "storage", label: "Storage" },
  { value: "tokens", label: "Tokens" },
  { value: "overlay_creds", label: "Overlay credentials" },
  { value: "beacon", label: "Beacon" },
];

const PRIORITY_OPTIONS = [
  { value: "", label: "Any priority" },
  { value: "40", label: "Priority ≥ 40" },
  { value: "60", label: "Priority ≥ 60" },
  { value: "80", label: "Priority ≥ 80" },
];

const SIGNAL_TYPES = ["creds", "otp", "tokens", "overlay_creds", "field"];

function EmptyState({ icon, children }) {
  return (
    <div className="empty">
      <Icon name={icon} className="empty-icon" />
      <p>{children}</p>
    </div>
  );
}

export default function App() {
  const [view, setView] = useState("dashboard");
  const [toast, setToast] = useState("");
  const [cfg, setCfg] = useState(loadConfig());
  const [ui, setUi] = useState(loadUi());
  const cfgOk = !!(cfg.workerUrl && cfg.apiKey);

  const [pis, setPis] = useState([]);
  const [rows, setRows] = useState([]);
  const [stats, setStats] = useState([]);
  const [cookieSites, setCookieSites] = useState([]);
  const [dossier, setDossier] = useState(null);
  const [dossierTid, setDossierTid] = useState("");
  const [lastSync, setLastSync] = useState(null);
  const [syncing, setSyncing] = useState(false);
  const [health, setHealth] = useState(null);
  const [installEvt, setInstallEvt] = useState(null);
  const [filters, setFilters] = useState({
    site: "",
    pi: "",
    tid: "",
    type: "",
    q: "",
    min_priority: "",
  });

  const [drawerOpen, setDrawerOpen] = useState(false);
  const [scrolled, setScrolled] = useState(false);
  const [compact, setCompact] = useState(
    () => typeof window !== "undefined" && window.matchMedia("(max-width: 839px)").matches
  );
  const [burnTarget, setBurnTarget] = useState("");

  const burnDialog = useRef(null);

  const flash = (m) => {
    setToast(m);
    setTimeout(() => setToast(""), 2400);
  };

  const onlineCount = useMemo(() => pis.filter((p) => p.online).length, [pis]);
  const currentView = VIEWS.find((v) => v.id === view) || VIEWS[0];

  useEffect(() => {
    document.documentElement.dataset.theme = ui.theme || "dark";
    document.documentElement.dataset.density = ui.density || "comfortable";
    saveUi(ui);
    // Keep the browser chrome in step with the M3 surface colour.
    const meta = document.querySelector('meta[name="theme-color"]');
    if (meta) {
      const surface = getComputedStyle(document.documentElement)
        .getPropertyValue("--md-sys-color-surface")
        .trim();
      if (surface) meta.setAttribute("content", surface);
    }
  }, [ui]);

  useEffect(() => {
    const handler = (e) => {
      e.preventDefault();
      setInstallEvt(e);
    };
    window.addEventListener("beforeinstallprompt", handler);
    return () => window.removeEventListener("beforeinstallprompt", handler);
  }, []);

  useEffect(() => {
    const mq = window.matchMedia("(max-width: 839px)");
    const handler = (e) => {
      setCompact(e.matches);
      if (!e.matches) setDrawerOpen(false);
    };
    mq.addEventListener("change", handler);
    return () => mq.removeEventListener("change", handler);
  }, []);

  useEffect(() => {
    if (!compact || !drawerOpen) return undefined;
    const handler = (e) => {
      if (e.key === "Escape") setDrawerOpen(false);
    };
    document.addEventListener("keydown", handler);
    return () => document.removeEventListener("keydown", handler);
  }, [compact, drawerOpen]);

  useEffect(() => {
    if (burnTarget && burnDialog.current) burnDialog.current.show();
  }, [burnTarget]);

  useEffect(() => {
    const dialog = burnDialog.current;
    if (!dialog) return undefined;
    const onClosed = () => setBurnTarget("");
    dialog.addEventListener("closed", onClosed);
    return () => dialog.removeEventListener("closed", onClosed);
  }, []);

  const loadPis = useCallback(async () => {
    if (!cfgOk) return;
    setPis((await api.pis()) || []);
  }, [cfgOk]);

  const loadStats = useCallback(async () => {
    if (!cfgOk) return;
    setStats((await api.stats()) || []);
  }, [cfgOk]);

  const loadCookies = useCallback(async () => {
    if (!cfgOk) return;
    setCookieSites((await api.cookies(filters.site || undefined)) || []);
  }, [cfgOk, filters.site]);

  const runQuery = useCallback(
    async (extra = {}) => {
      if (!cfgOk) return;
      const params = { limit: 300, ...filters, ...extra };
      Object.keys(params).forEach((k) => {
        if (!params[k]) delete params[k];
      });
      setRows((await api.query(params)) || []);
    },
    [cfgOk, filters]
  );

  const syncAll = useCallback(async () => {
    if (!cfgOk) return;
    setSyncing(true);
    try {
      const jobs = [
        loadPis(),
        loadStats(),
        api.health().then(setHealth).catch(() => setHealth(null)),
      ];
      if (view === "data" || view === "dashboard") jobs.push(runQuery());
      if (view === "cookies") jobs.push(loadCookies());
      await Promise.all(jobs);
      setLastSync(new Date());
    } catch (e) {
      flash(e.message || String(e));
    } finally {
      setSyncing(false);
    }
  }, [cfgOk, loadPis, loadStats, loadCookies, runQuery, view]);

  useEffect(() => {
    if (!cfgOk || !ui.auto) return undefined;
    syncAll();
    const t = setInterval(syncAll, 8000);
    return () => clearInterval(t);
  }, [cfgOk, ui.auto, syncAll]);

  async function openDossier(tid) {
    const id = (tid || dossierTid || filters.tid || "").trim();
    if (!id) return flash("A target tid is required");
    try {
      setDossier(await api.dossier(id));
      setDossierTid(id);
      setView("dossier");
    } catch (e) {
      flash(e.message);
    }
  }

  function requestBurn(hostname) {
    setBurnTarget(hostname);
  }

  async function burnNow() {
    const hostname = burnTarget;
    burnDialog.current?.close();
    try {
      const r = await api.burn(hostname);
      await copyText(r.ssh_cmd || "");
      flash("Burn recorded — SSH command copied");
      syncAll();
    } catch (e) {
      flash(e.message);
    }
  }

  function saveSettings() {
    saveConfig(cfg);
    flash("Configuration saved");
    setTimeout(() => syncAll(), 150);
  }

  async function installPwa() {
    if (!installEvt) return flash("Install not available in this browser yet");
    installEvt.prompt();
    const choice = await installEvt.userChoice;
    setInstallEvt(null);
    flash(choice.outcome === "accepted" ? "Install accepted" : "Install dismissed");
  }

  function goTo(id) {
    setView(id);
    setDrawerOpen(false);
  }

  const statusText = !cfgOk
    ? "Not configured"
    : health && !health.ok
      ? "API degraded"
      : `${onlineCount} of ${pis.length} nodes online`;
  const live = cfgOk && !!health?.ok;
  const syncText = syncing
    ? "Syncing…"
    : lastSync
      ? `Synced ${lastSync.toLocaleTimeString()}`
      : "Not synced yet";

  return (
    <div id="app">
      <div
        className={`scrim ${drawerOpen ? "show" : ""}`}
        onClick={() => setDrawerOpen(false)}
        aria-hidden="true"
      />

      <aside
        className={`drawer ${drawerOpen ? "open" : ""}`}
        aria-label="Main navigation"
        aria-hidden={compact && !drawerOpen ? "true" : undefined}
      >
        <div className="drawer-head">
          <div className="brand-mark" aria-hidden="true">
            <Icon name="radar" />
          </div>
          <div className="brand-text">
            <div className="brand-name">PITM</div>
            <div className="brand-sub">Fleet operations</div>
          </div>
          {compact && (
            <IconButton
              className="drawer-close"
              icon="close"
              label="Close navigation"
              onClick={() => setDrawerOpen(false)}
            />
          )}
        </div>

        <div className="drawer-status" role="status">
          <span className={`status-dot ${live ? "live" : ""}`} aria-hidden="true" />
          <span>{statusText}</span>
        </div>

        <Divider />

        <nav className="drawer-nav">
          <List className="nav-list">
            {VIEWS.map((v) => (
              <ListItem
                key={v.id}
                icon={v.icon}
                active={view === v.id}
                onClick={() => goTo(v.id)}
              >
                {v.label}
              </ListItem>
            ))}
          </List>
        </nav>

        <Divider />

        <div className="drawer-foot">
          {installEvt && (
            <Button
              variant="filled-tonal"
              icon="install_mobile"
              className="drawer-install"
              onClick={installPwa}
            >
              Install app
            </Button>
          )}

          <div className="drawer-meta">{syncText}</div>
        </div>
      </aside>

      <div className="shell">
        <header className={`top-app-bar ${scrolled ? "scrolled" : ""}`}>
          {compact && (
            <IconButton
              className="menu-button"
              icon="menu"
              label="Open navigation"
              onClick={() => setDrawerOpen(true)}
            />
          )}
          <h1>{currentView.label}</h1>
          <div className="top-actions">
            <IconButton
              icon="sync"
              label="Sync now"
              onClick={syncAll}
              disabled={!cfgOk}
            />
          </div>
          {syncing && <LinearProgress className="app-progress" indeterminate="" />}
        </header>

        <main
          className="content"
          onScroll={(e) => setScrolled(e.currentTarget.scrollTop > 0)}
        >
          {!cfgOk && view !== "settings" && (
            <div className="banner">
              <Icon name="info" className="banner-icon" />
              <p>
                Add your Worker URL and API key to start receiving fleet and telemetry
                data.
              </p>
              <Button variant="text" className="banner-action" onClick={() => goTo("settings")}>
                Open settings
              </Button>
            </div>
          )}

          {view === "dashboard" && (
            <div className="view">
              <div className="kpi-grid">
                <Card variant="elevated" className="kpi">
                  <div className="kpi-head">
                    <span className="kpi-label">Online</span>
                    <span className="kpi-icon">
                      <Icon name="wifi" />
                    </span>
                  </div>
                  <div className="kpi-value">{onlineCount}</div>
                  <div className="kpi-support">of {pis.length} known nodes</div>
                </Card>
                <Card variant="elevated" className="kpi">
                  <div className="kpi-head">
                    <span className="kpi-label">Known nodes</span>
                    <span className="kpi-icon">
                      <Icon name="dns" />
                    </span>
                  </div>
                  <div className="kpi-value">{pis.length}</div>
                  <div className="kpi-support">reporting Pis</div>
                </Card>
                <Card variant="elevated" className="kpi">
                  <div className="kpi-head">
                    <span className="kpi-label">Telemetry</span>
                    <span className="kpi-icon">
                      <Icon name="database" />
                    </span>
                  </div>
                  <div className="kpi-value">{rows.length}</div>
                  <div className="kpi-support">rows in current window</div>
                </Card>
                <Card variant="elevated" className="kpi">
                  <div className="kpi-head">
                    <span className="kpi-label">API</span>
                    <span className="kpi-icon">
                      <Icon name="cloud" />
                    </span>
                  </div>
                  <div className="kpi-value">{health?.ok ? "OK" : "—"}</div>
                  <div className="kpi-support">worker health</div>
                </Card>
              </div>

              <div className="section-head">
                <h2>Fleet</h2>
                <span className="section-meta">{pis.length} nodes</span>
              </div>
              <div className="card-grid compact-grid">
                {pis.slice(0, 12).map((p) => (
                  <Card variant="outlined" className="pad-card fleet-card" key={p.hostname}>
                    <div className="card-head">
                      <span
                        className={`status-dot ${p.online ? "live" : ""}`}
                        aria-hidden="true"
                      />
                      <h3 className="card-title">{p.hostname}</h3>
                    </div>
                    <p className="meta">
                      {p.metrics?.wifi_clients ?? "—"} clients · load{" "}
                      {p.metrics?.loadavg?.[0] ?? "—"} · mem {p.metrics?.mem_pct ?? "—"}%
                    </p>
                    <p className="meta">
                      mitm {p.metrics?.mitm_up ? "up" : "down"} · {fmtTs(p.last_seen)}
                    </p>
                  </Card>
                ))}
                {!pis.length && <EmptyState icon="dns">No nodes yet</EmptyState>}
              </div>

              <div className="section-head">
                <h2>High-signal events</h2>
                <span className="section-meta">Latest {rows.length ? "captures" : "—"}</span>
              </div>
              <Card variant="outlined" className="table-card">
                {rows.length ? (
                  <div className="table-wrap">
                    <table className="data">
                      <thead>
                        <tr>
                          <th scope="col">Time</th>
                          <th scope="col">Type</th>
                          <th scope="col">Site</th>
                          <th scope="col">Pi</th>
                          <th scope="col">Data</th>
                        </tr>
                      </thead>
                      <tbody>
                        {rows
                          .filter((r) => SIGNAL_TYPES.includes(r.type))
                          .slice(0, 12)
                          .map((r) => (
                            <tr key={r.id || `${r.ts}-${r.type}-${r.tid}`}>
                              <td className="mono">{fmtTs(r.ts)}</td>
                              <td>
                                <span className={`badge ${r.type}`}>{r.type}</span>
                              </td>
                              <td>{r.site}</td>
                              <td className="mono">{r.pi}</td>
                              <td className="mono clamp">
                                {typeof r.data === "string" ? r.data : JSON.stringify(r.data)}
                              </td>
                            </tr>
                          ))}
                      </tbody>
                    </table>
                  </div>
                ) : (
                  <EmptyState icon="monitoring">No telemetry captured yet</EmptyState>
                )}
              </Card>
            </div>
          )}

          {view === "pis" && (
            <div className="view">
              <div className="section-head">
                <h2>All nodes</h2>
                <span className="section-meta">
                  {onlineCount} online · {pis.length} total
                </span>
              </div>
              <div className="card-grid">
                {!pis.length && (
                  <EmptyState icon="dns">No nodes have checked in.</EmptyState>
                )}
                {pis.map((p) => {
                  const ssh =
                    p.ssh ||
                    (p.tailscale_ip ? `ssh pitm@${p.tailscale_ip}` : `ssh pitm@${p.hostname}`);
                  const m = p.metrics || {};
                  return (
                    <Card variant="outlined" className="pad-card" key={p.hostname}>
                      <div className="card-head">
                        <span
                          className={`status-dot ${p.online ? "live" : ""}`}
                          aria-hidden="true"
                        />
                        <h3 className="card-title">{p.hostname}</h3>
                        <span className={`status-tag ${p.online ? "live" : ""}`}>
                          {p.online ? "Online" : "Offline"}
                        </span>
                      </div>
                      <div className="meta-grid">
                        <span className="meta-key">Last seen</span>
                        <span className="meta-value">{fmtTs(p.last_seen)}</span>
                        <span className="meta-key">Tailscale</span>
                        <span className="meta-value">{p.tailscale_ip || "—"}</span>
                        <span className="meta-key">Clients</span>
                        <span className="meta-value">{m.wifi_clients ?? "—"}</span>
                        <span className="meta-key">Load / mem</span>
                        <span className="meta-value">
                          {m.loadavg?.[0] ?? "—"} / {m.mem_pct ?? "—"}%
                        </span>
                        <span className="meta-key">Services</span>
                        <span className="meta-value">
                          mitm {m.mitm_up ? "up" : "down"} · hostapd{" "}
                          {m.hostapd_up ? "up" : "down"}
                        </span>
                        <span className="meta-key">SSH</span>
                        <span className="meta-value mono">{ssh}</span>
                      </div>
                      <div className="card-actions">
                        <Button
                          variant="filled-tonal"
                          icon="content_copy"
                          onClick={async () => {
                            await copyText(ssh);
                            flash("SSH command copied");
                          }}
                        >
                          Copy SSH
                        </Button>
                        <Button
                          variant="text"
                          icon="monitoring"
                          onClick={() => {
                            setFilters((f) => ({ ...f, pi: p.hostname }));
                            goTo("data");
                          }}
                        >
                          Telemetry
                        </Button>
                        <Button
                          variant="text"
                          icon="local_fire_department"
                          className="danger-text"
                          onClick={() => requestBurn(p.hostname)}
                        >
                          Burn
                        </Button>
                      </div>
                    </Card>
                  );
                })}
              </div>
            </div>
          )}

          {view === "data" && (
            <div className="view">
              <div className="filter-bar">
                <div className="filter-field">
                  <TextField
                    label="Site"
                    value={filters.site}
                    onValue={(v) => setFilters((f) => ({ ...f, site: v }))}
                  />
                </div>
                <div className="filter-field">
                  <TextField
                    label="Pi ID"
                    value={filters.pi}
                    onValue={(v) => setFilters((f) => ({ ...f, pi: v }))}
                  />
                </div>
                <div className="filter-field">
                  <TextField
                    label="Target tid"
                    value={filters.tid}
                    onValue={(v) => setFilters((f) => ({ ...f, tid: v }))}
                  />
                </div>
                <div className="filter-field">
                  <Select
                    label="Type"
                    value={filters.type}
                    options={TYPE_OPTIONS}
                    onChange={(v) => setFilters((f) => ({ ...f, type: v }))}
                  />
                </div>
                <div className="filter-field">
                  <Select
                    label="Min priority"
                    value={filters.min_priority}
                    options={PRIORITY_OPTIONS}
                    onChange={(v) => setFilters((f) => ({ ...f, min_priority: v }))}
                  />
                </div>
                <div className="filter-field">
                  <TextField
                    label="Search"
                    value={filters.q}
                    onValue={(v) => setFilters((f) => ({ ...f, q: v }))}
                  />
                </div>
                <div className="filter-actions">
                  <Button variant="filled" icon="filter_alt" onClick={() => runQuery()}>
                    Apply
                  </Button>
                  <Button variant="text" icon="folder_shared" onClick={() => openDossier(filters.tid)}>
                    Dossier
                  </Button>
                </div>
              </div>

              <div className="section-head">
                <h2>Telemetry</h2>
                <span className="section-meta">{rows.length} rows</span>
              </div>
              <Card variant="outlined" className="table-card">
                {!rows.length ? (
                  <EmptyState icon="monitoring">No rows for the current filters</EmptyState>
                ) : (
                  <div className="table-wrap">
                    <table className="data">
                      <thead>
                        <tr>
                          <th scope="col">Time</th>
                          <th scope="col">Type</th>
                          <th scope="col">Site</th>
                          <th scope="col">Pi</th>
                          <th scope="col">Tid</th>
                          <th scope="col">IP</th>
                          <th scope="col">Data</th>
                        </tr>
                      </thead>
                      <tbody>
                        {rows.map((r) => (
                          <tr key={r.id || `${r.ts}-${r.type}-${r.tid}-${r.site}`}>
                            <td className="mono">{fmtTs(r.ts)}</td>
                            <td>
                              <span className={`badge ${r.type}`}>{r.type}</span>
                            </td>
                            <td>
                              {r.site}
                              <div className="meta">{r.path}</div>
                            </td>
                            <td className="mono">{r.pi}</td>
                            <td className="mono">
                              <button
                                type="button"
                                className="linkish"
                                onClick={() => openDossier(r.tid)}
                              >
                                {r.tid}
                              </button>
                            </td>
                            <td className="mono">{r.ip}</td>
                            <td className="mono clamp">
                              {typeof r.data === "string" ? r.data : JSON.stringify(r.data)}
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                )}
              </Card>
            </div>
          )}

          {view === "cookies" && (
            <div className="view">
              <div className="filter-bar">
                <div className="filter-field">
                  <TextField
                    label="Filter site (normalised)"
                    value={filters.site}
                    onValue={(v) => setFilters((f) => ({ ...f, site: v }))}
                  />
                </div>
                <div className="filter-actions">
                  <Button variant="filled" icon="cookie" onClick={() => loadCookies()}>
                    Load cookies
                  </Button>
                </div>
              </div>

              <div className="section-head">
                <h2>Cookie aggregates</h2>
                <span className="section-meta">{cookieSites.length} sites</span>
              </div>
              <div className="card-grid">
                {!cookieSites.length && (
                  <EmptyState icon="cookie">No cookie aggregates yet</EmptyState>
                )}
                {cookieSites.map((s) => {
                  const header = cookieMapToHeader(s.cookies);
                  const netscape = cookiesToNetscape(header, s.site);
                  const curl = curlReplay(s.site, s.cookies);
                  return (
                    <Card variant="outlined" className="pad-card" key={s.site}>
                      <div className="card-head">
                        <h3 className="card-title">{s.site}</h3>
                      </div>
                      <p className="meta">
                        {s.samples} samples · latest {fmtTs(s.latest_ts)} ·{" "}
                        {Object.keys(s.cookies || {}).length} keys
                      </p>
                      <pre className="code-block">{header || "(empty)"}</pre>
                      <div className="card-actions">
                        <Button
                          variant="filled-tonal"
                          icon="content_copy"
                          onClick={async () => {
                            await copyText(header);
                            flash("Cookie header copied");
                          }}
                        >
                          Copy header
                        </Button>
                        <Button
                          variant="text"
                          icon="download"
                          onClick={async () => {
                            await copyText(netscape);
                            flash("Netscape jar copied");
                          }}
                        >
                          Netscape
                        </Button>
                        <Button
                          variant="text"
                          icon="terminal"
                          onClick={async () => {
                            await copyText(curl);
                            flash("curl replay copied");
                          }}
                        >
                          curl session
                        </Button>
                      </div>
                    </Card>
                  );
                })}
              </div>
            </div>
          )}

          {view === "dossier" && (
            <div className="view">
              <div className="filter-bar">
                <div className="filter-field">
                  <TextField
                    label="Target tid"
                    value={dossierTid}
                    onValue={setDossierTid}
                  />
                </div>
                <div className="filter-actions">
                  <Button variant="filled" icon="folder_shared" onClick={() => openDossier()}>
                    Load dossier
                  </Button>
                </div>
              </div>

              {!dossier ? (
                <EmptyState icon="folder_shared">
                  Enter a tid to build a merged target profile
                </EmptyState>
              ) : (
                <Card variant="outlined" className="pad-card dossier">
                  <div className="card-head">
                    <h2 className="card-title">Target {dossier.tid}</h2>
                  </div>
                  <p className="meta">
                    Sites: {(dossier.sites || []).join(", ") || "—"}
                  </p>
                  <div className="dossier-grid">
                    <div>
                      <h4>Credentials</h4>
                      <pre className="code-block">
                        {JSON.stringify(dossier.creds, null, 2)}
                      </pre>
                    </div>
                    <div>
                      <h4>Cookies</h4>
                      <pre className="code-block">
                        {JSON.stringify(dossier.cookies, null, 2)}
                      </pre>
                    </div>
                    <div>
                      <h4>Keys</h4>
                      <pre className="code-block">
                        {JSON.stringify(dossier.keys, null, 2)}
                      </pre>
                    </div>
                  </div>
                </Card>
              )}
            </div>
          )}

          {view === "stats" && (
            <div className="view">
              <div className="section-head">
                <h2>Capture statistics</h2>
                <span className="section-meta">{stats.length} groups</span>
              </div>
              <Card variant="outlined" className="table-card">
                <div className="table-wrap">
                  <table className="data">
                    <thead>
                      <tr>
                        <th scope="col">Type</th>
                        <th scope="col">Site</th>
                        <th scope="col">Pi</th>
                        <th scope="col">Count</th>
                        <th scope="col">Max priority</th>
                      </tr>
                    </thead>
                    <tbody>
                      {(stats || []).map((r, i) => (
                        <tr key={`${r.type}-${r.site}-${r.pi}-${i}`}>
                          <td>{r.type}</td>
                          <td>{r.site}</td>
                          <td className="mono">{r.pi}</td>
                          <td>{r.c}</td>
                          <td>{r.max_pri}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
                {!stats.length && <EmptyState icon="bar_chart">No statistics yet</EmptyState>}
              </Card>
            </div>
          )}

          {view === "notes" && (
            <div className="view">
              <div className="section-head">
                <h2>Lab notes</h2>
              </div>
              <Card variant="outlined" className="pad-card notes-card">
                <h3 className="card-title">Certificate pinning</h3>
                <p className="meta">
                  Browser traffic after installing the mitmproxy CA is the reliable
                  path. Pinned native apps need device control.
                </p>
                <pre className="code-block">
{`Android (rooted/emulator):
  objection -g <package> explore
  android sslpinning disable

Browser traffic after CA install is the reliable path.
Pinned native apps need device control.`}
                </pre>
              </Card>
            </div>
          )}

          {view === "settings" && (
            <div className="view">
              <div className="section-head">
                <h2>Connection</h2>
              </div>
              <Card variant="outlined" className="pad-card settings-card">
                <div className="form-stack">
                  <TextField
                    label="Worker URL"
                    value={cfg.workerUrl || ""}
                    placeholder="https://pitm-api.example.workers.dev"
                    supporting-text="Base URL of the PITM Cloudflare Worker"
                    onValue={(v) => setCfg({ ...cfg, workerUrl: v })}
                  />
                  <TextField
                    label="API key"
                    value={cfg.apiKey || ""}
                    placeholder="wrangler secret API_KEY"
                    supporting-text="Sent as the X-Api-Key header"
                    onValue={(v) => setCfg({ ...cfg, apiKey: v })}
                  />
                </div>
                <div className="card-actions">
                  <Button variant="filled" icon="save" onClick={saveSettings}>
                    Save configuration
                  </Button>
                  <Button
                    variant="outlined"
                    icon="delete_sweep"
                    onClick={async () => {
                      try {
                        const r = await api.purge();
                        flash(`Retention purge: ${JSON.stringify(r)}`);
                      } catch (e) {
                        flash(e.message);
                      }
                    }}
                  >
                    Run 7-day purge now
                  </Button>
                </div>
                <Divider className="settings-divider" />
                <p className="meta">
                  Auto-sync keeps fleet and telemetry current. Install as a PWA from the
                  navigation drawer when the browser offers it. Default SSH user:{" "}
                  <span className="mono">pitm</span>
                </p>
              </Card>

              <div className="section-head">
                <h2>Display and sync</h2>
              </div>
              <Card variant="outlined" className="pad-card settings-card">
                <div className="settings-row">
                  <span className="switch-text">
                    <span className="switch-label">Auto-sync</span>
                    <span className="switch-hint">Refresh fleet and telemetry every 8 seconds</span>
                  </span>
                  <Switch
                    selected={!!ui.auto}
                    aria-label="Auto-sync every 8 seconds"
                    onChange={(value) => setUi({ ...ui, auto: value })}
                  />
                </div>
                <Divider />
                <div className="settings-row">
                  <span className="switch-text">
                    <span className="switch-label">Light theme</span>
                    <span className="switch-hint">Use the Material 3 light colour scheme</span>
                  </span>
                  <Switch
                    selected={ui.theme === "light"}
                    aria-label="Use light theme"
                    onChange={(value) => setUi({ ...ui, theme: value ? "light" : "dark" })}
                  />
                </div>
                <Divider />
                <div className="settings-row">
                  <span className="switch-text">
                    <span className="switch-label">Dense tables</span>
                    <span className="switch-hint">Reduce telemetry row height</span>
                  </span>
                  <Switch
                    selected={ui.density === "compact"}
                    aria-label="Use dense table rows"
                    onChange={(value) =>
                      setUi({ ...ui, density: value ? "compact" : "comfortable" })
                    }
                  />
                </div>
              </Card>
            </div>
          )}
        </main>
      </div>

      <div className={`snackbar ${toast ? "show" : ""}`} role="status" aria-live="polite">
        {toast}
      </div>

      <md-dialog ref={burnDialog}>
        <Icon slot="icon" name="local_fire_department" />
        <div slot="headline">Burn this node?</div>
        <div slot="content">
          <p>
            Request a burn for <strong>{burnTarget || "this node"}</strong>. The command
            is copied to your clipboard and runs on the next check-in.
          </p>
        </div>
        <div slot="actions" className="dialog-actions">
          <Button variant="text" onClick={() => burnDialog.current?.close()}>
            Cancel
          </Button>
          <Button variant="filled" className="danger-filled" onClick={burnNow}>
            Burn node
          </Button>
        </div>
      </md-dialog>
    </div>
  );
}
