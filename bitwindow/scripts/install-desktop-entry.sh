#!/usr/bin/env bash
# Give BitWindow windows their icon in the GNOME dock: a hidden desktop entry named after the app id.
set -euo pipefail
cd "$(dirname "$0")/.."
app_id=$(sed -n 's/^set(APPLICATION_ID "\(.*\)")$/\1/p' linux/CMakeLists.txt)
share="${XDG_DATA_HOME:-$HOME/.local/share}"
for f in linux/icons/bitwindow-*.png; do
  px=$(basename "$f" .png | sed 's/bitwindow-//')
  install -Dm644 "$f" "$share/icons/hicolor/${px}x${px}/apps/$app_id.png"
done
install -Dm644 /dev/stdin "$share/applications/$app_id.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=BitWindow
Icon=$app_id
Exec=true
NoDisplay=true
StartupWMClass=$app_id
DESKTOP
gtk-update-icon-cache -q -t "$share/icons/hicolor" 2>/dev/null || true
update-desktop-database -q "$share/applications" 2>/dev/null || true
echo "installed $app_id icon and desktop entry under $share"
