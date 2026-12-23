#!/bin/zsh
# Builds Onward.app for this Mac and puts it in ~/Applications.
#   --only-build   leave it in build/ and install nothing
#   --universal    build for Apple and Intel Macs in one app (needs the full Xcode)
set -e
cd "${0:A:h}/.."
if (( $(sw_vers -productVersion | cut -d. -f1) < 15 )); then echo "Onward needs macOS 15 or later."; exit 1; fi
if ! xcrun --find swift >/dev/null 2>&1; then echo "Apple's command line tools are missing. Run: xcode-select --install"; exit 1; fi
if [[ " $* " != *" --only-build "* ]] && pgrep -f "$HOME/Applications/Onward.app/Contents/MacOS/Onward$" >/dev/null; then echo "Quit Onward first, then run this again."; exit 1; fi
both=(-c release)
[[ " $* " == *" --universal "* ]] && both+=(--arch arm64 --arch x86_64)
swift build $both --product Onward
swift build $both --product onward-mcp
bin="$(swift build $both --show-bin-path)"
app="build/Onward.app"
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Onward" "$bin/onward-mcp" "$app/Contents/MacOS/"
cp CREDITS.md "$app/Contents/Resources/"
[[ -f scripts/Onward.icns ]] && cp scripts/Onward.icns "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Onward</string>
<key>CFBundleIdentifier</key><string>app.onward.mac</string>
<key>CFBundleExecutable</key><string>Onward</string>
<key>CFBundleIconFile</key><string>Onward</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.2.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoadsInWebContent</key><true/></dict>
<key>NSCameraUsageDescription</key><string>A website you opened asked for the camera.</string>
<key>NSMicrophoneUsageDescription</key><string>A website you opened asked for the microphone.</string>
</dict></plist>
P
codesign --force --sign - "$app/Contents/MacOS/onward-mcp"
codesign --force --sign - "$app"
if [[ " $* " == *" --only-build "* ]]; then echo "Built $app"; exit 0; fi
mkdir -p ~/Applications; rm -rf ~/Applications/Onward.app; cp -R "$app" ~/Applications/
echo "Installed ~/Applications/Onward.app"
echo "Open it with: open ~/Applications/Onward.app"
