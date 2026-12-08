#!/usr/bin/env bash
# Download a GitHub-hosted lab archive and run ./pitm/setup.sh.
set -Eeuo pipefail
umask 077

fail() { printf '[x] %s\n' "$*" >&2; exit 1; }
info() { printf '[+] %s\n' "$*"; }
[[ $EUID -eq 0 ]] || fail "Run as root: sudo ./install.sh"

# Replace this release asset URL before publishing the installer.
PITM_ARCHIVE_URL="https://github.com/nails808/pitm/releases/latest/download/pitm.tar.gz"
[[ "$PITM_ARCHIVE_URL" != *OWNER* && "$PITM_ARCHIVE_URL" != *REPO* && "$PITM_ARCHIVE_URL" != *TAG* ]] || fail "Edit PITM_ARCHIVE_URL in install.sh"
[[ "$PITM_ARCHIVE_URL" == https://github.com/* || "$PITM_ARCHIVE_URL" == https://api.github.com/* ]] || fail "Archive URL must use HTTPS on github.com"
for cmd in curl python3; do
  command -v "$cmd" >/dev/null 2>&1 || fail "Required command not found: $cmd"
done

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/pitm-install.XXXXXXXX")"
cleanup() { rm -rf -- "$WORK_DIR"; }
trap cleanup EXIT
trap 'rc=$?; printf "[x] Installer failed at line %s (exit %s)\n" "$LINENO" "$rc" >&2; exit "$rc"' ERR

ARCHIVE="$WORK_DIR/pitm.tar.gz"
info "Downloading GitHub archive"
curl --fail --location --silent --show-error --retry 3 --retry-delay 2 \
  --proto '=https' --tlsv1.2 "$PITM_ARCHIVE_URL" --output "$ARCHIVE"

# Extract only ordinary files/directories beneath one top-level folder.
# Reject links, special files, absolute paths, and traversal paths.
mkdir "$WORK_DIR/unpacked"
TOP_DIR="$(python3 - "$ARCHIVE" "$WORK_DIR/unpacked" <<'PYEXTRACT'
import pathlib, shutil, sys, tarfile
archive = pathlib.Path(sys.argv[1])
dest = pathlib.Path(sys.argv[2]).resolve()
with tarfile.open(archive, "r:gz") as tf:
    members = tf.getmembers()
    if not members:
        raise SystemExit("archive is empty")
    roots = set()
    for m in members:
        path = pathlib.PurePosixPath(m.name)
        if path.is_absolute() or not path.parts or "." in path.parts or ".." in path.parts:
            raise SystemExit(f"unsafe archive path: {m.name!r}")
        roots.add(path.parts[0])
        if not (m.isdir() or m.isfile()):
            raise SystemExit(f"archive contains a link or special file: {m.name!r}")
    if len(roots) != 1:
        raise SystemExit("archive must contain exactly one top-level folder")
    root = next(iter(roots))
    for m in members:
        target = (dest / pathlib.PurePosixPath(m.name)).resolve()
        if not target.is_relative_to(dest):
            raise SystemExit(f"unsafe archive destination: {m.name!r}")
        if m.isdir():
            target.mkdir(parents=True, exist_ok=True)
        else:
            target.parent.mkdir(parents=True, exist_ok=True)
            source = tf.extractfile(m)
            if source is None:
                raise SystemExit(f"could not read archive member: {m.name!r}")
            with source as _:
    with target.open("wb") as output:
                shutil.copyfileobj(source, output)
            target.chmod(m.mode & 0o755)
print(root)
PYEXTRACT
)" || fail "Archive validation or extraction failed"
[[ "$TOP_DIR" == "pitm" ]] || fail "Archive top-level folder must be named pitm"
PROJECT_DIR="$WORK_DIR/unpacked/pitm"
[[ -f "$PROJECT_DIR/setup.sh" ]] || fail "./pitm/setup.sh not found in archive"

# Prefer the local deployment config beside this installer when available.
if [[ -f "$SCRIPT_DIR/config.env" ]]; then
  export PITM_CONFIG="$SCRIPT_DIR/config.env"
fi
cd "$PROJECT_DIR"
info "Starting ./pitm/setup.sh"
bash ./setup.sh
