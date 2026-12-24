#!/usr/bin/env bash
# An empty app that goes through scripts/pipeline.sh in place of Spotify's.
set -euo pipefail
APP="$(mktemp -d)/Payload/Spotify.app"; mkdir -p "$APP/PlugIns/WidgetExtension.appex" "$APP/Metadata.appintents"
echo 'int main(void) { return 0; }' > "$APP/../main.c"
xcrun --sdk iphoneos clang -target arm64-apple-ios16.1 -Wl,-headerpad,0x4000 -o "$APP/Spotify" "$APP/../main.c"
cp "$APP/Spotify" "$APP/PlugIns/WidgetExtension.appex/WidgetExtension"
printf '%s' '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>application-identifier</key><string>X.com.spotify.client</string></dict></plist>' > "$APP/../ents"
codesign -f -s - --entitlements "$APP/../ents" "$APP/PlugIns/WidgetExtension.appex/WidgetExtension" "$APP/Spotify"
plist() { python3 - "$@" <<'PY'
import plistlib, sys
path, name, ident = sys.argv[1:]
d = dict(CFBundleExecutable=name, CFBundleIdentifier=ident, CFBundleName=name, CFBundleVersion='1', MinimumOSVersion='16.1',
         CFBundleShortVersionString='9.1.90', CFBundlePackageType='APPL', CFBundleIcons=dict(CFBundlePrimaryIcon=dict(CFBundleIconFiles=[])))
plistlib.dump(d, open(path, 'wb'))
PY
}
plist "$APP/Info.plist" Spotify com.spotify.client
plist "$APP/PlugIns/WidgetExtension.appex/Info.plist" WidgetExtension com.spotify.client.widget
echo '{"actions":{},"entities":{},"enums":[],"queries":{},"autoShortcuts":[],"version":1}' > "$APP/Metadata.appintents/extract.actionsdata"
echo '{}' > "$APP/Metadata.appintents/version.json"
rm "$APP/../main.c" "$APP/../ents"; mkdir -p ipa; rm -f ipa/stand-in.ipa
OUT="$PWD/ipa/stand-in.ipa"; cd "$APP/../.."; zip -qr "$OUT" Payload
printf '// from Spotify 9.1.90.\n#import "Flags.h"\nconst SGFlagDef SGFlagTable[] = {{"", SGFlagUnknown, 0, 0, 0}};\nconst NSUInteger SGFlagCount = 0;\n' > "${OUT%/ipa/*}/tweak/Sources/Shared/Flags/SGFlagList.m"
