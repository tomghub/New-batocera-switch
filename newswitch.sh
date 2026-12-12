#!/bin/bash

BACKTITLE="Switch System Installer"
REPO_TAR="https://github.com/tomghub/New-batocera-switch/archive/refs/heads/main.tar.gz"
UPDATER_URL="https://raw.githubusercontent.com/tomghub/New-batocera-switch/main/system/switch/extra/appimage_updater.sh"
LOCAL_UPDATER="/userdata/system/switch/extra/appimage_updater.sh"

dialog --backtitle "$BACKTITLE" \
       --title "Switch System Installation" \
       --yes-label "Yes" \
       --no-label "No" \
       --yesno "
This installer will:

• Safely merge existing Yuzu / Eden / Citron saves & mods
• Keep your BIOS/keys (/userdata/bios/switch) and Switch saves
• Install/update system scripts & symlinks
• Keep your existing Switch settings in batocera.conf
• Launch the Switch AppImages Updater afterwards

Note: Userdata must be on EXT4 or BTRFS (x86_64).

Continue?" 16 74

[[ $? -ne 0 ]] && { clear; exit 0; }

# ===============================
# HELPERS
# ===============================
copy_if_newer_tid() {
    local src_tid="$1" dst_tid="$2" backup_tid="$3"
    if [[ ! -d "$dst_tid" ]]; then
        mkdir -p "${dst_tid%/*}"
        cp -a "$src_tid" "$dst_tid"
    else
        local t_src t_dst
        t_src=$(find "$src_tid" -type f -exec stat -c '%Y' {} + 2>/dev/null | sort -nr | head -n1)
        t_dst=$(find "$dst_tid" -type f -exec stat -c '%Y' {} + 2>/dev/null | sort -nr | head -n1)
        if (( ${t_src:-0} > ${t_dst:-0} )); then
            mkdir -p "${backup_tid%/*}"
            mv "$dst_tid" "$backup_tid"
            cp -a "$src_tid" "$dst_tid"
        fi
    fi
}

link_dir() {
    local target="$1" link="$2"
    mkdir -p "$target" "${link%/*}"
    if [[ -L "$link" ]]; then
        [[ "$(readlink "$link")" == "$target" ]] && return 0
        rm -f "$link"
    elif [[ -e "$link" ]]; then
        rm -rf "$link"
    fi
    ln -s "$target" "$link"
}

collect_unique_dirs() {
    local seen="" real p
    for p in "$@"; do
        [[ -d "$p" ]] || continue
        real=$(readlink -f "$p")
        [[ "$seen" == *"|$real|"* ]] && continue
        seen="${seen}|$real|"
        printf '%s\n' "$real"
    done
}

# ===============================
# 1. MERGE SAVES, MODS & KEYS
# ===============================
merge_all_saves() {
    local backup_dir="/userdata/saves/switch/_merge_backup_$(date +%Y%m%d_%H%M%S)"
    local ec_user="/userdata/saves/switch/eden_citron/save/save_user"
    local ec_sys="/userdata/saves/switch/eden_citron/save/save_system"
    local ec_mods="/userdata/saves/switch/eden_citron/mods"
    local ryu_user="/userdata/saves/switch/ryujinx/save/save_user"
    local ryu_sys="/userdata/saves/switch/ryujinx/save/save_system"
    local ryu_mods="/userdata/saves/switch/ryujinx/mods"

    mkdir -p "$ec_user" "$ec_sys" "$ec_mods" "$ryu_user" "$ryu_sys" "$ryu_mods"

    local ec_user_real ec_mods_real ryu_mods_real
    ec_user_real=$(readlink -f "$ec_user")
    ec_mods_real=$(readlink -f "$ec_mods")
    ryu_mods_real=$(readlink -f "$ryu_mods")

    # --- Yuzu / Eden / Citron User-Saves ---
    mapfile -t user_srcs < <(collect_unique_dirs \
        "$ec_user" \
        "/userdata/saves/yuzu/nand/user/save" \
        "/userdata/saves/eden/nand/user/save" \
        "/userdata/saves/citron/nand/user/save" \
        "/userdata/saves/yuzu" \
        "/userdata/saves/eden" \
        "/userdata/saves/citron" \
        "/userdata/system/configs/yuzu/nand/user/save" \
        "/userdata/system/configs/eden/nand/user/save" \
        "/userdata/system/configs/citron/nand/user/save" \
        "/userdata/system/configs/yuzu-emu/nand/user/save" \
        "/userdata/system/.local/share/yuzu/nand/user/save" \
        "/userdata/system/.local/share/yuzu-early-access/nand/user/save" \
        "/userdata/system/.local/share/eden/nand/user/save" \
        "/userdata/system/.local/share/citron/nand/user/save")

    local target_uuid="" uuid_source="" s d name
    for s in "$ec_user_real" "${user_srcs[@]}"; do
        [[ -d "$s/0000000000000000" ]] || continue
        for d in "$s/0000000000000000"/*; do
            [[ -d "$d" ]] || continue
            name=${d##*/}
            [[ "$name" == "0000000000000000" ]] && continue
            target_uuid="$name"
            uuid_source="$s"
            break 2
        done
    done
    [[ -z "$target_uuid" ]] && target_uuid="00000000000000000000000000000001"

    # System-Save (profiles.dat) nur einmalig übernehmen, wenn Ziel noch leer ist
    if [[ -z "$(ls -A "$ec_sys" 2>/dev/null)" ]]; then
        local sys_candidate=""
        [[ -n "$uuid_source" ]] && sys_candidate="${uuid_source%/user/save}/system/save"
        if [[ -d "$sys_candidate" && -n "$(ls -A "$sys_candidate" 2>/dev/null)" ]]; then
            cp -a "$sys_candidate"/. "$ec_sys"/
        else
            for p in \
                "/userdata/system/configs/yuzu/nand/system/save" \
                "/userdata/system/configs/eden/nand/system/save" \
                "/userdata/system/configs/citron/nand/system/save" \
                "/userdata/system/.local/share/yuzu/nand/system/save" \
                "/userdata/system/.local/share/eden/nand/system/save" \
                "/userdata/system/.local/share/citron/nand/system/save"
            do
                if [[ -d "$p" && -n "$(ls -A "$p" 2>/dev/null)" ]]; then
                    cp -a "$p"/. "$ec_sys"/
                    break
                fi
            done
        fi
    fi

    local prof prof_name out_prof title tid
    for s in "${user_srcs[@]}"; do
        [[ "$s" == "$ec_user_real" ]] && continue
        [[ -d "$s/0000000000000000" ]] || continue
        for prof in "$s/0000000000000000"/*; do
            [[ -d "$prof" ]] || continue
            prof_name=${prof##*/}
            out_prof="$target_uuid"
            [[ "$prof_name" == "0000000000000000" ]] && out_prof="0000000000000000"

            for title in "$prof"/*; do
                [[ -d "$title" ]] || continue
                tid=${title##*/}
                copy_if_newer_tid "$title" \
                    "$ec_user/0000000000000000/$out_prof/$tid" \
                    "$backup_dir/eden_citron/$out_prof/$tid"
            done
        done
    done

    # --- Yuzu / Eden / Citron Mods ---
    mapfile -t mod_srcs < <(collect_unique_dirs \
        "$ec_mods" \
        "/userdata/system/configs/yuzu/load" \
        "/userdata/system/configs/eden/load" \
        "/userdata/system/configs/citron/load" \
        "/userdata/system/configs/yuzu-emu/load" \
        "/userdata/system/.local/share/yuzu/load" \
        "/userdata/system/.local/share/yuzu-early-access/load" \
        "/userdata/system/.local/share/eden/load" \
        "/userdata/system/.local/share/citron/load")

    for s in "${mod_srcs[@]}"; do
        [[ "$s" == "$ec_mods_real" ]] && continue
        cp -an "$s"/. "$ec_mods"/ 2>/dev/null
    done

    # --- Ryujinx Saves (nur übernehmen, wenn Ziel noch leer ist, wegen imkvdb.arc) ---
    if [[ -z "$(ls -A "$ryu_user" 2>/dev/null)" ]]; then
        for p in \
            "/userdata/saves/Ryujinx/bis/user" \
            "/userdata/saves/Ryujinx" \
            "/userdata/system/configs/Ryujinx/bis/user" \
            "/userdata/system/.config/Ryujinx/bis/user"
        do
            if [[ -d "$p" && -n "$(ls -A "$p" 2>/dev/null)" ]]; then
                cp -a "$p"/. "$ryu_user"/
                break
            fi
        done
    fi

    if [[ -z "$(ls -A "$ryu_sys" 2>/dev/null)" ]]; then
        for p in \
            "/userdata/saves/Ryujinx/bis/system/save" \
            "/userdata/system/configs/Ryujinx/bis/system/save" \
            "/userdata/system/.config/Ryujinx/bis/system/save"
        do
            if [[ -d "$p" && -n "$(ls -A "$p" 2>/dev/null)" ]]; then
                cp -a "$p"/. "$ryu_sys"/
                break
            fi
        done
    fi

    mapfile -t ryu_mod_srcs < <(collect_unique_dirs \
        "$ryu_mods" \
        "/userdata/saves/Ryujinx/mods" \
        "/userdata/system/configs/Ryujinx/mods" \
        "/userdata/system/.config/Ryujinx/mods")

    for s in "${ryu_mod_srcs[@]}"; do
        [[ "$s" == "$ryu_mods_real" ]] && continue
        cp -an "$s"/. "$ryu_mods"/ 2>/dev/null
    done

    # --- Keys retten, falls /userdata/bios/switch/keys noch leer ist ---
    if [[ -z "$(ls -A /userdata/bios/switch/keys 2>/dev/null)" ]]; then
        mkdir -p /userdata/bios/switch/keys
        for p in \
            "/userdata/system/configs/yuzu/keys" \
            "/userdata/system/configs/eden/keys" \
            "/userdata/system/configs/citron/keys" \
            "/userdata/system/configs/Ryujinx/system"
        do
            if [[ -d "$p" && -n "$(ls -A "$p" 2>/dev/null)" ]]; then
                cp -an "$p"/*.keys /userdata/bios/switch/keys/ 2>/dev/null
            fi
        done
    fi
}

# ===============================
# 2. do cleanup old files
# ===============================
cleanup_obsolete() {
    local obsolete=(
        /userdata/system/services/foclaswitch
        /userdata/system/switch/configgen
        /userdata/system/switch/extra
        /userdata/system/switch/launch
        /userdata/roms/ports/Sudachi\ Qlauncher.sh
        /userdata/roms/ports/Sudachi\ Qlauncher.sh.keys
        /userdata/roms/ports/Suyu\ Qlauncher.sh
        /userdata/roms/ports/Suyu\ Qlauncher.sh.keys
        /userdata/roms/ports/Switch\ Updater40.sh
        /userdata/roms/ports/Switch\ Updater40.sh.keys
        /userdata/roms/ports/Switch\ Updater.sh
        /userdata/roms/ports/Switch\ Updater.sh.keys
        /userdata/roms/ports/ryujinx_config.sh
        /userdata/roms/ports/ryujinx_config.sh.keys
        /userdata/roms/ports/yuzu_config.sh
        /userdata/roms/ports/yuzu_config.sh.keys
        /userdata/roms/ports/citron_config.sh
        /userdata/roms/ports/citron_config.sh.keys
        /userdata/roms/switch/citron_config.xci_config
        /userdata/roms/switch/citron_config.xci_config.keys
        /userdata/roms/switch/eden_config.xci_config
        /userdata/roms/switch/eden_config.xci_config.keys
        /userdata/roms/switch/eden_qlaunch.xci_config
        /userdata/roms/switch/ryujinx_config.xci_config
        /userdata/roms/switch/ryujinx_config.xci_config.keys

    )
    for path in "${obsolete[@]}"; do
        rm -rf "$path" 2>/dev/null
    done
    rm -rf /userdata/roms/ports/update*yuzu*.sh 2>/dev/null

    #remove app starters from gamelist.xml
    local gl_switch="/userdata/roms/switch/gamelist.xml"
    if [[ -f "$gl_switch" ]] && command -v xmlstarlet >/dev/null 2>&1; then
        for old in ./ryujinx_config.xci_config ./eden_config.xci_config ./citron_config.xci_config ./eden_qlaunch.xci_config; do
        xmlstarlet ed -L -d "/gameList/game[path='$old']" "$gl_switch" 2>/dev/null
    done
    fi
    
    #remove obsolete entry in custom.sh
    local custom="/userdata/system/custom.sh"
    [[ -f "$custom" ]] && sed -i '\|/userdata/system/switch/extra/batocera-switch-startup|d' "$custom"
}

# ===============================
# 3. install SYSTEM-PACK VIA STREAM
# ===============================
install_new_pack() {
    local extract_dir="/tmp/switch_pack_extract"
    local root_dir

    rm -rf "$extract_dir"
    mkdir -p "$extract_dir"

    if ! curl -fsSL --retry 3 "$REPO_TAR" | tar -xz -C "$extract_dir"; then
        dialog --backtitle "$BACKTITLE" --msgbox "\nDownload/extraction failed:\n$REPO_TAR" 8 70
        rm -rf "$extract_dir"
        exit 1
    fi

    root_dir=$(find "$extract_dir" -mindepth 1 -maxdepth 1 -type d | head -n1)
    if [[ ! -d "$root_dir" ]]; then
        dialog --backtitle "$BACKTITLE" --msgbox "\nExtraction failed." 6 50
        rm -rf "$extract_dir"
        exit 1
    fi

    local sub
    for sub in system roms bios saves; do
        [[ -d "$root_dir/$sub" ]] && cp -a "$root_dir/$sub" /userdata/
    done
    rm -rf "$extract_dir"

    [[ -f "$LOCAL_UPDATER" ]] && chmod +x "$LOCAL_UPDATER"
    
    chmod +x /userdata/roms/ports/Switch AppImages Updater.sh \
    /userdata/system/switch/extra/ryu_wrapper \
    /userdata/system/switch/extra/xdgfix/xdg-open \
    /userdata/system/switch/configgen/generators/*.sh \
    /userdata/system/switch/extra/start_*.sh 2>/dev/null

         
    #remove switch xci settings in batocera.conf
    [[ -f /userdata/system/batocera.conf ]] && \
    sed -i '/^switch\[[^]]*\.xci_config/d' /userdata/system/batocera.conf       

    #adds switch.bezel
    local bconf="/userdata/system/batocera.conf"
    if [[ -f "$bconf" ]]; then
        grep -q '^switch\.bezel=' "$bconf" || echo 'switch.bezel=none' >> "$bconf"
    fi

    local xml_bin="/userdata/system/switch/extra/xmlstarlet"
    if [[ -f "$xml_bin" ]]; then
        chmod +x "$xml_bin"
        ln -sf "$xml_bin" /usr/bin/xmlstarlet
    fi

    local gl_ports="/userdata/roms/ports/gamelist.xml"
    [[ -f "$gl_ports" ]] || echo '<?xml version="1.0" encoding="UTF-8"?><gameList></gameList>' > "$gl_ports"

    if command -v xmlstarlet >/dev/null 2>&1; then
        # remove old obsolete entries
        local old
        for old in ./updateryujinx.sh ./updateryujinxavalonia.sh ./batocera-switch-installer.sh \
                   "./Suyu Qlauncher.sh" ./batocera-switch-updater.sh "./Switch Updater.sh" \
                   ./updateyuzuEA.sh ./updateyuzu.sh ./ryujinx_config.sh ./yuzu_config.sh \
                   ./citron_config.sh "./Switch AppImages Updater.sh"
        do
            xmlstarlet ed -L -d "/gameList/game[path='$old']" "$gl_ports" 2>/dev/null
        done

        # add switch updater to gamelist.xml
        xmlstarlet ed -L \
            -s "/gameList" -t elem -n "game" -v "" \
            -s "/gameList/game[last()]" -t elem -n "path" -v "./Switch AppImages Updater.sh" \
            -s "/gameList/game[last()]" -t elem -n "name" -v "Switch Emulator Updater" \
            -s "/gameList/game[last()]" -t elem -n "desc" -v "Script to update Switch emulators." \
            -s "/gameList/game[last()]" -t elem -n "developer" -v "Foclabroc" \
            -s "/gameList/game[last()]" -t elem -n "publisher" -v "Foclabroc" \
            -s "/gameList/game[last()]" -t elem -n "genre" -v "Switch" \
            -s "/gameList/game[last()]" -t elem -n "rating" -v "1.00" \
            -s "/gameList/game[last()]" -t elem -n "region" -v "eu" \
            -s "/gameList/game[last()]" -t elem -n "lang" -v "en" \
            -s "/gameList/game[last()]" -t elem -n "image" -v "./images/updater_app_screen.png" \
            -s "/gameList/game[last()]" -t elem -n "wheel" -v "./images/updater_app_logo.png" \
            -s "/gameList/game[last()]" -t elem -n "thumbnail" -v "./images/updater_app.png" \
            "$gl_ports"
    fi
}

# ===============================
# 4. SYMLINKS only after MERGE
# ===============================
setup_symlinks() {
    link_dir "/userdata/saves/switch/eden_citron/mods"             "/userdata/system/configs/yuzu/load"
    link_dir "/userdata/saves/switch/eden_citron/save/save_user"   "/userdata/system/configs/yuzu/nand/user/save"
    link_dir "/userdata/saves/switch/eden_citron/save/save_system" "/userdata/system/configs/yuzu/nand/system/save"

    link_dir "/userdata/system/configs/yuzu" "/userdata/system/configs/eden"
    link_dir "/userdata/system/configs/yuzu" "/userdata/system/configs/citron"
    link_dir "/userdata/system/configs/yuzu" "/userdata/system/configs/yuzu-emu"

    link_dir "/userdata/saves/switch/ryujinx/save/save_user"   "/userdata/system/configs/Ryujinx/bis/user"
    link_dir "/userdata/saves/switch/ryujinx/save/save_system" "/userdata/system/configs/Ryujinx/bis/system/save"
    link_dir "/userdata/saves/switch/ryujinx/mods"             "/userdata/system/configs/Ryujinx/mods"
}

# ===============================
# Call Routines
# ===============================
dialog --backtitle "$BACKTITLE" --infobox "\n[1/4] Merging saves, mods and keys..." 5 60
merge_all_saves
cleanup_obsolete

dialog --backtitle "$BACKTITLE" --infobox "\n[2/4] Installing Switch system files..." 5 60
install_new_pack

dialog --backtitle "$BACKTITLE" --infobox "\n[3/4] Setting up symlinks..." 5 60
setup_symlinks

dialog --backtitle "$BACKTITLE" --infobox "\n[4/4] Launching AppImages Updater..." 5 60
sleep 1

if [[ -x "$LOCAL_UPDATER" ]]; then
    bash "$LOCAL_UPDATER"
else
    curl -fsSL --retry 3 "$UPDATER_URL" | bash
fi

# reload gamelist.xml
curl -s --max-time 2 http://127.0.0.1:1234/reloadgames >/dev/null 2>&1 || true
clear
exit 0
