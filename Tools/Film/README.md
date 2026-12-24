# Apsio demo film

The English and Russian editions run for 40 seconds. Each uses localized captures of the Apsio window, a composited pointer, camera moves, titles and the same instrumental track, *Orbit*. The soundtrack was made for this film with Sound.

## Capture on a Mac

Start in the repository root with a logged-in Retina Mac, the built-in apps shown in the film and the Swift Command Line Tools. The window test uses a temporary layout and a catalog of system apps. It captures its own views using AppKit. A test opener supplies 33 successful launches for the seven-day sorting example. The example links stay local and the test never visits them.

```bash
set -e
./build.sh --window-tests
for lang in en ru; do
    open -n -W --stdout "$PWD/.build/film-$lang.log" --stderr "$PWD/.build/film-$lang.err" \
        .build/WindowTests.app --args --site-screens --film "--$lang"
    grep -qx 'Gallery OK' ".build/film-$lang.log"
done
```

Check the 1824 × 1276 captures in `.build/Tour-{en,ru}-*.png`. The 49 drag frames and their pointer coordinates in `drag.txt` come from the same series of window events. The clock, calendar and system icons depend on the capture machine. Check the camera framing and click positions in `Sequence.swift` whenever the interface changes.

## Check the edit and render

```bash
set -e
xcrun swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macosx14.0" \
    -O Tools/Film/*.swift -o .build/MakeTour
for lang in en ru; do
    .build/MakeTour --proof "--$lang"
done
```

Inspect the two `.build/Tour-*-proof.jpg` contact sheets and the numbered full-size stills. Check that the titles leave room for the note, group, website, search result and frequency setting.

The original 40-second, 48 kHz stereo WAV is kept outside Git. With the original in `.build/Tour-music.wav`, the sound pass applies 4.4 dB of gain and fades the edges. Without the WAV, the commands below decode the finished AAC mix from the existing English edition. That copy already has the gain and fades applied.

```bash
set -e
previous="$(mktemp -d .build/tour-previous.XXXXXX)"
for asset in .build/Tour-{en,ru}-{video.mov,master.mp4} .build/Tour-sound.caf; do
    if test -f "$asset"; then mv "$asset" "$previous/"; fi
done
if test -f .build/Tour-music.wav; then
    .build/MakeTour --sound
else
    afconvert -f caff -d LEF32@48000 docs/assets/apsio-film.mp4 .build/Tour-sound.caf
fi
for lang in en ru; do
    .build/MakeTour --video "--$lang"
    .build/MakeTour "--$lang"
done
```

Each master contains 2,400 H.264 frames at 1920 × 1080 and 60 fps, with 48 kHz stereo AAC. The index precedes the media for progressive playback.

## Update the site

Play both `.build/Tour-*-master.mp4` files through the final title. Verify the localized URL, note, drag, search reveal, example launch counts, light theme and music ending.

```bash
set -e
for lang in en ru; do
    dir=docs/assets
    if test "$lang" = ru; then dir=docs/ru/assets; fi
    cp ".build/Tour-$lang-master.mp4" "$dir/apsio-film.mp4"
    for pair in home:studio writing:writing ranked:frequent query2:sites; do
        sips -m "/System/Library/ColorSync/Profiles/sRGB Profile.icc" \
            -s format jpeg -s formatOptions 91 ".build/Tour-$lang-${pair%:*}.png" \
            --out "$dir/${pair#*:}.jpg"
    done
done
```

Keep the 0:40 label, descriptions and chapter times in both HTML pages in sync with the cut. Bump the media and script query strings on changes. Check the language switch, keyboard navigation in the gallery, zoom, playback, chapter jumps, native seeking, replay, focus on close and small landscape screens. Opening the page alone should fetch no video.
