#!/usr/bin/env bash
# Integration check with synthetic data in an isolated directory.
set -euo pipefail
publisher=deploy/memora-publish-apk
sandbox=$(mktemp -d)
export MEMORA_APK_ROOT="$sandbox/public" MEMORA_APK_INCOMING="$sandbox/staging"
# The runner discards the temporary sandbox with the job.
publish() { bash "$publisher" "$@"; }
stage() {
  local v=$1 code=$2 src="$MEMORA_APK_INCOMING/$1"
  printf 'test data %s' "$v" > "$src/app-release.apk"
  hash=$(sha256sum "$src/app-release.apk" | cut -d' ' -f1)
  size=$(stat -c%s "$src/app-release.apk")
  cat > "$src/latest.json" <<EOF
{"schemaVersion":1,"platform":"android","channel":"stable","version":"$v","versionCode":$code,
"size":$size,"sha256":"$hash","serverUrl":"https://api.memora.wang/downloads/android/releases/v$v/Memora-v$v.apk",
"githubUrl":"https://github.com/JasonZhang453625/Article-Hub/releases/download/v$v/app-release.apk"}
EOF
}
publish prepare 1.0.0
stage 1.0.0 10000
publish verify 1.0.0 "$hash" "$size"
publish activate 1.0.0 "$hash" "$size"
publish prepare 1.0.1
seed="$MEMORA_APK_INCOMING/1.0.1/app-release.apk"
cmp "$MEMORA_APK_ROOT/latest.apk" "$seed"
[[ ! "$seed" -ef "$MEMORA_APK_ROOT/latest.apk" ]]
printf partial > "$seed"
publish prepare 1.0.1
[[ $(cat "$seed") == partial ]]
stage 1.0.1 10001
if publish activate 1.0.1 "$hash" 1; then exit 1; fi
[[ $(cat "$MEMORA_APK_ROOT/latest.apk") == 'test data 1.0.0' ]]
publish activate 1.0.1 "$hash" "$size"
if publish prepare 1.0.0; then exit 1; fi
[[ $(cat "$MEMORA_APK_ROOT/latest.apk") == 'test data 1.0.1' ]]
echo 'Publisher checks passed'
