#!/usr/bin/env bash
# Give BitWindow and each chain app its own name and icon in the GNOME dock: hidden desktop entries named after the app ids.
# Run it in the environment of the instance (regtest-env.sh): a chain entry starts its app in that instance.
# BITWINDOW_EXE names the executable; linux/icons/<chain>.png replaces the logo of a chain.
set -euo pipefail
cd "$(dirname "$0")/.."
die() { echo "install-desktop-entry: $*" >&2; exit 1; }

offset=${BITWINDOW_PORT_OFFSET:-0}
if [[ -n "${BITWINDOW_EXE:-}" ]]; then
  [[ -x "$BITWINDOW_EXE" ]] || die "BITWINDOW_EXE=$BITWINDOW_EXE is no executable"
  exe=$BITWINDOW_EXE
else
  [[ -n "${BITWINDOW_HOME:-}" || "$offset" != 0 ]] ||
    die "no instance env: source regtest-env.sh, or give BITWINDOW_EXE for the default instance"
  exe=$PWD/build/linux/x64/debug/bundle/bitwindow
  [[ -x "$exe" ]] || exe=$PWD/build/linux/x64/release/bundle/bitwindow
  [[ -x "$exe" ]] || die "no BitWindow build under build/linux/x64; build one or give BITWINDOW_EXE"
fi
python3 -c 'import PIL' 2>/dev/null || die "the icons need Python Pillow: sudo apt install python3-pil"

base_id=$(sed -n 's/^set(APPLICATION_ID "\(.*\)")$/\1/p' linux/CMakeLists.txt)
share="${XDG_DATA_HOME:-$HOME/.local/share}"
app_id=$base_id
[[ "$offset" != 0 ]] && app_id+=".p$offset"

# The instance env, as regtest.sh start sets it.
env=()
while IFS= read -r key; do
  [[ "$key" == BITWINDOW_EXE ]] || env+=("$key=${!key}")
done < <(compgen -e | grep -E '^(BITWINDOWD?|ORCHESTRATOR)_' | sort)
datadir=${BITWINDOWD_DATADIR:-${BITWINDOW_REGTEST_DIR:-}}
if [[ -z "${BITWINDOWD_DATADIR:-}" && -n "$datadir" ]]; then
  env+=("BITWINDOWD_DATADIR=$datadir" BITWINDOW_DEFAULT_NETWORK=regtest BITWINDOWD_LOG_CONSOLE=1)
fi

# One Exec argument, quoted and escaped as the desktop entry spec asks.
arg() {
  local a=$1
  if [[ ! "$a" =~ ^[A-Za-z0-9_/.,:=+@-]+$ ]]; then
    a=${a//\\/\\\\} a=${a//\"/\\\"} a=${a//\`/\\\`} a=${a//\$/\\\$}
    a="\"${a//\\/\\\\}\""
  fi
  printf '%s' "${a//%/%%}"
}

entry() { # <id> <name> <exec>
  install -Dm644 /dev/stdin "$share/applications/$1.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=$2
Icon=$1
Exec=$3
NoDisplay=true
StartupWMClass=$1
DESKTOP
}

for f in linux/icons/bitwindow-*.png; do
  px=$(basename "$f" .png | sed 's/bitwindow-//')
  install -Dm644 "$f" "$share/icons/hicolor/${px}x${px}/apps/$app_id.png"
done
entry "$app_id" BitWindow true

# Each hosted chain, as <registry key>:<app name>, an underscore for each space of the name.
for chain in thunder:Thunder bitnames2:BitNames_II bitassets:BitAssets truthcoin:Truthcoin zside:ZSide photon:Photon \
  coinshift:CoinShift sidepot:Sidepot; do
  key=${chain%%:*} name=${chain#*:} name=${name//_/ }
  src=linux/icons/$key.png
  [[ -f "$src" ]] || src=../$key/assets/$key.png
  # BitNames II wears the BitNames icon.
  [[ -f "$src" ]] || src=../${key%%[0-9]*}/assets/${key%%[0-9]*}.png
  [[ -f "$src" ]] || src=$name
  python3 scripts/chain-icon.py "$src" "$share/icons/hicolor" "$app_id.$key"
  cmd=()
  ((${#env[@]})) && cmd+=(env "${env[@]}")
  cmd+=("$exe" "--sidechain-window=$key")
  [[ -n "$datadir" ]] && cmd+=("--log=$datadir/chains/$key.log")
  exec_line=""
  for a in "${cmd[@]}"; do exec_line+="${exec_line:+ }$(arg "$a")"; done
  entry "$app_id.$key" "$name" "$exec_line"
done

gtk-update-icon-cache -q -t "$share/icons/hicolor" 2>/dev/null || true
update-desktop-database -q "$share/applications" 2>/dev/null || true
echo "installed the desktop entries of $app_id and its chain apps under $share"
