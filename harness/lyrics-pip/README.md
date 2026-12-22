# Lyrics in Picture in Picture harness

This harness draws the Picture in Picture window's pictures on the Mac with the tweak's own
`SGLyricsPiPFrame.m`, and checks what they say and when the next one is due. Its lines are made up. Run it from
`harness/lyrics-pip/`:

    ./build.sh [cover.jpg]

Core Image gives no picture in a sandboxed shell, such as an agent's, and the cover background then comes out
plain. Run the commands here outside the sandbox.

Each check prints a line that starts with `ok` or `FAIL`. In a run that passes, the last line is `all passed`.
It checks the lines and texts of a scene, the times at which a picture changes, where the skip buttons land, and
that the words stand out from the background. It writes one PNG per shape and state to `build/`, and prints what
a backdrop, a line's layout and one step of a word cost on this Mac's CPU, which says nothing about a phone.

The window itself, its buttons and its start are not here: they need Spotify on a simulator or a phone.
