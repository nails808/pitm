const { app, BrowserWindow, ipcMain, clipboard, shell } = require("electron");
const path = require("path");
const fs = require("fs");

const CFG_PATH = path.join(app.getPath("userData"), "config.json");

function loadCfg() {
  try {
    return JSON.parse(fs.readFileSync(CFG_PATH, "utf8"));
  } catch {
    return { workerUrl: "", apiKey: "" };
  }
}

function saveCfg(cfg) {
  fs.writeFileSync(CFG_PATH, JSON.stringify(cfg, null, 2));
}

let mainWindow;

function createWindow() {
  mainWindow = new BrowserWindow({
    width: 1440,
    height: 900,
    minWidth: 1100,
    minHeight: 700,
    backgroundColor: "#0a0e17",
    title: "Harvest Console",
    webPreferences: {
      preload: path.join(__dirname, "preload.js"),
      contextIsolation: true,
      nodeIntegration: false,
    },
  });
  mainWindow.loadFile("index.html");
}

async function api(method, pathName, params = {}) {
  const cfg = loadCfg();
  if (!cfg.workerUrl || !cfg.apiKey) throw new Error("Configure Worker URL and API key");
  const base = cfg.workerUrl.replace(/\/$/, "");
  const u = new URL(base + pathName);
  Object.entries(params).forEach(([k, v]) => {
    if (v !== undefined && v !== null && v !== "") u.searchParams.set(k, String(v));
  });
  const res = await fetch(u.toString(), {
    method,
    headers: { "X-Api-Key": cfg.apiKey, Accept: "application/json" },
  });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return res.json();
}

ipcMain.handle("get-config", () => loadCfg());
ipcMain.handle("set-config", (_e, cfg) => {
  saveCfg(cfg);
  return true;
});
ipcMain.handle("pis", () => api("GET", "/pis"));
ipcMain.handle("query", (_e, params) => api("GET", "/query", params));
ipcMain.handle("stats", () => api("GET", "/stats"));
ipcMain.handle("dossier", (_e, tid) => api("GET", "/dossier", { tid }));
ipcMain.handle("burn", async (_e, hostname) => {
  const cfg = loadCfg();
  const baseUrl = cfg.workerUrl.replace(/\/$/, "");
  const res = await fetch(baseUrl + "/burn", {
    method: "POST",
    headers: { "Content-Type": "application/json", "X-Api-Key": cfg.apiKey },
    body: JSON.stringify({ hostname }),
  });
  if (!res.ok) throw new Error("HTTP " + res.status);
  return res.json();
});
ipcMain.handle("copy", (_e, text) => {
  clipboard.writeText(String(text || ""));
  return true;
});
ipcMain.handle("open-external", (_e, url) => {
  shell.openExternal(url);
});

app.whenReady().then(createWindow);
app.on("window-all-closed", () => {
  if (process.platform !== "darwin") app.quit();
});
app.on("activate", () => {
  if (BrowserWindow.getAllWindows().length === 0) createWindow();
});
