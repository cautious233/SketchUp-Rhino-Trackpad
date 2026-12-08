#!/bin/sh
set -eu
cd "$(dirname "$0")"
headers=$(/usr/bin/ruby -rrbconfig -e 'print RbConfig::CONFIG["rubyhdrdir"]')
arch_headers=$(/usr/bin/ruby -rrbconfig -e 'print RbConfig::CONFIG["rubyarchhdrdir"]')
bundle=plugin/bobonie_trackpad/navigation_103.bundle
xcrun clang++ -arch arm64 -mmacosx-version-min=12.0 -std=c++14 -Wno-deprecated-register -fobjc-arc -bundle -undefined dynamic_lookup -framework AppKit -I"$headers" -I"$arch_headers" src/navigation.mm -o "$bundle"
codesign --force --sign - "$bundle"
(cd plugin && /usr/bin/zip -q -X ../SketchUp-Rhino-Trackpad-1.0.3-macOS-arm64.rbz bobonie_trackpad.rb bobonie_trackpad/main.rb bobonie_trackpad/navigation_103.bundle)
