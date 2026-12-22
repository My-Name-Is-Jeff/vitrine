# Blocked artists check

    ./build.sh

builds `Shared/ArtistBlock/ArtistBlock.m` for the Mac and runs `check.m`: the skip limit, driven one call per track
as `ArtistSkip.x` drives it, with a repeating list of nothing but blocked tracks. It prints ok or FAIL per line and
fails if any line does. What it does not cover: the skip itself, which needs Spotify's player.
