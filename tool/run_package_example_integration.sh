#!/usr/bin/env bash
# Runs a package example app's integration tests in headless Chrome.
set -euo pipefail
example=$(cd "$1" && pwd)
tmp=$(mktemp -d)
driver_pid=

cleanup() {
  if [ -n "$driver_pid" ]; then
    kill "$driver_pid" 2>/dev/null || true
    wait "$driver_pid" 2>/dev/null || true
  fi
  rm -rf "$tmp"
}
trap cleanup EXIT

driver=$(command -v chromedriver || true)
if command -v google-chrome >/dev/null 2>&1; then
  chrome_version=$(google-chrome --version | awk '{print $3}')
  driver_version=
  if [ -n "$driver" ]; then
    driver_version=$("$driver" --version | awk '{print $2}')
  fi
  chrome_major=$(echo "$chrome_version" | cut -d. -f1)
  driver_major=$(echo "$driver_version" | cut -d. -f1)
  if [ "$chrome_major" != "$driver_major" ]; then
    driver_version=$(curl -fsSL --retry 3 "https://googlechromelabs.github.io/chrome-for-testing/LATEST_RELEASE_$chrome_major")
    curl -fsSL --retry 3 -o "$tmp/chromedriver.zip" "https://storage.googleapis.com/chrome-for-testing-public/$driver_version/linux64/chromedriver-linux64.zip"
    unzip -q "$tmp/chromedriver.zip" -d "$tmp"
    driver="$tmp/chromedriver-linux64/chromedriver"
    chmod +x "$driver"
  fi
fi
if [ -z "$driver" ]; then
  echo "No ChromeDriver available." >&2
  exit 1
fi

"$driver" --port=4444 > "$tmp/chromedriver.log" 2>&1 &
driver_pid=$!
ready=false
for _ in $(seq 1 30); do
  if curl -fsS http://127.0.0.1:4444/status >/dev/null 2>&1; then
    ready=true
    break
  fi
  sleep 1
done
if [ "$ready" != true ]; then
  cat "$tmp/chromedriver.log" >&2
  exit 1
fi

cd "$example"
for test_file in integration_test/*_test.dart; do
  echo "== $example/$test_file"
  flutter drive --no-pub --driver=test_driver/integration_test.dart --target="$test_file" -d web-server --browser-name chrome --headless
done
