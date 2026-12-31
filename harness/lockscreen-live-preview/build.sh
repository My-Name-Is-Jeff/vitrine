#!/bin/sh
set -e
SRC=$(cd "$(dirname "$0")/../../tweak/Sources" && pwd)
OUT=$(dirname "$0")/build
rm -rf "$OUT"; mkdir -p "$OUT/LockScreenLivePreviewHarness.app"

SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun -sdk iphonesimulator clang -target arm64-apple-ios17.0-simulator -fobjc-arc -g -O0 \
    -I"$SRC" -isysroot "$SDK" -Wall -Werror -Wno-deprecated-declarations \
    "$(dirname "$0")/../app-stubs.m" "$(dirname "$0")/main.m" "$(dirname "$0")/stubs.m" "$(dirname "$0")/../scene.m" \
    "$SRC"/Shared/LiveActivity/LiveActivitySettings.m "$SRC"/Shared/LiveActivity/SGLiveActivityPreview.m \
    "$SRC"/Shared/Player/LockScreenWidgetSettings.m "$SRC"/Shared/LockScreenLyrics/LockScreenLyricsSettings.m "$SRC"/Shared/SettingsPreview/ScreenPreview.m \
    "$SRC"/Shared/AnimatedArtwork/AnimatedArtworkSettings.m "$SRC"/Shared/AnimatedArtwork/SGLyricsClipPicture.m "$SRC"/Shared/LockScreenLyrics/SGLyricsClip.m \
    "$SRC"/Settings/SGPage.m "$SRC"/Settings/SGPageStyle.m "$SRC"/Settings/SGRestartBar.m "$SRC"/Settings/SGModPage.m "$SRC"/Settings/SGPictureCell.m "$SRC"/Settings/SGGlowSwitch.m \
    "$SRC"/Core/SGLog.m "$SRC"/Core/SGPrefs.m "$SRC"/Core/SGViewTree.m "$SRC"/Core/SGGlass.m "$SRC"/Core/SGBackdropLuma.m "$SRC"/Core/SGLegacyGlass.m "$SRC"/Core/SGGlassTouch.m "$SRC"/Core/SGFlagForce.m "$SRC"/Core/SGUIMode.m \
    -framework CoreMedia -framework CoreVideo -framework AVFoundation -framework Accelerate -framework CoreImage -framework CoreText -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation \
    -o "$OUT/LockScreenLivePreviewHarness.app/LockScreenLivePreviewHarness"

cat > "$OUT/LockScreenLivePreviewHarness.app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>LockScreenLivePreviewHarness</string>
<key>CFBundleIdentifier</key><string>com.vojta.lockscreenlivepreviewharness</string>
<key>CFBundleName</key><string>LockScreenLivePreviewHarness</string>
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
echo "built $OUT/LockScreenLivePreviewHarness.app"
