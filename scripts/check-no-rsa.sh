#!/usr/bin/env bash
# CI guard for Dependabot alert #21 (rsa 0.9.10 — GHSA-c38w-74pg-36hr /
# CVE-2023-49092, "Marvin Attack" timing sidechannel).
#
# easyroute intentionally uses PostgreSQL/SQLite only. The sqlx "mysql"
# feature must never be enabled, and the `rsa` crate must never enter the
# active dependency tree: rsa is pulled in only by sqlx-mysql, which pins
# rsa ^0.9 (no patch on the 0.9 line; rsa >= 0.10 needs the sqlx 0.9 major
# upgrade and a higher Rust MSRV).
#
# The guard is fail-closed:
#   * any cargo execution error (including an out-of-sync Cargo.lock under
#     --locked) fails the guard — it never passes vacuously;
#   * detection matches exact package lines ("^rsa v<version>") in
#     `cargo tree --prefix none` output, never a substring grep over
#     warnings or log text.
#
# Run from the repository root, exactly as CI does:
#   bash scripts/check-no-rsa.sh
set -euo pipefail

FORBIDDEN_PACKAGES=("rsa" "sqlx-mysql")

echo "==> Resolving active dependency tree (cargo tree --locked --all-features --target all)..."
if ! TREE_OUTPUT="$(cargo tree --locked --all-features --target all --prefix none)"; then
  echo "::error::'cargo tree' failed; this guard fails closed on cargo execution errors." >&2
  exit 1
fi

FAILED=0
for PKG in "${FORBIDDEN_PACKAGES[@]}"; do
  # Exact package-line match on `name vX.Y.Z` lines; '|| true' because
  # grep exits 1 when there is no match (the desired outcome).
  MATCHES="$(printf '%s\n' "$TREE_OUTPUT" | grep -E "^${PKG} v[0-9]" || true)"
  if [ -n "$MATCHES" ]; then
    echo "::error::Forbidden crate '${PKG}' detected in the active dependency tree:" >&2
    printf '%s\n' "$MATCHES" >&2
    FAILED=1
  fi
done

if [ "$FAILED" -ne 0 ]; then
  cat >&2 <<'EOF'
::error::Dependency-tree guard failed (Dependabot alert #21, GHSA-c38w-74pg-36hr).
easyroute uses postgres/sqlite only:
  * do not enable the sqlx "mysql" feature (it activates sqlx-mysql -> rsa ^0.9);
  * do not add `rsa`, or any crate that depends on it, to the dependency tree.
The rsa 0.9.x line has no patched release; rsa >= 0.10 requires the sqlx 0.9
major upgrade and a higher Rust MSRV. See PR #115 for context.
EOF
  exit 1
fi

echo "==> OK: none of [${FORBIDDEN_PACKAGES[*]}] is present in the active dependency tree."
