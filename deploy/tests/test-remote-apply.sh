#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
remote_apply="$repo_root/deploy/scripts/remote-apply.sh"
expected_sha=0123456789abcdef0123456789abcdef01234567
expected_version=2.0.0-dev.0
expected_image="docker.io/library/yirentk:$expected_sha"
previous_image=docker.io/library/yirentk:previous
tmp_root="$(mktemp -d)"
trap 'rm -rf "$tmp_root"' EXIT

release_dir="$tmp_root/release"
mkdir -p "$release_dir"
for file in yirentk-image.tar config.toml namespace.yaml pvc.yaml service.yaml deployment.yaml; do
  : > "$release_dir/$file"
done

mock_bin="$tmp_root/bin"
mkdir -p "$mock_bin"

write_mock() {
  local name="$1"
  local body="$2"
  printf '#!/usr/bin/env bash\nset -euo pipefail\n%s\n' "$body" > "$mock_bin/$name"
  chmod +x "$mock_bin/$name"
}

write_mock sudo '
printf "sudo %s\n" "$*" >> "$MOCK_LOG"
"$@"
'

write_mock k3s '
printf "k3s %s\n" "$*" >> "$MOCK_LOG"
'

write_mock curl '
printf "curl %s\n" "$*" >> "$MOCK_LOG"
printf "{\"ok\":true}\n"
'

write_mock kubectl '
printf "kubectl %s\n" "$*" >> "$MOCK_LOG"

args="$*"
if [[ "$args" == *"get secret yirentk-config"* ]]; then
  if [ "${MOCK_CONFIG_EXISTS:-1}" == "1" ]; then
    exit 0
  fi
  exit 1
fi
if [[ "$args" == *"create secret generic"* ]]; then
  printf "apiVersion: v1\nkind: Secret\n"
  exit 0
fi

if [[ "$args" == *"get deployment yirentk"* && "$args" == *"containers"*"image"* ]]; then
  count_file="$MOCK_STATE/image-get-count"
  count=0
  [ ! -f "$count_file" ] || count=$(<"$count_file")
  count=$((count + 1))
  printf "%s" "$count" > "$count_file"
  if [ "$count" -eq 1 ]; then
    printf "%s" "$PREVIOUS_IMAGE"
  else
    printf "%s" "$EXPECTED_IMAGE"
  fi
  exit 0
fi

if [[ "$args" == *"get deployment yirentk"* && "$args" == *"jsonpath={.metadata.annotations.yirentk\\.dev/source-sha}"* ]]; then
  printf "%s" "$EXPECTED_SHA"
  exit 0
fi
if [[ "$args" == *"get deployment yirentk"* && "$args" == *"jsonpath={.metadata.annotations.yirentk\\.dev/version}"* ]]; then
  printf "%s" "$EXPECTED_VERSION"
  exit 0
fi
if [[ "$args" == *"get deployment yirentk"* && "$args" == *"jsonpath={.metadata.annotations.yirentk\\.dev/environment}"* ]]; then
  printf "test"
  exit 0
fi
if [[ "$args" == *"get deployment yirentk"* && "$args" == *"jsonpath={.metadata.annotations.yirentk\\.dev/domain}"* ]]; then
  printf "yirentk.askuy.com"
  exit 0
fi
if [[ "$args" == *"get deployment yirentk"* && "$args" == *"jsonpath={.metadata.annotations.yirentk\\.dev/backend}"* ]]; then
  printf "kubernetes-k3s"
  exit 0
fi

if [[ "$args" == *"set image deployment/yirentk"* ]]; then
  : > "$MOCK_STATE/rollback-started"
  exit 0
fi

if [[ "$args" == *"rollout status"* && "${MOCK_ROLLOUT_FAIL:-0}" == "1" && ! -f "$MOCK_STATE/rollback-started" ]]; then
  exit 1
fi
'

run_case() {
  local case_name="$1"
  local rollout_fail="$2"
  local state_dir="$tmp_root/state-$case_name"
  local log_file="$tmp_root/$case_name.log"
  mkdir -p "$state_dir"
  : > "$log_file"

  PATH="$mock_bin:$PATH" \
    MOCK_LOG="$log_file" \
    MOCK_STATE="$state_dir" \
    MOCK_ROLLOUT_FAIL="$rollout_fail" \
    MOCK_CONFIG_EXISTS=1 \
    PREVIOUS_IMAGE="$previous_image" \
    EXPECTED_IMAGE="$expected_image" \
    EXPECTED_SHA="$expected_sha" \
    EXPECTED_VERSION="$expected_version" \
    "$remote_apply" \
      "$release_dir" \
      yirentk \
      29011 \
      "$expected_image" \
      "$expected_version" \
      "$expected_sha"
}

success_log="$tmp_root/success.log"
run_case success 0
if grep -Fq "create secret generic yirentk-config" "$success_log"; then
  echo "existing runtime config was unexpectedly replaced" >&2
  exit 1
fi
if grep -Fq "set image deployment/yirentk" "$success_log"; then
  echo "successful rollout unexpectedly invoked rollback" >&2
  exit 1
fi
grep -Fq "curl --fail --silent --show-error --header X-Forwarded-Proto: https http://127.0.0.1:29011/api/healthz" "$success_log"
grep -Fq "curl --fail --silent --show-error https://yirentk.askuy.com/api/healthz" "$success_log"

failure_log="$tmp_root/failure.log"
if run_case failure 1; then
  echo "failed rollout unexpectedly succeeded" >&2
  exit 1
fi
grep -Fq "set image deployment/yirentk yirentk=$previous_image" "$failure_log"
rollout_count=$(grep -Fc "rollout status deployment/yirentk" "$failure_log")
if [ "$rollout_count" -ne 2 ]; then
  echo "expected failed rollout and rollback rollout checks; found $rollout_count" >&2
  exit 1
fi

if grep -Eqi 'windows|iis|powershell|deploy-bluegreen|121\.37\.40\.8|11tk\.papain\.net' "$failure_log"; then
  echo "rollback log contains a forbidden production operation" >&2
  exit 1
fi

echo "remote apply tests passed"
