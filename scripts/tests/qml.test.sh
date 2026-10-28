#!/usr/bin/env bash
# Unit tests for the pure JS helpers (scripts/tests/tst_*.qml) with Qt's qmltestrunner.
# Quickshell modules do not load there, so these cover Components/*.js only.
# Run: bash scripts/tests/qml.test.sh
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# Fedora ships it outside PATH, next to qmllint (package qt6-qtdeclarative-devel).
RUNNER="${QMLTESTRUNNER:-$(command -v qmltestrunner || echo /usr/lib64/qt6/bin/qmltestrunner)}"
[[ -x "$RUNNER" ]] || { echo "qmltestrunner not found at $RUNNER (install qt6-qtdeclarative-devel)" >&2; exit 1; }

QT_QPA_PLATFORM=offscreen "$RUNNER" -input "$ROOT/scripts/tests"
