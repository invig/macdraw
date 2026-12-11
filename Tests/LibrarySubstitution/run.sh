#!/bin/bash
# Runs the library-substitution tests against the app sources.
# The tests fail until the allow check rejects a library URL whose resolved
# path leaves /excalidraw/excalidraw-libraries/, including after a redirect.
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$(cd ../.. && pwd)"
export PATH="${HOME}/swift/usr/bin:${PATH}"

WORK="$(mktemp -d)"
cleanup() {
  if [[ -n "${SERVER_PID:-}" ]]; then
    sudo kill "${SERVER_PID}" 2>/dev/null || true
    wait "${SERVER_PID}" 2>/dev/null || true
  fi
  if [[ -n "$(sudo lsof -t -iTCP:443 -sTCP:LISTEN 2>/dev/null || true)" ]]; then
    sudo kill $(sudo lsof -t -iTCP:443 -sTCP:LISTEN) 2>/dev/null || true
  fi
  if [[ -f "${WORK}/hosts.bak" ]]; then
    sudo cp "${WORK}/hosts.bak" /etc/hosts
  fi
  if [[ -f "${WORK}/nsswitch.bak" ]]; then
    sudo cp "${WORK}/nsswitch.bak" /etc/nsswitch.conf
  fi
  rm -rf "${WORK}"
}
trap cleanup EXIT

rm -rf AppSources
mkdir -p AppSources
for f in LibraryImporter.swift ExcalidrawDocument.swift LibraryStore.swift BundleSchemeHandler.swift; do
  cp "${ROOT}/App/Sources/${f}" "AppSources/${f}"
done

openssl req -x509 -newkey rsa:2048 -keyout "${WORK}/key.pem" -out "${WORK}/cert.pem" -days 2 -nodes \
  -subj "/CN=raw.githubusercontent.com" \
  -addext "subjectAltName=DNS:raw.githubusercontent.com,DNS:evil.test" >/dev/null 2>&1
sudo cp "${WORK}/cert.pem" /usr/local/share/ca-certificates/macdraw-library-substitution.crt
sudo update-ca-certificates >/dev/null

cp /etc/hosts "${WORK}/hosts.bak"
cp /etc/nsswitch.conf "${WORK}/nsswitch.bak"
sudo python3 - "${WORK}" << 'PY'
import pathlib, sys
work = pathlib.Path(sys.argv[1])
hosts = pathlib.Path("/etc/hosts").read_text().splitlines()
kept = [line for line in hosts if "raw.githubusercontent.com" not in line and "evil.test" not in line]
kept.append("127.0.0.1 raw.githubusercontent.com evil.test")
pathlib.Path("/etc/hosts").write_text("\n".join(kept) + "\n")
nss = pathlib.Path("/etc/nsswitch.conf").read_text().splitlines()
out = []
for line in nss:
    if line.startswith("hosts:"):
        out.append("hosts: files")
    else:
        out.append(line)
pathlib.Path("/etc/nsswitch.conf").write_text("\n".join(out) + "\n")
PY

if [[ -n "$(sudo lsof -t -iTCP:443 -sTCP:LISTEN 2>/dev/null || true)" ]]; then
  sudo kill $(sudo lsof -t -iTCP:443 -sTCP:LISTEN) 2>/dev/null || true
  sleep 0.2
fi
sudo python3 "$(pwd)/fake_github.py" "${WORK}/cert.pem" "${WORK}/key.pem" >"${WORK}/server.log" 2>&1 &
SERVER_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if grep -q listening "${WORK}/server.log" 2>/dev/null; then
    break
  fi
  sleep 0.2
done
if ! grep -q listening "${WORK}/server.log"; then
  cat "${WORK}/server.log" >&2
  exit 1
fi

swift test --package-path "$(pwd)"
