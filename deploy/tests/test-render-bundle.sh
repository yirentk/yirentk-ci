#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
renderer="$repo_root/deploy/scripts/render-bundle.sh"
valid_sha=0123456789abcdef0123456789abcdef01234567
tmp_root="$(mktemp -d)"
trap 'rm -rf "$tmp_root"' EXIT

render() {
  local output_dir="$1"
  local server_host="$2"
  local source_version="$3"
  local environment="$4"
  local target_domain="$5"
  local target_host="$6"

  "$renderer" \
    "$output_dir" \
    "docker.io/library/yirentk:$valid_sha" \
    "$server_host" \
    29011 \
    test-auth-secret \
    postgres://test:test@database/yirentk \
    https://models.example.test/v1 \
    test-model-key \
    "$valid_sha" \
    "$source_version" \
    "$environment" \
    "$target_domain" \
    "$target_host" \
    kubernetes-k3s \
    yirentk
}

assert_annotation_twice() {
  local file="$1"
  local annotation="$2"
  local count
  count=$(sed 's/^[[:space:]]*//' "$file" | grep -Fxc "$annotation" || true)
  if [ "$count" -ne 2 ]; then
    echo "expected annotation twice: $annotation; found $count" >&2
    exit 1
  fi
}

assert_rejected_without_bundle() {
  local label="$1"
  shift
  local output_dir="$tmp_root/$label"
  if render "$output_dir" "$@" >/tmp/yirentk-render.out 2>/tmp/yirentk-render.err; then
    echo "$label unexpectedly passed" >&2
    exit 1
  fi
  if [ -d "$output_dir" ] && find "$output_dir" -type f -print -quit | grep -q .; then
    echo "$label wrote bundle files before rejecting input" >&2
    exit 1
  fi
}

valid_output="$tmp_root/valid"
render "$valid_output" 18.141.191.80 2.0.0-dev.0 test yirentk.askuy.com 18.141.191.80

deployment="$valid_output/deployment.yaml"
assert_annotation_twice "$deployment" 'yirentk.dev/source-sha: "0123456789abcdef0123456789abcdef01234567"'
assert_annotation_twice "$deployment" 'yirentk.dev/version: "2.0.0-dev.0"'
assert_annotation_twice "$deployment" 'yirentk.dev/environment: "test"'
assert_annotation_twice "$deployment" 'yirentk.dev/domain: "yirentk.askuy.com"'
assert_annotation_twice "$deployment" 'yirentk.dev/backend: "kubernetes-k3s"'
grep -Fq 'mountPath: /app/output' "$deployment"
grep -Fq 'subPath: output' "$deployment"
grep -Fq 'mountPath: /app/archive' "$deployment"
grep -Fq 'subPath: archive' "$deployment"

assert_rejected_without_bundle production 18.141.191.80 2.0.0-dev.0 production yirentk.askuy.com 18.141.191.80
assert_rejected_without_bundle production-domain 18.141.191.80 2.0.0-dev.0 test 11tk.papain.net 18.141.191.80
assert_rejected_without_bundle production-server 11tk.papain.net 2.0.0-dev.0 test yirentk.askuy.com 18.141.191.80
assert_rejected_without_bundle stable-1x 18.141.191.80 1.0.2 test yirentk.askuy.com 18.141.191.80

echo "render bundle tests passed"
