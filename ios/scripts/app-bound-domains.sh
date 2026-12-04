#!/bin/sh
# Writes WKAppBoundDomains into the built Info.plist from Environment.xcconfig: both console hosts and their artifact
# content domains, empty values skipped, duplicates once, at most 10 (WebKit's limit). Xcode build phase of Runner.
set -eu

plist="${TARGET_BUILD_DIR}/${INFOPLIST_PATH}"
buddy="${PLIST_BUDDY:-/usr/libexec/PlistBuddy}"

domains=""
count=0
for d in "${AC_CALLBACK_HOST:-}" "${AC_CONTENT_DOMAIN:-}" "${AC_ALT_CALLBACK_HOST:-}" "${AC_ALT_CONTENT_DOMAIN:-}"; do
  d=$(printf '%s' "$d" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')
  [ -n "$d" ] || continue
  case " $domains " in *" $d "*) continue ;; esac
  if [ "$count" -ge 10 ]; then
    echo "error: WKAppBoundDomains takes at most 10 domains" >&2
    exit 1
  fi
  domains="$domains $d"
  count=$((count + 1))
done

"$buddy" -c "Delete :WKAppBoundDomains" "$plist" >/dev/null 2>&1 || true
"$buddy" -c "Add :WKAppBoundDomains array" "$plist"
i=0
for d in $domains; do
  "$buddy" -c "Add :WKAppBoundDomains:$i string $d" "$plist"
  i=$((i + 1))
done
echo "WKAppBoundDomains:$domains"
