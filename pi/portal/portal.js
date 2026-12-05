(function () {
  var statusEl = document.getElementById("status");
  var main = document.getElementById("main");
  var success = document.getElementById("success");
  if (!statusEl) return;

  async function activate() {
    try {
      await fetch("/activate", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: "{}",
      });
      try {
        localStorage.setItem("harvest_ca", "1");
        document.cookie = "harvest_ca=1; path=/; max-age=31536000";
      } catch (e) {}
      if (main) main.classList.add("hidden");
      if (success) success.classList.remove("hidden");
      statusEl.textContent = "Activated";
    } catch (e) {
      statusEl.textContent = "Activation failed — trust the certificate, then retry";
    }
  }

  async function probe() {
    try {
      if (localStorage.getItem("harvest_ca") === "1") {
        await activate();
        return true;
      }
    } catch (e) {}
    try {
      var ctrl = new AbortController();
      var t = setTimeout(function () {
        ctrl.abort();
      }, 4000);
      await fetch("https://www.google.com/generate_204", {
        mode: "no-cors",
        signal: ctrl.signal,
        cache: "no-store",
      });
      clearTimeout(t);
      statusEl.textContent = "Network path ready — confirming…";
      await activate();
      return true;
    } catch (e) {
      statusEl.textContent = "Certificate not trusted yet. Install, then continue.";
      return false;
    }
  }

  var btn = document.getElementById("done");
  if (btn) btn.addEventListener("click", activate);
  probe();
  setInterval(probe, 8000);
})();
