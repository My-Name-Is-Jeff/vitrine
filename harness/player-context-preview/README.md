# Player contextual preview

The standalone UIKit app builds the actual shared Controls sample, the redesigned context-selector/provider,
the native Player settings rows, and SGModPage. The redesigned harness supplies a simple original backdrop
fixture instead of a real playing track and shows the existing settings keys in a compact demo page.
No Spotify app, playback, external media, or proprietary icons are used.

    harness/player-context-preview/build.sh
    xcrun simctl install booted harness/player-context-preview/build/PlayerContextPreviewHarness.app
    xcrun simctl launch booted com.vitrine.playercontextpreviewharness verify

`native verify` opens the actual native Player settings section instead. The report is
`Documents/verification.txt` inside the harness's data container. The checks exercise real local settings
switches, context changes, visible controls, focus, queue/cover, quality label, color, volume, lyrics,
and a constant header height and scroll position. The redesign's existing animated artwork and player
control implementation remain separate; this harness does not certify playback-host integration.

For interactive inspection launch without `verify`, then change a control or tap Background/Controls.
The preview is illustrative and cannot control playback or alter media.
