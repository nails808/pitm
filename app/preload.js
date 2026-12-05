const { contextBridge, ipcRenderer } = require("electron");

contextBridge.exposeInMainWorld("harvest", {
  getConfig: () => ipcRenderer.invoke("get-config"),
  setConfig: (cfg) => ipcRenderer.invoke("set-config", cfg),
  pis: () => ipcRenderer.invoke("pis"),
  query: (params) => ipcRenderer.invoke("query", params),
  stats: () => ipcRenderer.invoke("stats"),
  copy: (text) => ipcRenderer.invoke("copy", text),
  openExternal: (url) => ipcRenderer.invoke("open-external", url),
});
