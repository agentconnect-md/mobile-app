#!/usr/bin/env bash
# CI: writes the Firebase config (google-services.json) of the environment this
# build is made for, from a base64 secret, and exports its path for Gradle
# (AC_GOOGLE_SERVICES_JSON, read by android/app/build.gradle.kts).
#
#   ANDROID_GOOGLE_SERVICES_TEST_BASE64        Test package (md.agentconnect.app.test)
#   ANDROID_GOOGLE_SERVICES_PRODUCTION_BASE64  Production package (md.agentconnect.app)
#
# The environment is AC_ENV_NAME of ios/Flutter/Environment.xcconfig. Without
# the secret the build goes on with no server push (the app keeps its local
# notifications), and the run says so. The file is not committed: the
# repository is public. Remove it afterwards with `scripts/android-firebase.sh --clean`.
set -euo pipefail

out="${RUNNER_TEMP:-/tmp}/google-services.json"
if [ "${1:-}" = "--clean" ]; then
  rm -f "$out"
  exit 0
fi

env_name=$(sed -n 's|^[[:space:]]*AC_ENV_NAME[[:space:]]*=[[:space:]]*\([A-Za-z0-9_-]*\).*|\1|p' ios/Flutter/Environment.xcconfig | head -1)
env_name="${env_name:-Test}"
if [ "$env_name" = "Production" ]; then
  name=ANDROID_GOOGLE_SERVICES_PRODUCTION_BASE64
  b64="${ANDROID_GOOGLE_SERVICES_PRODUCTION_BASE64:-}"
else
  name=ANDROID_GOOGLE_SERVICES_TEST_BASE64
  b64="${ANDROID_GOOGLE_SERVICES_TEST_BASE64:-}"
fi

if [ -z "$b64" ]; then
  echo "::notice::$name is not set: this $env_name build has no server push (local notifications only)."
  exit 0
fi
printf '%s' "$b64" | base64 --decode > "$out"
if [ -n "${GITHUB_ENV:-}" ]; then
  echo "AC_GOOGLE_SERVICES_JSON=$out" >> "$GITHUB_ENV"
fi
echo "Firebase config for $env_name written (server push on)."
