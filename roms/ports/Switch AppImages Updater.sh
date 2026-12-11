#!/usr/bin/env bash

updater="/userdata/system/switch/extra/appimage_updater.sh"
url="https://raw.githubusercontent.com/tomghub/New-batocera-switch/main/system/switch/extra/appimage_updater.sh"
tmp_file="/tmp/appimage_updater.tmp"

# download into tmp file to make sure download succeeds before overwriting ist
if wget -q --timeout=10 --tries=2 -O "$tmp_file" "$url" && [[ -s "$tmp_file" ]]; then
    mkdir -p "$(dirname "$updater")"
    mv -f "$tmp_file" "$updater"
    chmod +x "$updater"
else
    rm -f "$tmp_file"
fi

if [[ ! -f "$updater" ]]; then
    echo "ERROR: Updater script not found and download failed."
    exit 1
fi

export DISPLAY="${DISPLAY:-:0}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/var/run}"

xterm -fullscreen -bg black -fg white -fa "DejaVuSansMono" -fs 12 -en UTF-8 -e "bash '$updater'"
exit 0
