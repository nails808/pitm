/* PITM captive portal client.
 *
 * A device is only released once it has proved it trusts the PITM CA.
 * Proof: the browser performs a TLS fetch to /__pitm_probe.  The Pi answers it
 * from mitmproxy (gate_addon.py) and records the peer - a request can only
 * arrive there after a successful TLS handshake signed by the PITM CA.
 * Without the CA the fetch throws, so nothing is claimed by the page itself.
 */
(function () {
  "use strict";

  var statusEl = document.getElementById("status");
  var main = document.getElementById("main");
  var success = document.getElementById("success");
  if (!statusEl) return;

  var PROBE_HOST = "portal.pitm.test";
  var PROBE_PATH = "/__pitm_probe?ts=";
  var IPV4 = /^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}$/;
  var done = false;
  var inFlight = false;
  var attempts = 0;

  function setStatus(text, ready) {
    statusEl.textContent = text;
    if (ready) statusEl.classList.add("ready");
    else statusEl.classList.remove("ready");
  }

  function showSuccess() {
    done = true;
    if (main) main.classList.add("hidden");
    if (success) success.classList.remove("hidden");
    setStatus("Connected — you can browse now", true);
    setTimeout(function () {
      window.location.replace("https://example.com/");
    }, 4000);
  }

  // Hosts worth probing: the origin itself (same site, always resolvable) then
  // the portal alias from dnsmasq.
  function probeHosts() {
    var hosts = [];
    try {
      var h = window.location.hostname;
      if (h && !IPV4.test(h)) hosts.push(h);
    } catch (e) {}
    hosts.push(PROBE_HOST);
    return hosts;
  }

  // Resolves only when the TLS handshake with the PITM CA succeeded.
  async function caTrusted() {
    var hosts = probeHosts();
    for (var i = 0; i < hosts.length; i++) {
      try {
        await fetch("https://" + hosts[i] + PROBE_PATH + Date.now(), {
          mode: "no-cors",
          cache: "no-store",
        });
        return true;
      } catch (e) {
        /* not trusted yet - try the next host */
      }
    }
    return false;
  }

  async function activate() {
    try {
      var r = await fetch("/activate", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: "{}",
        cache: "no-store",
      });
      return r.ok;
    } catch (e) {
      return false;
    }
  }

  async function check(manual) {
    if (done || inFlight) return;
    inFlight = true;
    if (manual) setStatus("Checking certificate…");

    try {
      if (!(await caTrusted())) {
        if (manual || attempts === 0) {
          setStatus("Certificate not trusted yet. Install it above — this page continues by itself.");
        }
        return;
      }

      setStatus("Certificate trusted — enabling access…", true);
      if (await activate()) {
        showSuccess();
      } else {
        setStatus("Trusted, but activation was refused — retrying…");
      }
    } finally {
      attempts++;
      inFlight = false;
    }
  }

  async function alreadyActive() {
    try {
      var r = await fetch("/status", { cache: "no-store" });
      if (!r.ok) return false;
      var j = await r.json();
      return !!j.activated;
    } catch (e) {
      return false;
    }
  }

  var btn = document.getElementById("done");
  if (btn) {
    btn.addEventListener("click", function (ev) {
      ev.preventDefault();
      check(true);
    });
  }

  (async function start() {
    if (await alreadyActive()) {
      showSuccess();
      return;
    }
    check(false);
    setInterval(function () {
      check(false);
    }, 3000);
  })();
})();
