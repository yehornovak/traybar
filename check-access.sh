#!/bin/bash
# Run the installed binary through Launch Services. Direct execution can
# inherit the terminal's Accessibility grant, giving a false positive.
set -euo pipefail
app="/Applications/Traybar.app"
if [[ ! -d "$app" || "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Contents/Info.plist")" != com.yehornovak.traybar ]]; then
  echo "Traybar не найдена в /Applications" >&2
  exit 1
fi
codesign --verify --strict "$app"
codesign -d -r- "$app"
report=$(mktemp -t traybar-check)
trap 'rm -f "$report"' EXIT
# A short-lived --check process can exit before open starts waiting.
open -n --stdout "$report" "$app" --args --check
for i in {1..50}; do
  if grep -q 'AX: ' "$report"; then
    grep 'AX: ' "$report"
    if grep -q 'AX: true' "$report"; then exit 0; fi
    echo "macOS не подтверждает универсальный доступ для установленной копии." >&2
    exit 2
  fi
  sleep 0.1
done
echo "Приложение не вернуло результат проверки." >&2
exit 1
