# Feature 4 — Certificate pinning (lab notes)

Transparent mitmproxy **cannot** break apps that pin public keys unless the target is instrumented.

## Android lab bypass (authorized devices only)
```bash
# Frida + objection on a rooted/emulator build
frida-ps -U
objection -g <package> explore
# inside objection:
android sslpinning disable
```

Frida script sketch (universal SSL unpin — lab only):
```javascript
Java.perform(function () {
  var TrustManagerImpl = Java.use("com.android.org.conscrypt.TrustManagerImpl");
  TrustManagerImpl.verifyChain.implementation = function () {
    return arguments[0];
  };
});
```

## iOS lab
- Jailbroken device: SSL Kill Switch 2 / Frida `nsspinningbypass`
- Non-jailbreak: only system-browser traffic that trusts the user CA is visible

## Practical harvest scope
- Mobile **browsers** that trust user CAs: in scope after portal install
- Native apps with pinning: out of scope without device control
- Prefer browser SSO flows (Google/Apple/Microsoft web login) over pinned apps
