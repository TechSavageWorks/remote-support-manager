#!/usr/bin/env bash
# Quick core checks: the gate for every pull request and every release
# (owner's rule, 2026-12-06: quicker releases with fewer tests). About a
# minute. The full suite (race detector, end-to-end test, Windows runner
# build and smoke test) runs nightly in .github/workflows/nightly.yml.
#
#   bash scripts/quick-check.sh
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/check-root.sh
test -z "$(gofmt -l .)" || { gofmt -l .; exit 1; }
go vet ./...
# Windows compiles (the Windows-only code is not covered by the Linux tests).
GOOS=windows go build -o /dev/null ./...
# Unit tests for every package except the slow end-to-end test, no race detector.
go test -count=1 $(go list ./... | grep -v /tests/e2e)
# Launch: the server starts and reports its version.
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
go build -o "$tmp/rsm-server" ./cmd/rsm-server
"$tmp/rsm-server" version
echo "quick-check: OK"
