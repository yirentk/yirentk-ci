#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 10 ]; then
  echo "usage: $0 <source_repo> <source_ref> <source_sha> <source_version> <environment> <target_domain> <target_host> <backend> <namespace> <host_port>" >&2
  exit 1
fi

source_repo="$1"
source_ref="$2"
source_sha="$3"
source_version="$4"
environment="$5"
target_domain="$6"
target_host="$7"
backend="$8"
namespace="$9"
host_port="${10}"

require_equal() {
  local name="$1"
  local actual="$2"
  local expected="$3"
  if [ "$actual" != "$expected" ]; then
    echo "$name must equal $expected; received $actual" >&2
    exit 1
  fi
}

require_equal source_repo "$source_repo" yirentk/yirentk
require_equal source_ref "$source_ref" refs/heads/develop/2.x
require_equal environment "$environment" test
require_equal target_domain "$target_domain" yirentk.askuy.com
require_equal target_host "$target_host" 18.141.191.80
require_equal backend "$backend" kubernetes-k3s
require_equal namespace "$namespace" yirentk
require_equal host_port "$host_port" 29011

if [[ ! "$source_sha" =~ ^[0-9a-f]{40}$ ]]; then
  echo "source_sha must be a full lowercase 40-character SHA" >&2
  exit 1
fi
if [[ ! "$source_version" =~ ^2\.0\.0-(dev\.(0|[1-9][0-9]*)|rc\.(0|[1-9][0-9]*))$ ]]; then
  echo "source_version must be 2.0.0-dev.N or 2.0.0-rc.N" >&2
  exit 1
fi

printf 'source contract accepted: ref=%s sha=%s version=%s environment=%s domain=%s\n' \
  "$source_ref" "$source_sha" "$source_version" "$environment" "$target_domain"
