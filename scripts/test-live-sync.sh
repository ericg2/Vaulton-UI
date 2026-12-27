#!/usr/bin/env bash
# Opt-in live sync check against a disposable Vaulton backend.
set -euo pipefail
if [[ -z "${VAULTON_TEST_PASSWORD:-}" || -z "${VAULTON_TEST_POINT_ID:-}" ]]; then
  echo "Set VAULTON_TEST_PASSWORD and VAULTON_TEST_POINT_ID to a disposable backend before running this opt-in check." >&2
  exit 2
fi
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
flutter test test_integration/sync_live_backend_test.dart
