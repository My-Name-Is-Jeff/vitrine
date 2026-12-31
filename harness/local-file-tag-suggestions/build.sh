#!/bin/sh
set -e
SRC=$(cd "$(dirname "$0")/../../tweak/Sources" && pwd)
OUT=$(dirname "$0")/build
rm -rf "$OUT"; mkdir -p "$OUT/LocalTagHarness.app"

sed '/^#pragma mark - the row/,$d' "$SRC/Shared/LocalFiles/EditInfoMenu.x" > "$OUT/editor.m"
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun -sdk iphonesimulator clang -target arm64-apple-ios17.0-simulator -fobjc-arc -g -O0 \
    -I"$SRC" -I"$SRC/Shared/LocalFiles" -isysroot "$SDK" -Wall -Werror -Wno-deprecated-declarations -Wno-unused-variable -Wno-unused-function \
    "$(dirname "$0")/main.m" "$(dirname "$0")/../scene.m" "$OUT/editor.m" "$SRC"/Shared/LocalFiles/LocalFiles.m "$SRC"/Core/SGLog.m \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation -framework UniformTypeIdentifiers \
    -o "$OUT/LocalTagHarness.app/LocalTagHarness"

cat > "$OUT/LocalTagHarness.app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>LocalTagHarness</string>
<key>CFBundleIdentifier</key><string>com.vojta.localtagharness</string>
<key>CFBundleName</key><string>LocalTagHarness</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UIUserInterfaceStyle</key><string>Dark</string>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict>
  <key>UIApplicationSupportsMultipleScenes</key><false/>
  <key>UISceneConfigurations</key><dict>
    <key>UIWindowSceneSessionRoleApplication</key><array><dict>
      <key>UISceneConfigurationName</key><string>Default</string>
      <key>UISceneDelegateClassName</key><string>SGRHarnessScene</string>
    </dict></array>
  </dict>
</dict>
</dict></plist>
PLIST
echo "built $OUT/LocalTagHarness.app"
