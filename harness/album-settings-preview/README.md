# Album settings preview harness

An isolated UIKit app built from the actual native and redesigned Album settings
factories, the shared preview, and the settings framework. The play counts are synthetic; track/album labels and the public album artwork use Starboy as an illustrative example. Only an image is fetched; the preview does not inspect an account or play anything.

    ./build.sh
    xcrun simctl install <udid> build/AlbumSettingsPreviewHarness.app
    xcrun simctl launch <udid> com.vitrine.albumsettingspreviewharness verify

`native verify` runs the Native settings page. The verification report is in
the harness app's `tmp/verification.txt`. It checks actual row interactions
and preference restoration, context selection, rendered visibility and track
metadata, the pinned preview and scroll position. `tracks` or `related`
opens that context for inspection without changing settings. The app resets only
its isolated preference domain at launch.
