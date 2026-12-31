# Settings preview harness

A standalone UIKit app for the real `SGModPage` and `SGPictureCell` source. The colors, example rows and
counter are original synthetic UI fixtures; it does not install Spotify, modify other applications, or use media.

```sh
harness/settings-preview/build.sh
xcrun simctl install booted harness/settings-preview/build/SettingsPreviewHarness.app
xcrun simctl launch booted com.vitrine.settingspreviewharness -verify
```

Once verification finishes, see the application data directory's `Documents/verification.txt`:

```sh
cat "$(xcrun simctl get_app_container booted com.vitrine.settingspreviewharness data)/Documents/verification.txt"
```

The check waits for an appeared scene and first preview tick before running (finite timeout). The app
exercises current Vitrine source on a simulator, not a mock of the settings implementation: horizontal
thumbnail visibility, cached repeat scrolling, selection and scroll stability, focus outline and cancellation,
viewport-aware activity, height and state cache invalidation, foreground and navigation lifecycle, and a
pinned preview. Two application notifications are simulated in-process to exercise the lifecycle callback;
this does not replace a real device foreground/background test.

For interactive inspection, launch without `-verify`. Tap different color cards to update and focus
the large preview. Scroll the color strip, then scroll the page until the preview is offscreen and back:
its counter does not advance while hidden. The deliberately simple layout is a test of the common
settings framework, not the finished Appearance redesign.

The common API is optional: existing non-animated pages need no new handler. An animated
preview registers `observePreviewVisibility:`, then starts or pauses its own work when called.
`SGLiveActivityPage` uses that callback to stop its existing timer when not visible.
