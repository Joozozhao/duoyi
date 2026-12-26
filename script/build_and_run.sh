#!/usr/bin/env bash
set -euo pipefail

MODE="run"
if [ "$#" -gt 0 ]; then
  MODE="$1"
fi

APP_NAME="Duoyi"
BUNDLE_ID="com.joozo.duoyi"
MIN_SYSTEM_VERSION="26.0"

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# iCloud File Provider 会在工作区内的 .app 上写 Finder 元数据，进而破坏登录项所需的代码签名。
# 因此将可运行的开发包放在本地 Applications 目录，而不是项目的 iCloud 工作区。
INSTALL_DIR="$HOME/Applications"
APP_BUNDLE="$INSTALL_DIR/$APP_NAME.app"
PROJECT_DIST_DIR="$ROOT_DIR/dist"
PROJECT_APP_BUNDLE="$PROJECT_DIST_DIR/$APP_NAME.app"
PROJECT_ARCHIVE="$PROJECT_DIST_DIR/$APP_NAME.app.zip"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_RESOURCES="$APP_CONTENTS/Resources"
APP_BINARY="$APP_MACOS/$APP_NAME"
INFO_PLIST="$APP_CONTENTS/Info.plist"
ICON_SOURCE_DIR="$ROOT_DIR/icon"

pkill -x "$APP_NAME" >/dev/null 2>&1 || true

cd "$ROOT_DIR"
swift build
BUILD_BINARY="$(swift build --show-bin-path)/$APP_NAME"

mkdir -p "$INSTALL_DIR"
ICON_BACKUP_DIR="$(mktemp -d)"
trap 'rm -rf "$ICON_BACKUP_DIR"' EXIT

for existing_icon in \
  "$APP_RESOURCES/DuoyiIconLight.icns" \
  "$APP_RESOURCES/DuoyiIconDark.icns"; do
  if [ -f "$existing_icon" ]; then
    cp "$existing_icon" "$ICON_BACKUP_DIR/$(basename "$existing_icon")"
  fi
done

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_MACOS" "$APP_RESOURCES"
cp "$BUILD_BINARY" "$APP_BINARY"

LIGHT_ICON_SRC="$ICON_SOURCE_DIR/Immersive_Translate_vKzpm8q6m3_icns-f99327bb96.icns"
DARK_ICON_SRC="$ICON_SOURCE_DIR/Immersive_Translate_VjySKucpig_icns-8cb0107679.icns"

if [ -f "$LIGHT_ICON_SRC" ]; then
  cp "$LIGHT_ICON_SRC" "$APP_RESOURCES/DuoyiIconLight.icns"
elif [ -f "$ICON_BACKUP_DIR/DuoyiIconLight.icns" ]; then
  cp "$ICON_BACKUP_DIR/DuoyiIconLight.icns" "$APP_RESOURCES/DuoyiIconLight.icns"
fi

if [ -f "$DARK_ICON_SRC" ]; then
  cp "$DARK_ICON_SRC" "$APP_RESOURCES/DuoyiIconDark.icns"
elif [ -f "$ICON_BACKUP_DIR/DuoyiIconDark.icns" ]; then
  cp "$ICON_BACKUP_DIR/DuoyiIconDark.icns" "$APP_RESOURCES/DuoyiIconDark.icns"
fi

chmod +x "$APP_BINARY"

ICON_PLIST_ENTRY=""
if [ -f "$APP_RESOURCES/DuoyiIconLight.icns" ]; then
  ICON_PLIST_ENTRY=$'  <key>CFBundleIconFile</key>\n  <string>DuoyiIconLight.icns</string>'
fi

cat >"$INFO_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>$APP_NAME</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleName</key>
  <string>双译</string>
  <key>CFBundleDisplayName</key>
  <string>双译</string>
$ICON_PLIST_ENTRY
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>LSMinimumSystemVersion</key>
  <string>$MIN_SYSTEM_VERSION</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
PLIST

# 清除 Finder／iCloud 文件提供方留下的扩展属性，否则严格的代码签名校验会拒绝应用包。
/usr/bin/xattr -cr "$APP_BUNDLE"

# SMAppService（登录时启动）要求应用包具备有效签名。开发构建使用 ad-hoc 签名；发布时应替换为 Developer ID 签名。
/usr/bin/codesign --force --sign - --identifier "$BUNDLE_ID" "$APP_BUNDLE"
/usr/bin/codesign --verify --deep --strict "$APP_BUNDLE"

# iCloud 会改写项目目录内裸 .app 的元数据。这里放稳定运行版的别名，并生成可传递的签名归档。
mkdir -p "$PROJECT_DIST_DIR"
rm -rf "$PROJECT_APP_BUNDLE"
/bin/ln -s "$APP_BUNDLE" "$PROJECT_APP_BUNDLE"
rm -f "$PROJECT_ARCHIVE"
/usr/bin/ditto -c -k --keepParent "$APP_BUNDLE" "$PROJECT_ARCHIVE"

echo "运行版本：$APP_BUNDLE"
echo "项目应用别名：$PROJECT_APP_BUNDLE"
echo "项目归档：$PROJECT_ARCHIVE"

open_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

case "$MODE" in
  run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$APP_BINARY"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --verify|verify)
    open_app
    sleep 1
    pgrep -x "$APP_NAME" >/dev/null
    ;;
  *)
    echo "usage: $0 [run|--debug|--logs|--telemetry|--verify]" >&2
    exit 2
    ;;
esac
