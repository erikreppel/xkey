#!/bin/zsh
set -eu
cd "${0:A:h}"
identity="${XKEY_SIGN_IDENTITY:-XKey Local Development}"
mkdir -p build/ModuleCache
stage="$(mktemp -d "$PWD/build/.stage.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
bundle="$stage/XKey.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macosx14.0" -module-cache-path "$PWD/build/ModuleCache" Sources/*.swift -o "$bundle/Contents/MacOS/XKey"
cp Resources/XKey.icns "$bundle/Contents/Resources/"
cp Info.plist "$bundle/Contents/Info.plist"
codesign --force --sign "$identity" --timestamp=none "$bundle"
codesign --verify --strict "$bundle"
ditto "$bundle" "$PWD/build/XKey.app"
echo "$PWD/build/XKey.app"
