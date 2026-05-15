#!/usr/bin/env bash
#
# make-app.sh — Swift release binary-ийг double-clickable Mac .app bundle
# болгож үүсгэнэ. Output: ./build/GeregeDocX.app
#
# Хэрэглээ:
#   ./scripts/make-app.sh                     # дотоод build/-д үүсгэнэ
#   ./scripts/make-app.sh /Applications       # Applications руу copy
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${ROOT}"

APP_NAME="GeregeDocX"
BUNDLE_ID="mn.gerege.docx"
APP_VERSION="1.0.0"
BUILD_DIR="${ROOT}/build"
APP_PATH="${BUILD_DIR}/${APP_NAME}.app"

INSTALL_DIR="${1:-${BUILD_DIR}}"

# ──────────────────────────────────────────────────────────────────────────
# 1. Release binary build
# ──────────────────────────────────────────────────────────────────────────

echo "→ Release build (Swift)…"
swift build -c release --quiet

BIN_PATH="${ROOT}/.build/release/${APP_NAME}"
if [[ ! -x "${BIN_PATH}" ]]; then
  echo "✗ Binary үүсгэгдсэнгүй: ${BIN_PATH}" >&2
  exit 1
fi

# ──────────────────────────────────────────────────────────────────────────
# 2. .app bundle бүтэц
# ──────────────────────────────────────────────────────────────────────────

echo "→ Bundle бэлдэх: ${APP_PATH}"
rm -rf "${APP_PATH}"
mkdir -p "${APP_PATH}/Contents/MacOS"
mkdir -p "${APP_PATH}/Contents/Resources"

cp "${BIN_PATH}" "${APP_PATH}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_PATH}/Contents/MacOS/${APP_NAME}"

echo "→ Toolkit copy хийж байна…"
cp -R "${ROOT}/gerege-doc-toolkit" "${APP_PATH}/Contents/Resources/gerege-doc-toolkit"
rm -rf "${APP_PATH}/Contents/Resources/gerege-doc-toolkit/scripts/__pycache__"

# Info.plist
cat > "${APP_PATH}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>Gerege DocX</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleSignature</key>
    <string>????</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <false/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSAppleScriptEnabled</key>
    <false/>
</dict>
</plist>
EOF

# PkgInfo (legacy file, harmless)
echo "APPL????" > "${APP_PATH}/Contents/PkgInfo"

# ──────────────────────────────────────────────────────────────────────────
# 3. Ad-hoc code signature (Gatekeeper-аар нэгэнт block хийгдэхгүй)
# ──────────────────────────────────────────────────────────────────────────

echo "→ Ad-hoc sign…"
codesign --force --deep --sign - "${APP_PATH}" 2>&1 | sed 's/^/  /'

# ──────────────────────────────────────────────────────────────────────────
# 4. Install
# ──────────────────────────────────────────────────────────────────────────

if [[ "${INSTALL_DIR}" != "${BUILD_DIR}" ]]; then
  echo "→ Copy → ${INSTALL_DIR}/${APP_NAME}.app"
  rm -rf "${INSTALL_DIR:?}/${APP_NAME}.app"
  cp -R "${APP_PATH}" "${INSTALL_DIR}/${APP_NAME}.app"
  echo ""
  echo "✓ Бэлэн: ${INSTALL_DIR}/${APP_NAME}.app"
  echo "  open ${INSTALL_DIR}/${APP_NAME}.app"
else
  echo ""
  echo "✓ Бэлэн: ${APP_PATH}"
  echo "  open ${APP_PATH}"
fi
