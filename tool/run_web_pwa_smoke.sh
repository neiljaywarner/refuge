#!/usr/bin/env bash
# One-command read-only Belong V1 web/PWA smoke suite (#1166).
#
# Builds Flutter web (unless --build-dir / --skip-build / --url is given),
# serves the bundle on 127.0.0.1, and checks desktop + mobile PWA viewports.
# Never targets production hosting and never signs in, registers, or posts.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

BUILD_DIR="build/web"
PORT=""
TARGET_URL=""
ARTIFACT_DIR="scratch/web-pwa-smoke"
SKIP_BUILD=0
SELF_TEST=0
ALLOW_REMOTE=0

usage() {
  cat <<'EOF'
Usage: tool/run_web_pwa_smoke.sh [options]

  --build-dir DIR       Use an existing Flutter web bundle (skips rebuild if present)
  --skip-build          Do not run flutter build web
  --port PORT           Local serve port (default: ephemeral free port)
  --url URL             Check an already-served origin. Loopback by default.
                        Non-loopback requires this flag and must not be production.
  --artifact-dir DIR    Screenshot/report directory (default: scratch/web-pwa-smoke)
  --self-test           Run host-guard unit checks and exit
  -h, --help            Show this help

Production hostnames such as belongonthespectrum.web.app are always refused.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --build-dir)
      BUILD_DIR="${2:?--build-dir requires a directory}"
      SKIP_BUILD=1
      shift 2
      ;;
    --skip-build)
      SKIP_BUILD=1
      shift
      ;;
    --port)
      PORT="${2:?--port requires a value}"
      shift 2
      ;;
    --url)
      TARGET_URL="${2:?--url requires a value}"
      ALLOW_REMOTE=1
      shift 2
      ;;
    --artifact-dir)
      ARTIFACT_DIR="${2:?--artifact-dir requires a directory}"
      shift 2
      ;;
    --self-test)
      SELF_TEST=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

need_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Required command not found: $1" >&2
    exit 2
  fi
}

need_cmd node
need_cmd npm
need_cmd python3

SMOKE_DIR="$ROOT/tool/web_pwa_smoke"

if [[ "$SELF_TEST" -eq 1 ]]; then
  node --test "$SMOKE_DIR/host_guard.test.mjs" "$SMOKE_DIR/smoke.test.mjs"
  set +e
  PROD_OUTPUT="$(node "$SMOKE_DIR/smoke.mjs" --url "https://belongonthespectrum.web.app/" --allow-remote 2>&1)"
  PROD_STATUS=$?
  set -e
  if [[ "$PROD_STATUS" -eq 0 ]]; then
    echo "Self-test failed: production URL was not refused." >&2
    printf '%s\n' "$PROD_OUTPUT" >&2
    exit 1
  fi
  if [[ "$PROD_OUTPUT" != *"Refusing production hostname"* ]]; then
    echo "Self-test failed: production refusal diagnostic missing." >&2
    printf '%s\n' "$PROD_OUTPUT" >&2
    exit 1
  fi
  echo "Self-test passed: production hosting is refused."
  exit 0
fi

if [[ ! -d "$SMOKE_DIR/node_modules/playwright" ]]; then
  echo "Installing pinned Playwright dependencies..."
  if [[ -f "$SMOKE_DIR/package-lock.json" ]]; then
    npm ci --prefix "$SMOKE_DIR"
  else
    npm install --prefix "$SMOKE_DIR"
  fi
fi

browser_available() {
  (
    cd "$SMOKE_DIR"
    node --input-type=module -e '
      import { chromium } from "playwright";
      const args = ["--no-sandbox", "--disable-dev-shm-usage"];
      try {
        const bundled = await chromium.launch({ headless: true, args });
        await bundled.close();
        process.exit(0);
      } catch {
        try {
          const chrome = await chromium.launch({ headless: true, channel: "chrome", args });
          await chrome.close();
          process.exit(0);
        } catch {
          process.exit(1);
        }
      }
    '
  )
}

SERVER_PID=""
cleanup() {
  if [[ -n "${SERVER_PID}" ]]; then
    kill "$SERVER_PID" >/dev/null 2>&1 || true
    wait "$SERVER_PID" >/dev/null 2>&1 || true
    SERVER_PID=""
  fi
}
trap cleanup EXIT INT TERM

pick_port() {
  python3 - <<'PY'
import socket
sock = socket.socket()
sock.bind(("127.0.0.1", 0))
print(sock.getsockname()[1])
sock.close()
PY
}

wait_for_http() {
  local url="$1"
  local token="$2"
  local pid="$3"
  python3 - "$url" "$token" "$pid" <<'PY'
import os, sys, time, urllib.request
url, token, pid_text = sys.argv[1], sys.argv[2], sys.argv[3]
pid = int(pid_text)
deadline = time.time() + 30
last_error = None
while time.time() < deadline:
    try:
        os.kill(pid, 0)
    except OSError:
        print(f"Smoke server pid {pid} exited before becoming ready.", file=sys.stderr)
        sys.exit(1)
    try:
        with urllib.request.urlopen(url, timeout=2) as response:
            header = response.headers.get("X-Smoke-Server-Token")
            if response.status == 200 and header == token:
                sys.exit(0)
            last_error = f"status={response.status} token_match={header == token}"
    except Exception as error:  # noqa: BLE001 - wait loop reports the last error
        last_error = error
    time.sleep(0.2)
print(f"Timed out waiting for owned smoke server at {url}: {last_error}", file=sys.stderr)
sys.exit(1)
PY
}

if [[ -n "$TARGET_URL" ]]; then
  node --input-type=module -e '
    import { assertSafeSmokeUrl } from "./tool/web_pwa_smoke/host_guard.mjs";
    assertSafeSmokeUrl(process.argv[1], { allowRemote: true });
  ' "$TARGET_URL"
else
  if [[ "$SKIP_BUILD" -eq 0 ]]; then
    need_cmd flutter
    echo "Building Flutter web locally..."
    flutter build web --release
    BUILD_DIR="build/web"
  fi
  if [[ ! -f "$BUILD_DIR/index.html" ]]; then
    echo "Missing $BUILD_DIR/index.html. Run flutter build web or pass --build-dir." >&2
    exit 2
  fi
  if [[ -z "$PORT" ]]; then
    PORT="$(pick_port)"
  fi
  echo "Serving $BUILD_DIR on http://127.0.0.1:${PORT}"
  SERVER_TOKEN="$(python3 -c 'import secrets; print(secrets.token_hex(16))')"
  python3 - "$PORT" "$BUILD_DIR" "$SERVER_TOKEN" <<'PY' >/tmp/refuge-web-pwa-smoke-server.log 2>&1 &
import http.server
import sys

port = int(sys.argv[1])
directory = sys.argv[2]
token = sys.argv[3]

class SmokeHandler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=directory, **kwargs)

    def end_headers(self):
        self.send_header("X-Smoke-Server-Token", token)
        super().end_headers()

    def log_message(self, format, *args):
        sys.stderr.write("%s - %s\n" % (self.address_string(), format % args))

try:
    server = http.server.ThreadingHTTPServer(("127.0.0.1", port), SmokeHandler)
except OSError as error:
    print(f"Smoke server failed to bind 127.0.0.1:{port}: {error}", file=sys.stderr)
    sys.exit(1)
server.serve_forever()
PY
  SERVER_PID="$!"
  TARGET_URL="http://127.0.0.1:${PORT}/"
  wait_for_http "$TARGET_URL" "$SERVER_TOKEN" "$SERVER_PID"
fi

if [[ "$ARTIFACT_DIR" != /* ]]; then
  ARTIFACT_DIR="$ROOT/$ARTIFACT_DIR"
fi
mkdir -p "$ARTIFACT_DIR"

if ! browser_available; then
  echo "Installing Playwright Chromium..."
  (cd "$SMOKE_DIR" && npx playwright install chromium)
fi

SMOKE_ARGS=(--url "$TARGET_URL" --artifact-dir "$ARTIFACT_DIR")
if [[ "$ALLOW_REMOTE" -eq 1 ]]; then
  SMOKE_ARGS+=(--allow-remote)
fi

set +e
(
  cd "$SMOKE_DIR"
  node smoke.mjs "${SMOKE_ARGS[@]}"
)
STATUS=$?
set -e
exit "$STATUS"
