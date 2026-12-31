#!/bin/sh
# Builds the Appearance page harness for the simulator: either look's appearance rows, the font rows and their
# import, the Settings/ framework as they are in the tweak, stubs.m for what the hooks hold.
set -e
SRC=$(cd "$(dirname "$0")/../../tweak/Sources" && pwd)
OUT=$(dirname "$0")/build
rm -rf "$OUT"; mkdir -p "$OUT/AppearancePageHarness.app"

SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun -sdk iphonesimulator clang -target arm64-apple-ios17.0-simulator -fobjc-arc -g -O0 \
    -I"$SRC" -isysroot "$SDK" -Wall -Werror -Wno-deprecated-declarations \
    "$(dirname "$0")/../app-stubs.m" "$(dirname "$0")/main.m" "$(dirname "$0")/../scene.m" "$(dirname "$0")/stubs.m" \
    "$SRC"/Native/Appearance/AppearanceSettings.m "$SRC"/Native/Appearance/SGAccentSwatches.m "$SRC"/Native/Appearance/SGSwatchCell.m "$SRC"/Redesigned/Kit/SGRAppearanceSettings.m "$SRC"/Redesigned/Kit/SGRAccentSwatches.m "$SRC"/Redesigned/Kit/SGRMiniatures.m "$SRC"/Redesigned/Album/AlbumSettings.m "$SRC"/Shared/Fonts/FontImport.m "$SRC"/App/SGFontPreview.m "$SRC"/Shared/AppIcon/AppIcon.m "$SRC"/Redesigned/Theme/LookPictures.m "$SRC"/Redesigned/Theme/AppLook.m "$SRC"/Redesigned/Theme/LookTextures.m "$SRC"/Redesigned/Theme/SkinTextures.m "$SRC"/Shared/ListeningStats/SGPlayLog.m \
    "$SRC"/Settings/SGPage.m "$SRC"/Settings/SGPageStyle.m "$SRC"/Settings/SGRestartBar.m "$SRC"/Settings/SGModPage.m "$SRC"/Settings/SGPictureCell.m "$SRC"/Settings/SGGlowSwitch.m \
    "$SRC"/Core/SGLog.m "$SRC"/Core/SGPrefs.m "$SRC"/Core/SGViewTree.m "$SRC"/Core/SGGlass.m "$SRC"/Core/SGBackdropLuma.m "$SRC"/Core/SGLegacyGlass.m "$SRC"/Core/SGGlassTouch.m "$SRC"/Core/SGFlagForce.m "$SRC"/Core/SGUIMode.m \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation -framework CoreText -framework UniformTypeIdentifiers -lz \
    -o "$OUT/AppearancePageHarness.app/AppearancePageHarness"

cat > "$OUT/AppearancePageHarness.app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AppearancePageHarness</string>
<key>CFBundleIdentifier</key><string>com.vojta.appearancepageharness</string>
<key>CFBundleName</key><string>AppearancePageHarness</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UIUserInterfaceStyle</key><string>Dark</string>
<key>UILaunchScreen</key><dict/>
<key>CFBundleIcons</key><dict>
  <key>CFBundlePrimaryIcon</key><dict><key>CFBundleIconFiles</key><array><string>Fixture_Blue</string></array></dict>
  <key>CFBundleAlternateIcons</key><dict>
    <key>Fixture_Amber</key><dict><key>CFBundleIconFiles</key><array><string>Fixture_Amber</string></array></dict>
    <key>Fixture_Violet</key><dict><key>CFBundleIconFiles</key><array><string>Fixture_Violet</string></array></dict>
  </dict>
</dict>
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
# Original synthetic icons, no copied app artwork. PNG encoding uses only the Python standard library.
python3 - "$OUT/AppearancePageHarness.app" <<'PYICON'
import struct, zlib, pathlib, sys
root = pathlib.Path(sys.argv[1])
def chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag+data) & 0xffffffff)
for name, color in {"Fixture_Blue": (34, 111, 226), "Fixture_Amber": (227, 139, 34), "Fixture_Violet": (122, 74, 205)}.items():
    side = 180
    raw = bytearray()
    for y in range(side):
        raw.append(0)
        for x in range(side):
            inside = ((x-90)**2 + (y-90)**2) < 38**2
            raw.extend((245, 245, 245) if inside else tuple(min(255, int(c*(0.78+0.22*y/side))) for c in color))
    (root/(name+".png")).write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", side,side,8,2,0,0,0)) +
                                    chunk(b"IDAT", zlib.compress(bytes(raw))) + chunk(b"IEND", b""))
PYICON
echo "built $OUT/AppearancePageHarness.app"
