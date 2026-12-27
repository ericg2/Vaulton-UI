#!/usr/bin/env bash
# Runs Flutter static analysis and the default widget/unit test suite.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"
flutter analyze --no-fatal-infos
flutter test --concurrency="${VAULTON_FLUTTER_CONCURRENCY:-4}" --timeout 1m
