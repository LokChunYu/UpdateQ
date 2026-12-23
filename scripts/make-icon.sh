#!/bin/bash
set -e
APP="$1"
mkdir -p /tmp/AppIcon.iconset
for size in 16 32 64 128 256 512; do
  sips -z $size $size Resources/AppIcon.png --out /tmp/AppIcon.iconset/icon_${size}x${size}.png >/dev/null
  sips -z $((size*2)) $((size*2)) Resources/AppIcon.png --out /tmp/AppIcon.iconset/icon_${size}x${size}@2x.png >/dev/null
done
iconutil -c icns /tmp/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
