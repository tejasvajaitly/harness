#!/bin/sh
# Optional manual run: SRCROOT=$(pwd) CONFIGURATION=Debug ./scripts/set-dev-api-host.sh
# Xcode runs the same logic inline in the "Set Dev API Host" build phase (sandbox-safe).
# Writes harness/Support/HarnessAPIHost.generated.swift with this Mac's LAN IP for device debugging.
set -e
OUT="${SRCROOT}/harness/Support/HarnessAPIHost.generated.swift"
HOST="127.0.0.1"
if [ "${CONFIGURATION}" = "Debug" ]; then
  for IFACE in en0 en1; do
    CANDIDATE=$(ipconfig getifaddr "${IFACE}" 2>/dev/null || true)
    if [ -n "${CANDIDATE}" ]; then
      HOST="${CANDIDATE}"
      break
    fi
  done
fi
cat > "${OUT}" <<EOF
// Generated at build time by scripts/set-dev-api-host.sh — do not edit.
import Foundation

enum HarnessAPIHost {
    /// Injected Mac LAN address for Debug device builds (from ipconfig).
    static let developmentBaseURL = "http://${HOST}:3000"
}
EOF
