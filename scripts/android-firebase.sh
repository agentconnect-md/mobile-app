#!/usr/bin/env bash
# CI: writes the Firebase config (google-services.json) of the Android app
# md.agentconnect.app from the base64 secret ANDROID_GOOGLE_SERVICES_BASE64 and
# exports its path for Gradle (AC_GOOGLE_SERVICES_JSON, read by
# android/app/build.gradle.kts). One app and one Firebase project serve every
# server (Test and Production are chosen at sign-in).
#
# Without the secret the build goes on with no server push (the app keeps its
# local notifications), and the run says so. The file is not committed: the
# repository is public. Remove it afterwards with `scripts/android-firebase.sh --clean`.
set -euo pipefail

out="${RUNNER_TEMP:-/tmp}/google-services.json"
if [ "${1:-}" = "--clean" ]; then
  rm -f "$out"
  exit 0
fi

if [ -z "${ANDROID_GOOGLE_SERVICES_BASE64:-}" ]; then
  echo "::notice::ANDROID_GOOGLE_SERVICES_BASE64 is not set: this build has no server push (local notifications only)."
  exit 0
fi
printf '%s' "$ANDROID_GOOGLE_SERVICES_BASE64" | base64 --decode > "$out"
if [ -n "${GITHUB_ENV:-}" ]; then
  echo "AC_GOOGLE_SERVICES_JSON=$out" >> "$GITHUB_ENV"
fi
echo "Firebase config written (server push on)."
