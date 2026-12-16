#!/bin/zsh
# Builds Atlas.app, installs it to /Applications and relaunches it.
set -e
cd "$(dirname "$0")"
swift build -c release
APP=Atlas.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp AppIcon.icns $APP/Contents/Resources/
mkdir -p $APP/Contents/Resources/Fonts && cp Fonts/*.ttf Fonts/OFL-*.txt Fonts/LICENSE-*.txt $APP/Contents/Resources/Fonts/
cp .build/release/Atlas $APP/Contents/MacOS/
cat > $APP/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Atlas</string>
  <key>CFBundleDisplayName</key><string>Atlas</string>
  <key>CFBundleIdentifier</key><string>local.atlas</string>
  <key>CFBundleExecutable</key><string>Atlas</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
</dict></plist>
PLIST
# Sign with an Apple Development identity when there is one, so macOS privacy permissions
# (e.g. reading Chrome's profile list) survive rebuilds. Falls back to ad-hoc signing.
IDENTITY=${ATLAS_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')}
codesign --force --sign "${IDENTITY:--}" $APP

# Install: quit the running copy, replace /Applications copy, relaunch
pkill -x Atlas && sleep 1 || true
rm -rf /Applications/$APP
mv $APP /Applications/
open /Applications/$APP
echo "Installed and launched /Applications/$APP"
