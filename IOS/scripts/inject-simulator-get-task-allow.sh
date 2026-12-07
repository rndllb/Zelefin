#!/bin/sh
# Simulator Debug CodeSign writes an empty .xcent (ENTITLEMENTS_ALLOWED=NO), so the
# product has no get-task-allow and LLDB cannot attach. Re-sign the built .app with
# an entitlements file that asserts it. Intended as a scheme Run pre-action (after
# CodeSign) and as a last-resort build-phase safety net.

set -e

CONFIGURATION="${CONFIGURATION:-Debug}"
PLATFORM_NAME="${PLATFORM_NAME:-}"
SRCROOT="${SRCROOT:-$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)}"

if [ "${CONFIGURATION}" != "Debug" ]; then
  exit 0
fi

# When invoked from a scheme pre-action, PLATFORM_NAME may be unset; detect from path.
APP="${CODESIGNING_FOLDER_PATH:-}"
if [ -z "${APP}" ] && [ -n "${BUILT_PRODUCTS_DIR}" ] && [ -n "${FULL_PRODUCT_NAME}" ]; then
  APP="${BUILT_PRODUCTS_DIR}/${FULL_PRODUCT_NAME}"
fi
if [ -z "${APP}" ]; then
  exit 0
fi

case "${APP}" in
  *appletvsimulator*|*iphonesimulator*) ;;
  *)
    case "${PLATFORM_NAME}" in
      iphonesimulator|appletvsimulator) ;;
      *) exit 0 ;;
    esac
    ;;
esac

if [ ! -d "${APP}" ]; then
  exit 0
fi

ENT="${SRCROOT}/Zelefin/Zelefin-SimulatorDebug.entitlements"
if [ ! -f "${ENT}" ]; then
  echo "error: missing ${ENT}" >&2
  exit 1
fi

echo "Signing ${APP} with simulator get-task-allow"
codesign --force --sign - --entitlements "${ENT}" --timestamp=none "${APP}"
