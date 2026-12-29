#!/usr/bin/env bash
set -euo pipefail

# Usage: build-app.sh [--install | --zip]
#   --install  also install the app in /Applications and open it
#   --zip      build for Apple silicon and Intel, and also create dist/AgentLight.zip
# Set VERSION to override the version in Info.plist.
MODE="${1:-}"
BUILD_FLAGS=(-c release --product AgentLightMenuBar)
case "${MODE}" in
  "" | --install) ;;
  --zip) BUILD_FLAGS+=(--arch arm64 --arch x86_64) ;;
  *) echo "Usage: $0 [--install | --zip]" >&2; exit 2 ;;
esac

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="${ROOT_DIR}/dist/AgentLight.app"

cd "${ROOT_DIR}"
swift build "${BUILD_FLAGS[@]}"
BUILD_DIR="$(swift build "${BUILD_FLAGS[@]}" --show-bin-path)"
rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources/hooks" "${APP_DIR}/Contents/Resources/scripts"
cp "${BUILD_DIR}/AgentLightMenuBar" "${APP_DIR}/Contents/MacOS/AgentLight"
cp "${ROOT_DIR}/Info.plist" "${APP_DIR}/Contents/Info.plist"
if [[ -n "${VERSION:-}" ]]; then
  plutil -replace CFBundleShortVersionString -string "${VERSION}" "${APP_DIR}/Contents/Info.plist"
  plutil -replace CFBundleVersion -string "${VERSION}" "${APP_DIR}/Contents/Info.plist"
fi
# The agents run these from inside the app. The Codex wrapper finds the hook at ../hooks.
cp "${ROOT_DIR}/hooks/agent-status-hook.py" "${APP_DIR}/Contents/Resources/hooks/"
cp "${ROOT_DIR}/scripts/agent-status-codex-hook.sh" "${APP_DIR}/Contents/Resources/scripts/"
codesign --force --deep --sign - "${APP_DIR}"
echo "Built ${APP_DIR}"

if [[ "${MODE}" == --zip ]]; then
  ZIP_PATH="${ROOT_DIR}/dist/AgentLight.zip"
  rm -f "${ZIP_PATH}"
  ditto -c -k --keepParent "${APP_DIR}" "${ZIP_PATH}"
  echo "Created ${ZIP_PATH}"
fi

if [[ "${MODE}" == --install ]]; then
  INSTALLED_APP="/Applications/AgentLight.app"
  STAGED_APP="/Applications/.AgentLight.app.new"

  # Copy first, so a failed copy leaves the installed app alone.
  rm -rf "${STAGED_APP}"
  ditto "${APP_DIR}" "${STAGED_APP}"

  # Quit the installed copy and this folder's build, since only one can listen on the port.
  # Match them by path, because copies built in other folders share the same bundle id.
  RUNNING_COPIES="^(${INSTALLED_APP}|${APP_DIR})/Contents/MacOS/AgentLight"
  if pkill -U "${UID}" -f "${RUNNING_COPIES}"; then
    for _ in {1..20}; do pgrep -U "${UID}" -f "${RUNNING_COPIES}" >/dev/null || break; sleep 0.5; done
    if pgrep -U "${UID}" -f "${RUNNING_COPIES}" >/dev/null; then
      rm -rf "${STAGED_APP}"
      echo "AgentLight did not quit. Quit it and try again." >&2
      exit 1
    fi
  fi

  rm -rf "${INSTALLED_APP}"
  mv "${STAGED_APP}" "${INSTALLED_APP}"
  open "${INSTALLED_APP}"
  echo "Installed and opened ${INSTALLED_APP}"
fi
