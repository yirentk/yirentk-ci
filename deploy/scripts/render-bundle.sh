#!/usr/bin/env bash

set -euo pipefail

if [ "$#" -ne 15 ]; then
  echo "usage: $0 <release_dir> <image_ref> <server_host> <host_port> <auth_secret> <database_dsn> <model_base_url> <model_api_key> <source_sha> <source_version> <environment> <target_domain> <target_host> <backend> <namespace>" >&2
  exit 1
fi

release_dir="$1"
image_ref="$2"
server_host="$3"
host_port="$4"
auth_secret="$5"
database_dsn="$6"
model_base_url="$7"
model_api_key="$8"
source_sha="$9"
source_version="${10}"
environment="${11}"
target_domain="${12}"
target_host="${13}"
backend="${14}"
namespace="${15}"

script_root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

"${script_root}/verify-source-contract.sh" \
  yirentk/yirentk \
  refs/heads/develop/2.x \
  "$source_sha" \
  "$source_version" \
  "$environment" \
  "$target_domain" \
  "$target_host" \
  "$backend" \
  "$namespace" \
  "$host_port"

if [ "$server_host" != "$target_host" ]; then
  echo "server_host must equal fixed target_host $target_host; received $server_host" >&2
  exit 1
fi

reject_placeholder_secret() {
  local name="$1"
  local value="$2"
  local normalized
  normalized="$(printf '%s' "$value" | tr '[:upper:]' '[:lower:]')"

  case "$normalized" in
    *placeholder*|*replace-with*|*your-api-key*)
      echo "${name} is still a placeholder; configure the real GitHub secret before deploying" >&2
      exit 1
      ;;
  esac
}

reject_placeholder_secret "AUTH_SECRET" "${auth_secret}"
reject_placeholder_secret "MODEL_API_KEY" "${model_api_key}"

template_root="$(cd "${script_root}/.." && pwd -P)/k8s"

mkdir -p "${release_dir}"

cp "${template_root}/namespace.yaml" "${release_dir}/namespace.yaml"
cp "${template_root}/pvc.yaml" "${release_dir}/pvc.yaml"
cp "${template_root}/service.yaml" "${release_dir}/service.yaml"
cp "${script_root}/remote-apply.sh" "${release_dir}/remote-apply.sh"
chmod +x "${release_dir}/remote-apply.sh"

sed \
  -e "s|__IMAGE__|${image_ref}|g" \
  -e "s|__HOST_PORT__|${host_port}|g" \
  -e "s|__SOURCE_SHA__|${source_sha}|g" \
  -e "s|__SOURCE_VERSION__|${source_version}|g" \
  -e "s|__ENVIRONMENT__|${environment}|g" \
  -e "s|__TARGET_DOMAIN__|${target_domain}|g" \
  -e "s|__BACKEND__|${backend}|g" \
  "${template_root}/deployment.yaml.tmpl" > "${release_dir}/deployment.yaml"

sed \
  -e "s|__SERVER_HOST__|${server_host}|g" \
  -e "s|__HOST_PORT__|${host_port}|g" \
  -e "s|__AUTH_SECRET__|${auth_secret}|g" \
  -e "s|__DATABASE_DSN__|${database_dsn}|g" \
  -e "s|__MODEL_BASE_URL__|${model_base_url}|g" \
  -e "s|__MODEL_API_KEY__|${model_api_key}|g" \
  "${template_root}/config.toml.tmpl" > "${release_dir}/config.toml"
