#!/usr/bin/env bash
set -euo pipefail
umask 077
dir=$(mktemp -d)
trap 'rm -f "$dir/upload.jks" "$dir/key.properties" "$dir/aligned.apk"; rmdir "$dir"' EXIT
tools=$(find "$ANDROID_HOME/build-tools" -mindepth 1 -maxdepth 1 -type d -name '[0-9]*' | sort -V | tail -1)
if [[ "$1" == --test ]]; then
  # Exercise the same signing path in CI with an ephemeral non-production key.
  pass=$(openssl rand -hex 18)
  export pass
  keytool -genkeypair -alias check -dname CN=CI -keyalg RSA -validity 1 \
    -keystore "$dir/upload.jks" -storepass:env pass -keypass:env pass
  printf 'keyAlias=check\nstorePassword=%s\nkeyPassword=%s\n' "$pass" "$pass" > "$dir/key.properties"
  unset pass
  shift
  cert=''
else
  printf %s "${KEYSTORE_B64:?}" | base64 -d > "$dir/upload.jks"
  printf %s "${KEY_PROPERTIES_B64:?}" | base64 -d > "$dir/key.properties"
  unset KEYSTORE_B64 KEY_PROPERTIES_B64
  cert=41eb0e7f964d4a527705c8155b73023075ca0936023c72b683a22eb9be156daf
fi
mkdir -p signed
"$tools/zipalign" -P 16 -f 4 "$1" "$dir/aligned.apk"
java deploy/SignApk.java "$tools/apksigner" "$dir" "$dir/aligned.apk" signed/app-release.apk
result=$("$tools/apksigner" verify --print-certs signed/app-release.apk)
if [[ -n "$cert" ]]; then
  [[ $(awk '/^Signer #[0-9]+ certificate SHA-256 digest:/ {print $NF}' <<<"$result") == "$cert" ]]
fi
badging=$("$tools/aapt" dump badging signed/app-release.apk)
grep -Fq "package: name='com.passagesapp.passages_aggregation_app' versionCode='$3' versionName='$2'" <<<"$badging"
echo 'APK signature, package and version verified'
