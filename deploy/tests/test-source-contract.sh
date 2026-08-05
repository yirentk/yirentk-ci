#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
gate="$repo_root/deploy/scripts/verify-source-contract.sh"
valid_sha=0123456789abcdef0123456789abcdef01234567

run_valid() {
  "$gate" \
    yirentk/yirentk \
    refs/heads/develop/2.x \
    "$valid_sha" \
    2.0.0-dev.0 \
    test \
    yirentk.askuy.com \
    18.141.191.80 \
    kubernetes-k3s \
    yirentk \
    29011
}

expect_failure() {
  local label="$1"
  shift
  if "$gate" "$@" >/tmp/yirentk-contract.out 2>/tmp/yirentk-contract.err; then
    echo "$label unexpectedly passed" >&2
    exit 1
  fi
}

run_valid
"$gate" yirentk/yirentk refs/heads/develop/2.x "$valid_sha" 2.0.0-rc.0 test yirentk.askuy.com 18.141.191.80 kubernetes-k3s yirentk 29011

expect_failure production-target yirentk/yirentk refs/heads/develop/2.x "$valid_sha" 2.0.0-dev.0 production 11tk.papain.net 121.37.40.8 windows-bluegreen yirentk 29011
expect_failure main-ref yirentk/yirentk refs/heads/main "$valid_sha" 2.0.0-dev.0 test yirentk.askuy.com 18.141.191.80 kubernetes-k3s yirentk 29011
expect_failure release-ref yirentk/yirentk refs/heads/release/1.x "$valid_sha" 1.0.2 test yirentk.askuy.com 18.141.191.80 kubernetes-k3s yirentk 29011
expect_failure stable-2x yirentk/yirentk refs/heads/develop/2.x "$valid_sha" 2.0.0 test yirentk.askuy.com 18.141.191.80 kubernetes-k3s yirentk 29011
expect_failure wrong-domain yirentk/yirentk refs/heads/develop/2.x "$valid_sha" 2.0.0-dev.0 test 11tk.papain.net 18.141.191.80 kubernetes-k3s yirentk 29011
expect_failure wrong-host yirentk/yirentk refs/heads/develop/2.x "$valid_sha" 2.0.0-dev.0 test yirentk.askuy.com 121.37.40.8 kubernetes-k3s yirentk 29011
expect_failure wrong-backend yirentk/yirentk refs/heads/develop/2.x "$valid_sha" 2.0.0-dev.0 test yirentk.askuy.com 18.141.191.80 windows-bluegreen yirentk 29011
expect_failure wrong-namespace yirentk/yirentk refs/heads/develop/2.x "$valid_sha" 2.0.0-dev.0 test yirentk.askuy.com 18.141.191.80 kubernetes-k3s production 29011
expect_failure wrong-port yirentk/yirentk refs/heads/develop/2.x "$valid_sha" 2.0.0-dev.0 test yirentk.askuy.com 18.141.191.80 kubernetes-k3s yirentk 18081
expect_failure short-sha yirentk/yirentk refs/heads/develop/2.x deadbeef 2.0.0-dev.0 test yirentk.askuy.com 18.141.191.80 kubernetes-k3s yirentk 29011

echo "source contract tests passed"
