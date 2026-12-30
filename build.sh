#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
platform=apple-macosx14.0
swift=(xcrun swiftc -swift-version 5 -parse-as-library)
compiler=("${swift[@]}" -target "$(uname -m)-$platform")
# A local certificate pin survives fresh checkouts and cleaning .build. The
# private key lives in the login keychain. Never fall back to ad hoc if pinned.
signing_dir="$HOME/Library/Application Support/ApsioBuild"
identity=-
if [[ "${1:-}" != "--window-tests" ]]; then
    if [[ -d "$signing_dir" ]]; then
        pin="$signing_dir/signing-identity.sha1"
        if [[ ! -r "$pin" ]] || ! identity="$(tr '[:lower:]' '[:upper:]' < "$pin")" ||
           [[ ! "$identity" =~ ^[0-9A-F]{40}$ ]]; then
            echo "Expected a code signing certificate fingerprint in $pin" >&2
            exit 1
        fi
        # A local signing certificate may be self-signed. Match its full
        # fingerprint among signing identities with an associated private key.
        if ! security find-identity -p codesigning | awk -v pin="$identity" '
            toupper($2) == pin { found = 1 }
            END { exit !found }
        '; then
            echo "Apsio signing identity unavailable. Check your login keychain." >&2
            exit 1
        fi
    elif [[ -f Apsio.app/Contents/MacOS/Apsio ]] &&
         ! codesign -dv Apsio.app 2>&1 | grep -Fx 'Signature=adhoc' >/dev/null; then
        echo "Refusing to overwrite an existing signature. Restore the Apsio signing pin." >&2
        exit 1
    fi
fi
icon=.build/ProjectResume.icns
if [[ ! -s "$icon" || Tools/Icon.swift -nt "$icon" || Sources/App/Orbit.swift -nt "$icon" ]]; then
    "${compiler[@]}" Sources/Core/{Layout,FolderStyle,Catalog,Preferences}.swift Sources/App/Orbit.swift Tools/Icon.swift -o .build/MakeIcon
    .build/MakeIcon .build/ProjectResume.iconset
    iconutil --convert icns --output "$icon" .build/ProjectResume.iconset
fi
app="Apsio.app"
sources=(Sources/Core/*.swift Sources/App/*.swift)
reader_sources=(Sources/Core/TrackpadSignal.swift Sources/Trackpad/*.swift)
id="local.projectresume.launcher"
if [[ "${1:-}" == "--window-tests" ]]; then
    app=".build/WindowTests.app"
    id="$id.windowtests"
    sources+=(-D WINDOW_TESTS Tests/WindowTests.swift Tests/CalendarWindowTests.swift Tests/WindowModeTests.swift Tests/WorkspaceWindowTests.swift)
    reader_sources+=(-D TRACKPAD_FIXTURE Tests/TrackpadFrames.swift)
elif [[ "${1:-}" == "--universal" || "${1:-}" == "--dmg" ]]; then
    mkdir -p .build/distribution
    stage="$(mktemp -d .build/distribution/package.XXXXXX)"
    app="$stage/Apsio.app"
elif [[ $# -ne 0 ]]; then
    echo "Usage: ./build.sh [--window-tests | --universal | --dmg]" >&2
    exit 2
fi
if [[ -e "$app" && "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" != "$id" ]]; then
    echo "Путь занят другим приложением — $app" >&2
    exit 1
fi
if [[ "${1:-}" == "--universal" || "${1:-}" == "--dmg" ]]; then
    for arch in arm64 x86_64; do
        "${swift[@]}" -target "$arch-$platform" -O -whole-module-optimization "${reader_sources[@]}" -o "$stage/reader-$arch"
        "${swift[@]}" -target "$arch-$platform" -O -whole-module-optimization "${sources[@]}" -o "$stage/$arch"
    done
    binary="$stage/launcher"
    xcrun lipo -create "$stage/arm64" "$stage/x86_64" -output "$binary"
    xcrun lipo "$binary" -verify_arch arm64
    xcrun lipo "$binary" -verify_arch x86_64
    reader="$stage/reader"
    xcrun lipo -create "$stage/reader-arm64" "$stage/reader-x86_64" -output "$reader"
    xcrun lipo "$reader" -verify_arch arm64
    xcrun lipo "$reader" -verify_arch x86_64
else
    binary=".build/$id"
    reader=".build/$id.trackpad"
    "${compiler[@]}" -O -whole-module-optimization "${reader_sources[@]}" -o "$reader"
    "${compiler[@]}" -O -whole-module-optimization "${sources[@]}" -o "$binary"
fi
contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" "$contents/Helpers"
cp Resources/Info.plist "$contents/Info.plist"
if [[ "$app" == ".build/WindowTests.app" ]]; then
    plutil -replace CFBundleIdentifier -string "$id" "$contents/Info.plist"
    plutil -replace CFBundleURLTypes.0.CFBundleURLSchemes.0 -string "apsio-window-tests" "$contents/Info.plist"
fi
for locale in Resources/*.lproj; do
    plutil -lint "$locale/Localizable.strings"
    plutil -lint "$locale/InfoPlist.strings"
    cp -R "$locale" "$contents/Resources/"
done
cp "$icon" "$contents/Resources/ProjectResume.icns"
cp LICENSE "$contents/Resources/LICENSE"
mv -f "$binary" "$contents/MacOS/Apsio"
mv -f "$reader" "$contents/Helpers/ApsioTrackpad"
plutil -lint "$contents/Info.plist"
codesign --force --sign "$identity" --timestamp=none --identifier "$id.trackpad" "$contents/Helpers/ApsioTrackpad"
codesign --force --sign "$identity" --timestamp=none "$app"
codesign --verify --all-architectures --deep --strict "$app"
if [[ "$identity" != "-" ]]; then
    codesign --verify --all-architectures --strict -R="identifier \"$id\" and certificate leaf = H\"$identity\"" "$app"
    codesign --verify --all-architectures --strict -R="identifier \"$id.trackpad\" and certificate leaf = H\"$identity\"" "$contents/Helpers/ApsioTrackpad"
fi
echo "$PWD/$app"
if [[ "${1:-}" == "--universal" || "${1:-}" == "--dmg" ]]; then
    version="$(plutil -extract CFBundleShortVersionString raw "$contents/Info.plist")"
    archive=".build/distribution/Apsio-$version-universal.zip"
    ditto -c -k --norsrc --noextattr --noqtn --keepParent "$app" "$stage/archive.zip"
    mv -f "$stage/archive.zip" "$archive"
    shasum -a 256 "$archive"
fi
if [[ "${1:-}" == "--dmg" ]]; then
    image="Apsio-$version-universal.dmg"
    tools="$PWD/.build/dmg-python"
    if [[ ! -f "$tools/dmgbuild/__init__.py" || Tools/dmg-requirements.txt -nt "$tools/.ready" ]]; then
        python3 -m pip --isolated --disable-pip-version-check install --only-binary=:all: --no-cache-dir \
            --target "$tools" --no-compile --upgrade -r Tools/dmg-requirements.txt
        touch "$tools/.ready"
    fi
    "${compiler[@]}" Sources/Core/{Layout,FolderStyle,Catalog,Preferences}.swift Sources/App/Orbit.swift Tools/Installer.swift -o .build/MakeInstaller
    .build/MakeInstaller "$stage" "$version"
    PYTHONPATH="$tools" python3 -m dmgbuild -s Tools/dmg-settings.py -D "app=$PWD/$app" \
        -D "background=$PWD/$stage/install.png" Apsio "$stage/installer.dmg"
    hdiutil verify "$stage/installer.dmg"
    mv -f "$stage/installer.dmg" "$image"
    echo "$PWD/$image"
    shasum -a 256 "$image"
fi
