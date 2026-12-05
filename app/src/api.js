const CFG_KEY = "pitm_cfg";
const UI_KEY = "pitm_ui";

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

export function loadUi() {
  try {
    return {
      theme: "dark",
      density: "comfortable",
      auto: true,
      ...JSON.parse(localStorage.getItem(UI_KEY) || "{}"),
    };
  } catch {
    return { theme: "dark", density: "comfortable", auto: true };
  }
}

export function saveUi(ui) {
  localStorage.setItem(UI_KEY, JSON.stringify(ui));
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
  if (!res.ok) {
    let detail = "";
    try {
      detail = await res.text();
    } catch {
      /* */
    }
    throw new Error(`HTTP ${res.status}${detail ? `: ${detail.slice(0, 120)}` : ""}`);
  }
  const ct = res.headers.get("content-type") || "";
  if (ct.includes("application/json")) return res.json();
  return res.text();
}

export const api = {
  pis: () => request("GET", "/pis"),
  query: (params) => request("GET", "/query", params),
  stats: () => request("GET", "/stats"),
  dossier: (tid) => request("GET", "/dossier", { tid }),
  cookies: (site) => request("GET", "/cookies", site ? { site } : {}),
  burn: (hostname) => request("POST", "/burn", {}, { hostname }),
  health: () => request("GET", "/health"),
  purge: () => request("POST", "/purge", {}, {}),
};

export function cookiesToNetscape(cookieHeader, domain) {
  const lines = ["# Netscape HTTP Cookie File"];
  const parts = String(cookieHeader || "")
    .split(";")
    .map((s) => s.trim())
    .filter(Boolean);
  const d = String(domain || "").replace(/^\./, "");
  for (const part of parts) {
    const eq = part.indexOf("=");
    if (eq < 0) continue;
    const name = part.slice(0, eq).trim();
    const val = part.slice(eq + 1).trim();
    lines.push([`.${d}`, "TRUE", "/", "FALSE", "0", name, val].join("\t"));
  }
  return lines.join("\n");
}

export function cookieMapToHeader(map) {
  return Object.entries(map || {})
    .map(([k, v]) => `${k}=${v}`)
    .join("; ");
}

export function curlReplay(site, cookieMap) {
  const host = String(site || "").replace(/^https?:\/\//, "").replace(/\/.*$/, "");
  const cookie = cookieMapToHeader(cookieMap);
  return `curl -sS 'https://${host}/' \\\n  -H 'User-Agent: Mozilla/5.0' \\\n  -H 'Cookie: ${cookie.replace(/'/g, "'\\''")}'`;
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
