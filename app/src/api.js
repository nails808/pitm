const CFG_KEY = "harvest_cfg";

export function loadConfig() {
  try {
    return JSON.parse(localStorage.getItem(CFG_KEY) || "{}");
  } catch {
    return {};
  }
}

export function saveConfig(cfg) {
  localStorage.setItem(CFG_KEY, JSON.stringify(cfg));
}

async function request(method, path, params = {}, body = null) {
  const cfg = loadConfig();
  if (!cfg.workerUrl || !cfg.apiKey) {
    throw new Error("Configure Worker URL and API key in Settings");
  }
  const base = cfg.workerUrl.replace(/\/$/, "");
  const u = new URL(base + path);
  Object.entries(params).forEach(([k, v]) => {
    if (v !== undefined && v !== null && v !== "") u.searchParams.set(k, String(v));
  });
  const opts = {
    method,
    headers: {
      Accept: "application/json",
      "X-Api-Key": cfg.apiKey,
    },
  };
  if (body) {
    opts.headers["Content-Type"] = "application/json";
    opts.body = JSON.stringify(body);
  }
  const res = await fetch(u.toString(), opts);
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  const ct = res.headers.get("content-type") || "";
  if (ct.includes("application/json")) return res.json();
  return res.text();
}

export const api = {
  pis: () => request("GET", "/pis"),
  query: (params) => request("GET", "/query", params),
  stats: () => request("GET", "/stats"),
  dossier: (tid) => request("GET", "/dossier", { tid }),
  burn: (hostname) => request("POST", "/burn", {}, { hostname }),
  health: () => request("GET", "/health"),
};

export function cookiesToNetscape(cookieHeader, domain) {
  const lines = ["# Netscape HTTP Cookie File"];
  const parts = String(cookieHeader || "")
    .split(";")
    .map((s) => s.trim())
    .filter(Boolean);
  for (const part of parts) {
    const eq = part.indexOf("=");
    if (eq < 0) continue;
    const name = part.slice(0, eq).trim();
    const val = part.slice(eq + 1).trim();
    lines.push([domain || "", "TRUE", "/", "FALSE", "0", name, val].join("\t"));
  }
  return lines.join("\n");
}

export function fmtTs(ts) {
  if (!ts) return "—";
  try {
    return new Date(Number(ts)).toISOString().replace("T", " ").slice(0, 19);
  } catch {
    return String(ts);
  }
}

export async function copyText(text) {
  await navigator.clipboard.writeText(String(text || ""));
}
