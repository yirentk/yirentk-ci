#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 6 ]; then
  echo "usage: $0 <release_dir> <namespace> <host_port> <expected_image> <expected_version> <expected_sha>" >&2
  exit 1
fi

release_dir="$1"
namespace="$2"
host_port="$3"
expected_image="$4"
expected_version="$5"
expected_sha="$6"

require_equal() {
  local name="$1"
  local actual="$2"
  local expected="$3"
  if [ "$actual" != "$expected" ]; then
    echo "$name must equal $expected; received $actual" >&2
    exit 1
  fi
}

require_equal namespace "$namespace" yirentk
require_equal host_port "$host_port" 29011

if [ -z "$expected_image" ]; then
  echo "expected_image is required" >&2
  exit 1
fi
if [[ ! "$expected_version" =~ ^2\.0\.0-(dev\.(0|[1-9][0-9]*)|rc\.(0|[1-9][0-9]*))$ ]]; then
  echo "expected_version must be 2.0.0-dev.N or 2.0.0-rc.N" >&2
  exit 1
fi
if [[ ! "$expected_sha" =~ ^[0-9a-f]{40}$ ]]; then
  echo "expected_sha must be a full lowercase 40-character SHA" >&2
  exit 1
fi

sudo k3s ctr images import "$release_dir/yirentk-image.tar"

kubectl apply -f "$release_dir/namespace.yaml"

if kubectl -n "$namespace" get secret yirentk-config >/dev/null 2>&1; then
  echo "preserving existing yirentk-config; runtime test configuration is not replaced by image deployment"
else
  kubectl -n "$namespace" create secret generic yirentk-config \
    --from-file="config.toml=$release_dir/config.toml" \
    --dry-run=client \
    -o yaml | kubectl apply -f -
fi

kubectl apply -f "$release_dir/pvc.yaml"
kubectl apply -f "$release_dir/service.yaml"

previous_image=$(kubectl -n "$namespace" get deployment yirentk -o 'jsonpath={.spec.template.spec.containers[?(@.name=="yirentk")].image}' 2>/dev/null || true)
deployment_touched=false

rollback_on_failure() {
  local status=$?
  trap - EXIT

  if [ "$status" -ne 0 ] && [ "$deployment_touched" = true ] && [ -n "$previous_image" ]; then
    echo "deployment failed; restoring previous Kubernetes image $previous_image" >&2
    set +e
    kubectl -n "$namespace" set image deployment/yirentk "yirentk=$previous_image"
    kubectl -n "$namespace" rollout status deployment/yirentk --timeout=240s
    set -e
  fi

  exit "$status"
}
trap rollback_on_failure EXIT

deployment_touched=true
kubectl apply -f "$release_dir/deployment.yaml"
kubectl -n "$namespace" rollout status deployment/yirentk --timeout=240s

actual_image=$(kubectl -n "$namespace" get deployment yirentk -o 'jsonpath={.spec.template.spec.containers[?(@.name=="yirentk")].image}')
actual_sha=$(kubectl -n "$namespace" get deployment yirentk -o 'jsonpath={.metadata.annotations.yirentk\.dev/source-sha}')
actual_version=$(kubectl -n "$namespace" get deployment yirentk -o 'jsonpath={.metadata.annotations.yirentk\.dev/version}')
actual_environment=$(kubectl -n "$namespace" get deployment yirentk -o 'jsonpath={.metadata.annotations.yirentk\.dev/environment}')
actual_domain=$(kubectl -n "$namespace" get deployment yirentk -o 'jsonpath={.metadata.annotations.yirentk\.dev/domain}')
actual_backend=$(kubectl -n "$namespace" get deployment yirentk -o 'jsonpath={.metadata.annotations.yirentk\.dev/backend}')

require_equal image "$actual_image" "$expected_image"
require_equal source_sha "$actual_sha" "$expected_sha"
require_equal version "$actual_version" "$expected_version"
require_equal environment "$actual_environment" test
require_equal domain "$actual_domain" yirentk.askuy.com
require_equal backend "$actual_backend" kubernetes-k3s

check_health() {
  local url="$1"
  local body
  # The application intentionally redirects plain HTTP to HTTPS. The host
  # port is the app's HTTP listener (there is no TLS terminator on 127.0.0.1),
  # so tell the app that this trusted local probe is already HTTPS instead of
  # following the redirect to an impossible local TLS endpoint. The public
  # probe uses the real HTTPS gateway and needs no forwarded header.
  local -a curl_args=(--fail --silent --show-error)
  if [[ "$url" == http://127.0.0.1:* || "$url" == https://127.0.0.1:* ]]; then
    curl_args+=(--header 'X-Forwarded-Proto: https')
  fi
  body=$(curl "${curl_args[@]}" "$url")
  python3 -c 'import json, sys; body = json.loads(sys.argv[1]); raise SystemExit(0 if body.get("ok") is True else 1)' "$body"
}

check_health "http://127.0.0.1:$host_port/api/healthz"
check_health "https://yirentk.askuy.com/api/healthz"

kubectl -n "$namespace" get pvc,pod,svc,deploy

deployment_touched=false
trap - EXIT
