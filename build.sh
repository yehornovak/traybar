#!/bin/bash
set -eu
cd "$(dirname "$0")"
APP=.build/Traybar.app
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/"
export MACOSX_DEPLOYMENT_TARGET=27.0
clang -fobjc-arc -Wall -c Sources/Bridge.m -o .build/Bridge.o
swiftc -module-cache-path .build/Cache -swift-version 5 -import-objc-header Sources/Bridge.h Sources/*.swift .build/Bridge.o -framework CoreMediaIO -o "$APP/Contents/MacOS/Traybar"
codesign --force -s "${TRAYBAR_SIGN_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"
installed="/Applications/Traybar.app"
if [[ -d "$installed" ]]; then
  requirement=$(codesign -d -r- "$installed" 2>&1 | sed -n 's/^.*designated => //p')
  if [[ -z "$requirement" ]] || ! codesign --verify -R="$requirement" "$APP" 2>/dev/null; then
    echo "Подпись отличается от установленной Traybar. После замены потребуется проверить доступ через ./check-access.sh." >&2
  fi
fi
