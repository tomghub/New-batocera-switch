#!/bin/bash

BACKTITLE="Foclabroc Switch AppImages Updater"
WORK_DIR="/userdata/system/switch/appimages-updater-temp"
FINAL_DIR="/userdata/system/switch/appimages"
VERSIONS_FILE="$FINAL_DIR/versions.log"
VERSIONS_NEW="$WORK_DIR/versions.new"
STATUS_FILE="$WORK_DIR/status.log"
LOG_FILE="$WORK_DIR/update.log"

# Batocera V3?
IS_V3=0
[[ "$(batocera-info 2>/dev/null | awk '/^Board:/ {print $2}')" == "x86-64-v3" ]] && IS_V3=1

# Migration: Falls versions.log noch im alten Temp-Ordner lag, nach appimages/ holen
[[ ! -f "$VERSIONS_FILE" && -f "$WORK_DIR/versions.log" ]] && cp "$WORK_DIR/versions.log" "$VERSIONS_FILE"

# 1. Bestehende Versionen EINMALIG direkt in RAM-Variablen einlesen
[[ -f "$VERSIONS_FILE" ]] && source "$VERSIONS_FILE"

OLD_CITRON_ID="${CITRON_ID:-$CITRON_VERSION}"
OLD_NIGHTLY_ID="${NIGHTLY_ID:-$NIGHTLY_VERSION}"
OLD_EDEN_ID="${EDEN_ID:-$EDEN_VERSION}"
OLD_EDEN_PGO_ID="${EDEN_PGO_ID:-$EDEN_PGO_VERSION}"
OLD_RYUJINX_ID="${RYUJINX_ID:-$RYUJINX_VERSION}"
OLD_YUZU_ID="${YUZU_ID:-$YUZU_VERSION}"

# Temp-Verzeichnis für diesen Lauf initialisieren
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR" "$FINAL_DIR"
: > "$LOG_FILE"
: > "$STATUS_FILE"
: > "$VERSIONS_NEW"

log() {
    echo "[$(date '+%H:%M:%S')] $1" >> "$LOG_FILE"
}

run_step() {
    local label="$1"
    shift
    local spinner=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏) i=0 pid

    "$@" 2>>"$LOG_FILE" &
    pid=$!

    while kill -0 "$pid" 2>/dev/null; do
        printf 'XXX\n%s\nChecking & downloading files…\n=======================\n \n-->[%s-emu]\n--> %s Working...\nXXX\n' \
            "$GLOBAL_PERCENT" "$label" "${spinner[$i]}"
        i=$(( (i + 1) % ${#spinner[@]} ))
        sleep 0.15
    done

    wait "$pid"
}

wget_step() {
    local url="$1" dest="$2" label="$3"
    log "Downloading $label: $url"
    run_step "$label" wget -nv --tries=3 --timeout=10 --connect-timeout=5 "$url" -O "$dest" || return 1
    chmod +x "$dest"
}

curl_step() {
    local label="$1" outfile="$2"
    shift 2
    run_step "$label" curl "$@" -o "$outfile"
}

json_get() {
    printf '%s\n' "$1" | grep -Eo "\"$2\": *\"[^\"]+\"" | sed -E 's/.*"([^"]+)"$/\1/' | head -n1
}

# Reiner RAM-Vergleich: Ist die Version aktuell und die Datei vorhanden/gültig?
is_current() {
    local online_id="$1" old_id="$2" target="$3"
    [[ -n "$online_id" && "$online_id" == "$old_id" && -f "$target" ]] || return 1
    (( $(du -m "$target" | cut -f1) >= 20 )) || return 1
}

deploy_if_valid() {
    local src="$1"
    local name size_mb

    name=$(basename "$src")
    [[ -f "$src" ]] || { log "ERROR deploy: $name not found"; return 1; }

    size_mb=$(du -m "$src" | cut -f1)
    if (( size_mb < 20 )); then
        log "ERROR deploy: $name too small (${size_mb}MB) – skipped"
        return 1
    fi

    mkdir -p "$FINAL_DIR"
    mv -f "$src" "$FINAL_DIR/$name"
    log "Deployed $name (${size_mb}MB)"
    return 0
}

# Prüft IMMER zuerst, ob die Version bereits aktuell ist.
# Nur bei Änderungen oder fehlender Datei wird überhaupt geladen!
fetch_and_deploy() {
    local label="$1" url="$2" filename="$3" status_key="$4" ver_key="$5" ver_val="$6" id_key="$7" online_id="$8" old_id="$9"
    local target="$FINAL_DIR/$filename"

    # 1. PRÜFUNG VORAB IM RAM: Bereits aktuell?
    if is_current "$online_id" "$old_id" "$target"; then
        log "$label is already up to date ($ver_val)"
        echo "${status_key}=UP_TO_DATE" >> "$STATUS_FILE"
        echo "${ver_key}=${ver_val}" >> "$VERSIONS_NEW"
        echo "${id_key}=${online_id}" >> "$VERSIONS_NEW"
        return 0
    fi

    # 2. DOWNLOAD NUR WENN NICHT AKTUELL:
    log "Update required for $label (installed: ${old_id:-none}, online: $online_id)"
    local dest="$WORK_DIR/$filename"
    if wget_step "$url" "$dest" "$label" && deploy_if_valid "$dest"; then
        echo "${status_key}=OK" >> "$STATUS_FILE"
        echo "${ver_key}=${ver_val}" >> "$VERSIONS_NEW"
        echo "${id_key}=${online_id}" >> "$VERSIONS_NEW"
    else
        log "ERROR $label: download or deploy failed"
        echo "${status_key}=ERROR" >> "$STATUS_FILE"
    fi
}

# ===============================
# EMULATOR UPDATES
# ===============================
update_citron() {
    local tmp="$WORK_DIR/curl.tmp" tag_page appimage_path file_name commit build_date version appimage_url

    log "START Citron AppImage check (x86-64-v3: $IS_V3)"

    if ! curl_step "citron" "$tmp" -fsL --connect-timeout 5 --max-time 15 \
        "https://git.mythrax-rs.org/Citron-NEO/CI/releases/tag/nightly-linux"; then
        log "ERROR Citron: unable to reach release page"
        rm -f "$tmp"
        echo "STATUS_CITRON=ERROR" >> "$STATUS_FILE"
        return
    fi
    tag_page=$(cat "$tmp" 2>/dev/null)
    rm -f "$tmp"

    # 1. Auf v3-Systemen bevorzugt nach dem v3-Build suchen
    if (( IS_V3 )); then
        appimage_path=$(printf '%s\n' "$tag_page" \
            | grep -Eo '/Citron-NEO/CI/releases/download/nightly-linux/Citron[^"'\'' >]+v3\.AppImage' \
            | head -n1)
    else
        appimage_path=$(printf '%s\n' "$tag_page" \
            | grep -Eo '/Citron-NEO/CI/releases/download/nightly-linux/Citron[^"'\'' >]+x86_64\.AppImage' \
            | head -n1)
    fi

    if [[ -z "$appimage_path" ]]; then
        log "ERROR Citron: No compatible AppImage found (v3: $IS_V3)"
        echo "STATUS_CITRON=ERROR" >> "$STATUS_FILE"
        return
    fi

    appimage_url="https://git.mythrax-rs.org${appimage_path}"
    file_name="${appimage_url##*/}"

    commit=$(echo "$file_name" | sed -E 's/^citron_nightly-([0-9a-f]+)-linux.*/\1/')
    [[ "$commit" == "$file_name" ]] && commit=$(echo "$file_name" | grep -Eo '[0-9a-f]{7,40}' | head -n1)
    [[ -z "$commit" ]] && commit="$file_name"

    build_date=$(printf '%s\n' "$tag_page" | grep -Eo 'Date: [0-9]{4}-[0-9]{2}-[0-9]{2}' | head -n1 | sed 's/Date: //')
    [[ -z "$build_date" ]] && build_date=$(printf '%s\n' "$tag_page" | grep -Eo '[0-9]{4}-[0-9]{2}-[0-9]{2}' | head -n1)

    version="${build_date:-nightly-$commit}"

    fetch_and_deploy "citron" "$appimage_url" "citron-emu.AppImage" \
        "STATUS_CITRON" "CITRON_VERSION" "$version" "CITRON_ID" "$commit" "$OLD_CITRON_ID"
}

update_nightly() {
    local tmp="$WORK_DIR/curl.tmp" json release base short raw date url version

    log "START Eden Nightly AppImage check"
    curl_step "eden-nightly" "$tmp" -fsL --connect-timeout 5 --max-time 15 "https://nightly.eden-emu.dev/latest/release.json"
    json=$(cat "$tmp" 2>/dev/null)
    rm -f "$tmp"

    release=$(json_get "$json" "tag_name")
    base=$(json_get "$json" "base")
    base="${base:-https://nightly.eden-emu.dev}"
    short="${release#*.}"

    if [[ -z "$release" || "$short" == "$release" || -z "$short" ]]; then
        log "ERROR Nightly: invalid release.json"
        echo "STATUS_NIGHTLY=ERROR" >> "$STATUS_FILE"
        return
    fi

    raw=$(printf '%s\n' "$json" | grep -Eo '"name": *"Eden Nightly - [^"]+"' | sed -E 's/.*"Eden Nightly - ([^"]+)"$/\1/')
    date=$(date -d "$raw" +%Y-%m-%d 2>/dev/null)
    version="${date:-$release}"
    url="${base}/${release}/Eden-Linux-${short}-amd64-gcc-standard.AppImage"

    fetch_and_deploy "eden-nightly" "$url" "eden-nightly.AppImage" \
        "STATUS_NIGHTLY" "NIGHTLY_DATE" "$version" "NIGHTLY_ID" "$release" "$OLD_NIGHTLY_ID"
}

update_eden() {
    local tmp="$WORK_DIR/curl.tmp" json release base url

    log "START Eden AppImage check"
    curl_step "eden" "$tmp" -fsL --connect-timeout 5 --max-time 15 "https://stable.eden-emu.dev/latest/release.json"
    json=$(cat "$tmp" 2>/dev/null)
    rm -f "$tmp"

    release=$(json_get "$json" "tag_name")
    base=$(json_get "$json" "base")
    base="${base:-https://stable.eden-emu.dev}"

    if [[ -z "$release" ]]; then
        log "ERROR Eden: tag_name not found"
        echo "STATUS_EDEN=ERROR" >> "$STATUS_FILE"
        return
    fi

    CURRENT_EDEN_VER="$release"
    url="${base}/${release}/Eden-Linux-${release}-amd64-gcc-standard.AppImage"

    fetch_and_deploy "eden" "$url" "eden-emu.AppImage" \
        "STATUS_EDEN" "EDEN_VERSION" "$release" "EDEN_ID" "$release" "$OLD_EDEN_ID"
}

update_eden_pgo() {
    local release="${CURRENT_EDEN_VER:-$OLD_EDEN_ID}" url

    log "START Eden PGO AppImage check"
    if [[ -z "$release" ]]; then
        log "ERROR Eden-PGO: Eden version missing"
        echo "STATUS_EDEN_PGO=ERROR" >> "$STATUS_FILE"
        return
    fi

    url="https://stable.eden-emu.dev/${release}/Eden-Linux-${release}-amd64-clang-pgo.AppImage"

    fetch_and_deploy "eden-pgo" "$url" "eden-pgo.AppImage" \
        "STATUS_EDEN_PGO" "EDEN_PGO_VERSION" "$release" "EDEN_PGO_ID" "$release" "$OLD_EDEN_PGO_ID"
}

update_ryujinx() {
    local tmp="$WORK_DIR/curl.tmp" html release url dest target

    log "START Ryujinx AppImage check"
    curl_step "ryujinx" "$tmp" -fsL --connect-timeout 5 --max-time 15 "https://git.ryujinx.app/Ryubing/Canary/releases"
    html=$(cat "$tmp" 2>/dev/null)
    rm -f "$tmp"

    release=$(printf '%s\n' "$html" | grep -oP 'releases/download/\K[0-9.]+' | head -n1)
    if [[ -z "$release" ]]; then
        log "ERROR Ryujinx: version parsing failed"
        echo "STATUS_RYUJINX=ERROR" >> "$STATUS_FILE"
        return
    fi

    # Vorab-Prüfung für Ryujinx
    target="$FINAL_DIR/ryujinx-extracted/usr/bin/Ryujinx"
    if is_current "$release" "$OLD_RYUJINX_ID" "$target"; then
        log "Ryujinx is already up to date ($release)"
        echo "STATUS_RYUJINX=UP_TO_DATE" >> "$STATUS_FILE"
        echo "RYUJINX_VERSION=$release" >> "$VERSIONS_NEW"
        echo "RYUJINX_ID=$release" >> "$VERSIONS_NEW"
        return
    fi

    log "Update required for Ryujinx (installed: ${OLD_RYUJINX_ID:-none}, online: $release)"
    url="https://git.ryujinx.app/Ryubing/Canary/releases/download/${release}/ryujinx-canary-${release}-x64.AppImage"
    dest="$WORK_DIR/ryujinx-emu.AppImage"

    if wget_step "$url" "$dest" "ryujinx-emu" && deploy_if_valid "$dest"; then
        cd "$FINAL_DIR" || { echo "STATUS_RYUJINX=ERROR" >> "$STATUS_FILE"; return; }
        rm -rf ryujinx-extracted
        ./ryujinx-emu.AppImage --appimage-extract 2>>"$LOG_FILE"
        if [[ -d "squashfs-root/usr/bin" ]]; then
            mv squashfs-root ryujinx-extracted
            rm -f ryujinx-emu.AppImage
            chmod +x ryujinx-extracted/usr/bin/Ryujinx 2>/dev/null
            log "Ryujinx extracted and AppImage removed"
        else
            log "WARN: Ryujinx extraction failed, keeping AppImage"
        fi
        chmod +x /userdata/system/switch/extra/ryu_wrapper 2>/dev/null
        echo "STATUS_RYUJINX=OK" >> "$STATUS_FILE"
        echo "RYUJINX_VERSION=$release" >> "$VERSIONS_NEW"
        echo "RYUJINX_ID=$release" >> "$VERSIONS_NEW"
    else
        log "ERROR Ryujinx: download or deploy failed"
        echo "STATUS_RYUJINX=ERROR" >> "$STATUS_FILE"
    fi
}

update_yuzu() {
    log "START Yuzu EA 4176 AppImage check"
    local target="$FINAL_DIR/yuzu-emu.AppImage"
    local expected_md5="9f20b0e6bacd2eb9723637d078d463eb"

    # 1. Lokale Datei per Prüfsumme verifizieren
    if [[ -f "$target" ]]; then
        local current_md5
        current_md5=$(md5sum "$target" 2>/dev/null | awk '{print $1}')
        if [[ "$current_md5" == "$expected_md5" ]]; then
            log "Yuzu verified via MD5 checksum (EA 4176)"
            echo "STATUS_YUZU=UP_TO_DATE" >> "$STATUS_FILE"
            echo "YUZU_VERSION=EA 4176" >> "$VERSIONS_NEW"
            echo "YUZU_ID=EA 4176" >> "$VERSIONS_NEW"
            return
        fi
        log "Yuzu checksum mismatch or corrupted – re-downloading"
    fi

    # 2. Download nur wenn Datei fehlt oder Checksumme nicht stimmte
    fetch_and_deploy "yuzu" \
        "https://gitgud.io/YuzuRemnant/youuuuu-zuuuu-ea-4176/-/raw/master/Linux-Yuzu-EA-4176.AppImage" \
        "yuzu-emu.AppImage" "STATUS_YUZU" "YUZU_VERSION" "EA 4176" "YUZU ID" "EA 4176" "$OLD_YUZU_ID"
}

fmt_line() {
    local label="$1" status="$2" ok_ver="$3" err_msg="$4"
    case "$status" in
        OK)         printf '%-14s : UPDATED ---->(%s)' "$label" "$ok_ver" ;;
        UP_TO_DATE) printf '%-14s : UP TO DATE ->(%s)' "$label" "$ok_ver" ;;
        *)          printf '%-14s : ERROR %s' "$label" "$err_msg" ;;
    esac
}

# ===============================
# RUN UPDATE
# ===============================
run_update() {
    GLOBAL_PERCENT=0
    (
        update_citron;   GLOBAL_PERCENT=17
        update_nightly;  GLOBAL_PERCENT=34
        update_eden;     GLOBAL_PERCENT=50
        update_eden_pgo; GLOBAL_PERCENT=67
        update_ryujinx;  GLOBAL_PERCENT=84
        update_yuzu;     GLOBAL_PERCENT=100
    ) | dialog --backtitle "$BACKTITLE" \
               --title "Updating Switch AppImages" \
               --gauge "\nChecking & downloading files…" 12 60 0

    # Status & Versions für die Anzeige auswerten
    set -a
    source "$STATUS_FILE"
    source "$VERSIONS_NEW"
    set +a

    # Neue Versionen dauerhaft direkt in /userdata/system/switch/appimages/versions.log speichern
    [[ -s "$VERSIONS_NEW" ]] && mv -f "$VERSIONS_NEW" "$VERSIONS_FILE"

    curl -s --max-time 2 http://127.0.0.1:1234/reloadgames >/dev/null 2>&1 || true

    dialog --backtitle "$BACKTITLE" \
           --title "Update completed" \
           --ok-label "OK" \
           --no-collapse \
           --msgbox "$(cat <<EOF

Update Result :

$(fmt_line "Citron-Neo"   "$STATUS_CITRON"   "$CITRON_VERSION"   "[CITRON SERVERS DOWN!!] citron-emu NOT UPDATED")
$(fmt_line "Eden-Nightly" "$STATUS_NIGHTLY"  "$NIGHTLY_DATE"     "eden-nightly NOT UPDATED")
$(fmt_line "Eden"         "$STATUS_EDEN"     "$EDEN_VERSION"     "eden-emu NOT UPDATED")
$(fmt_line "Eden-PGO"     "$STATUS_EDEN_PGO" "$EDEN_PGO_VERSION" "eden-pgo NOT UPDATED")
$(fmt_line "Ryujinx"      "$STATUS_RYUJINX"  "$RYUJINX_VERSION"  "Ryujinx NOT UPDATED")
$(fmt_line "Yuzu"         "$STATUS_YUZU"     "$YUZU_VERSION"     "[YUZU SERVERS DOWN!!] yuzu-emu NOT UPDATED")

Logs : $LOG_FILE
EOF
)" 17 72

    clear
    exit 0
}

# ===============================
# CONFIRMATION
# ===============================
dialog --backtitle "$BACKTITLE" \
       --title "Switch AppImages Updater" \
       --yes-label "Yes" \
       --no-label "No" \
       --yesno "
Do you want to update Switch AppImages?

• Citron
• Eden
• Eden PGO
• Eden Nightly
• Ryujinx
• Yuzu" 15 60

[[ $? -eq 0 ]] && run_update
clear
exit 0
