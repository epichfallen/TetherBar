#!/bin/bash
# Builds build/TetherBar.app. Needs Xcode (or its command line tools), cmake and libusb.
set -euo pipefail
cd "$(dirname "$0")"
TK_REPO=https://github.com/XiaoMiku01/TetherKit.git
TK_TAG=v0.1.5
TK_COMMIT=1ded051fd243c547fd6e250a898f0164cc30561d
APP=build/TetherBar.app; SRC=build/TetherKit; PAY="$APP/Contents/Resources/payload"

command -v cmake >/dev/null || { echo "cmake is missing: brew install cmake libusb"; exit 1; }
LIBUSB="$(brew --prefix libusb)/lib/libusb-1.0.0.dylib"
[ -f "$LIBUSB" ] || { echo "libusb is missing: brew install libusb"; exit 1; }

# 1. The driver: TetherKit at a pinned commit, plus our patch
rm -rf "$SRC" "$APP"; mkdir -p build
git -c advice.detachedHead=false clone -q --depth 1 --branch "$TK_TAG" "$TK_REPO" "$SRC"
[ "$(git -C "$SRC" rev-parse HEAD)" = "$TK_COMMIT" ] || { echo "TetherKit $TK_TAG is not the expected commit"; exit 1; }
git -C "$SRC" apply "$PWD/patches/rx-inject-sleep-when-idle.patch"
cmake -S "$SRC" -B "$SRC/build" -DCMAKE_BUILD_TYPE=Release -DTETHERKIT_BUILD_TESTS=OFF \
  -DTETHERKIT_BUILD_BENCHMARKS=OFF >/dev/null
cmake --build "$SRC/build" -j4 >/dev/null

# 2. The menu bar app
mkdir -p "$APP/Contents/MacOS" "$PAY/bin"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macosx13.3" main.swift -o "$APP/Contents/MacOS/TetherBar"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macosx13.3" netservice.swift -o "$PAY/bin/netservice"
cp payload/* "$PAY/"
cp "$SRC/LICENSE" "$PAY/TetherKit-LICENSE.txt"

# 3. The driver loads the libusb that sits next to it, not Homebrew's
cp "$SRC/build/bin/tetherkit-cli" "$PAY/bin/"
cp -L "$LIBUSB" "$PAY/bin/"; chmod u+w "$PAY/bin/"*
OLD=$(otool -L "$PAY/bin/tetherkit-cli" | awk '/libusb/{print $1; exit}')
install_name_tool -change "$OLD" @executable_path/libusb-1.0.0.dylib "$PAY/bin/tetherkit-cli" 2>/dev/null
codesign -f -s - "$PAY/bin/"* 2>/dev/null

cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.local.tetherbar.app</string>
<key>CFBundleName</key><string>TetherBar</string>
<key>CFBundleExecutable</key><string>TetherBar</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.1</string>
<key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>13.3</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign -f -s - "$APP" 2>/dev/null; codesign --verify --strict "$APP"
echo "Built $APP"
