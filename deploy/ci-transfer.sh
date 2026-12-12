#!/usr/bin/env bash
# Production transport. The CI identity cannot update the installed publisher.
set -euo pipefail
umask 077
tmp=$(mktemp -d)
trap 'rm -f "$tmp/key" "$tmp/known_hosts"; rmdir "$tmp"' EXIT
printf '%s\n' "${DEPLOY_SSH_KEY:?}" > "$tmp/key"
printf '%s\n' "${DEPLOY_KNOWN_HOSTS:?}" > "$tmp/known_hosts"
unset DEPLOY_SSH_KEY DEPLOY_KNOWN_HOSTS
[[ "$DEPLOY_PORT" =~ ^[0-9]+$ && "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
remote="${DEPLOY_USER:?}@${DEPLOY_HOST:?}"
ssh_args=(ssh -i "$tmp/key" -p "$DEPLOY_PORT" -o IdentitiesOnly=yes -o BatchMode=yes
  -o StrictHostKeyChecking=yes -o "UserKnownHostsFile=$tmp/known_hosts"
  -o ConnectTimeout=20 -o ServerAliveInterval=15 -o ServerAliveCountMax=4)
printf -v transport '%q ' "${ssh_args[@]}"
publisher=/usr/local/libexec/memora-publish-apk
timed() {
  local label=$1 start=$SECONDS result=0
  shift
  "$@" || result=$?
  echo "$label took $((SECONDS-start)) seconds (exit $result)" | tee -a "$GITHUB_STEP_SUMMARY"
  return "$result"
}
case "$1" in
  stage|activate)
    [[ "$SHA256" =~ ^[0-9a-f]{64}$ && "$SIZE" =~ ^[0-9]+$ ]]
    if [[ $1 == activate ]]; then
      timed activate "${ssh_args[@]}" "$remote" "$publisher activate $VERSION $SHA256 $SIZE"
      exit
    fi
    expected=$(sha256sum deploy/memora-publish-apk | cut -d' ' -f1)
    timed prepare "${ssh_args[@]}" "$remote" \
      "echo '$expected  $publisher' | sha256sum -c - && $publisher prepare $VERSION"
    for attempt in 1 2 3; do
      if timed "transfer $attempt" timeout --kill-after=15s 360s rsync -rt --partial --stats \
        --ignore-times --no-whole-file --block-size=1024 --timeout=80 -e "$transport" \
        .release/app-release.apk .release/latest.json \
        "$remote:.memora-apk-incoming/$VERSION/"; then break; fi
      if (( attempt == 3 )); then exit 1; fi
      sleep 5
    done
    timed verify "${ssh_args[@]}" "$remote" "$publisher verify $VERSION $SHA256 $SIZE"
    ;;
  landing)
    test -s dist/index.html
    timed landing rsync -rtz --delete-delay --delay-updates --timeout=90 \
      --rsync-path='flock -w 90 .memora-landing.lock rsync' \
      --chmod=D755,F644 -e "$transport" dist/ "$remote:/opt/memora-landing/"
    curl --fail --silent --show-error --retry 3 https://memora.wang/ -o "$RUNNER_TEMP/landing.html"
    grep -Fq "data-fallback-version=\"$VERSION\"" "$RUNNER_TEMP/landing.html"
    ;;
  *) exit 64 ;;
esac
