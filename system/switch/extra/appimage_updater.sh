#!/bin/bash

BACKTITLE="Foclabroc Switch AppImages Updater"
WORK_DIR="/userdata/system/switch/appimages-updater-temp"
FINAL_DIR="/userdata/system/switch/appimages"
LOG_FILE="$WORK_DIR/update.log"
VERSIONS_FILE="$WORK_DIR/versions.log"
STATUS_FILE="$WORK_DIR/status.log"

rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"
: > "$LOG_FILE"
: > "$VERSIONS_FILE"
: > "$STATUS_FILE"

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
        printf 'XXX\n%s\nDownloading files…\n=======================\n \n-->[%s-emu]\n--> %s Download in progress...\nXXX\n' \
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

fetch_and_deploy() {
    local label="$1" url="$2" filename="$3" status_key="$4" ver_key="$5" ver_val="$6"
    local dest="$WORK_DIR/$filename"

    if wget_step "$url" "$dest" "$label" && deploy_if_valid "$dest"; then
        echo "${status_key}=OK" >> "$STATUS_FILE"
        [[ -n "$ver_key" ]] && echo "${ver_key}=${ver_val}" >> "$VERSIONS_FILE"
    else
        log "ERROR $label: download or deploy failed"
        echo "${status_key}=ERROR" >> "$STATUS_FILE"
    fi
}

# ===============================
# WINDOW RULES
# ===============================
install_windowrules() {
    log "Starting installing window rules"

    local SERVICE_FILE="/userdata/system/services/custom_service"
    local RULES_SCRIPT="/userdata/system/switch/extra/windowrules.sh"
    local XMLSTARLET="/userdata/system/switch/extra/xmlstarlet"
    local ARCH_LEVEL

    [[ -f "$XMLSTARLET" ]] && chmod +x "$XMLSTARLET"
    ARCH_LEVEL=$(batocera-info | awk '/^Board:/ {print $2}')

    if [[ "$ARCH_LEVEL" == "x86-64-v3" ]]; then
        mkdir -p /userdata/system/switch/extra /userdata/system/services

        cat <<'EOF' > "$RULES_SCRIPT"
#!/bin/bash
RC_XML="/userdata/system/.config/labwc/rc.xml"
XMLSTARLET="/userdata/system/switch/extra/xmlstarlet"

[ -f "$RC_XML" ] || /etc/init.d/S14labwc start

if [ -f "$RC_XML" ] && [ -x "$XMLSTARLET" ] && ! grep -qF 'identifier="*citron*"' "$RC_XML"; then
    "$XMLSTARLET" ed -L \
        -s "/labwc_config/windowRules" -t elem -n "windowRule" -v "" \
        -s "/labwc_config/windowRules/windowRule[last()]" -t attr -n "identifier" -v "*citron*" \
        -s "/labwc_config/windowRules/windowRule[last()]" -t attr -n "serverDecoration" -v "yes" \
        "$RC_XML"

    LABWC_PID=$(pgrep -o -x labwc)
    [ -n "$LABWC_PID" ] && LABWC_PID="$LABWC_PID" labwc --reconfigure
fi
EOF
        chmod +x "$RULES_SCRIPT"
        [[ -f "$SERVICE_FILE" ]] || echo '#!/bin/bash' > "$SERVICE_FILE"

        if grep -qF "# >>> FOCLABROC LABWC WINDOW RULES >>>" "$SERVICE_FILE" && \
           grep -qF "# <<< FOCLABROC LABWC WINDOW RULES <<<" "$SERVICE_FILE"; then
            sed -i '/# >>> FOCLABROC LABWC WINDOW RULES >>>/,/# <<< FOCLABROC LABWC WINDOW RULES <<</d' "$SERVICE_FILE"
        fi

        grep -qF "$RULES_SCRIPT" "$SERVICE_FILE" || \
            printf '\n[ -x %s ] && %s\n' "$RULES_SCRIPT" "$RULES_SCRIPT" >> "$SERVICE_FILE"

        chmod +x "$SERVICE_FILE"
        batocera-services enable custom_service
        "$RULES_SCRIPT"
    else
        log "Architecture ${ARCH_LEVEL:-unknown} — windowrules.sh skipped"
        rm -f "$RULES_SCRIPT"
        if [[ -f "$SERVICE_FILE" ]]; then
            sed -i "\|$RULES_SCRIPT|d" "$SERVICE_FILE"
            [[ -z "$(grep -vE '^\s*#!/bin/bash\s*$|^\s*$' "$SERVICE_FILE")" ]] && rm -f "$SERVICE_FILE"
        fi
    fi

    echo "STATUS_SYS=OK" >> "$STATUS_FILE"
}

# ===============================
# EMULATOR UPDATES
# ===============================
update_citron() {
    local tmp="$WORK_DIR/curl.tmp" assets_page appimage_path commit build_date version

    log "START Citron AppImage update"
    curl_step "citron" "$tmp" -Ls --connect-timeout 5 --max-time 15 \
        "https://github.com/NextendoNetwork/citron-nextendo/releases/expanded_assets/nightly-linux"
    assets_page=$(cat "$tmp" 2>/dev/null)

    appimage_path=$(printf '%s\n' "$assets_page" \
        | grep -Eo '/NextendoNetwork/citron-nextendo/releases/download/nightly-linux/citron_nightly-[0-9a-f]+-linux-x86_64_v3\.AppImage' \
        | head -n1)

    if [[ -z "$appimage_path" ]]; then
        log "ERROR Citron: AppImage asset not found"
        echo "STATUS_CITRON=ERROR" >> "$STATUS_FILE"
        return
    fi

    commit=$(echo "${appimage_path##*/}" | sed -E 's/^citron_nightly-([0-9a-f]+)-linux.*/\1/')

    curl_step "citron" "$tmp" -Ls --connect-timeout 5 --max-time 15 \
        "https://github.com/NextendoNetwork/citron-nextendo/releases/tag/nightly-linux"
    build_date=$(grep -Eo 'Date: [0-9]{4}-[0-9]{2}-[0-9]{2}' "$tmp" 2>/dev/null | head -n1 | sed 's/Date: //')
    rm -f "$tmp"

    version="${build_date:-nightly-$commit}"
    fetch_and_deploy "citron" "https://github.com${appimage_path}" "citron-emu.AppImage" \
        "STATUS_CITRON" "CITRON_VERSION" "$version"
}

update_nightly() {
    local tmp="$WORK_DIR/curl.tmp" json release base short raw date url

    log "START Eden Nightly AppImage update"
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
    url="${base}/${release}/Eden-Linux-${short}-amd64-gcc-standard.AppImage"

    if ! curl_step "eden-nightly" /dev/null -fsLI --connect-timeout 5 --max-time 15 "$url"; then
        log "ERROR Nightly: unreachable ($url)"
        echo "STATUS_NIGHTLY=ERROR" >> "$STATUS_FILE"
        return
    fi

    fetch_and_deploy "eden-nightly" "$url" "eden-nightly.AppImage" \
        "STATUS_NIGHTLY" "NIGHTLY_DATE" "${date:-$release}"
}

update_eden() {
    local tmp="$WORK_DIR/curl.tmp" json release base url

    log "START Eden AppImage update"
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

    url="${base}/${release}/Eden-Linux-${release}-amd64-gcc-standard.AppImage"
    if ! curl_step "eden" /dev/null -fsLI --connect-timeout 5 --max-time 15 "$url"; then
        log "ERROR Eden: unreachable ($url)"
        echo "STATUS_EDEN=ERROR" >> "$STATUS_FILE"
        return
    fi

    fetch_and_deploy "eden" "$url" "eden-emu.AppImage" "STATUS_EDEN" "EDEN_VERSION" "$release"
}

update_eden_pgo() {
    local release url

    log "START Eden PGO AppImage update"
    release=$(grep '^EDEN_VERSION=' "$VERSIONS_FILE" | cut -d= -f2)

    if [[ -z "$release" ]]; then
        log "ERROR Eden-PGO: Eden version missing"
        echo "STATUS_EDEN_PGO=ERROR" >> "$STATUS_FILE"
        return
    fi

    url="https://stable.eden-emu.dev/${release}/Eden-Linux-${release}-amd64-clang-pgo.AppImage"
    if ! curl_step "eden-pgo" /dev/null -fsLI --connect-timeout 5 --max-time 15 "$url"; then
        log "ERROR Eden-PGO: unreachable ($url)"
        echo "STATUS_EDEN_PGO=ERROR" >> "$STATUS_FILE"
        return
    fi

    fetch_and_deploy "eden-pgo" "$url" "eden-pgo.AppImage" "STATUS_EDEN_PGO" "EDEN_PGO_VERSION" "$release"
}

update_ryujinx() {
    local tmp="$WORK_DIR/curl.tmp" html release url dest

    log "START Ryujinx AppImage update"
    curl_step "ryujinx" "$tmp" -fsL --connect-timeout 5 --max-time 15 "https://git.ryujinx.app/Ryubing/Canary/releases"
    html=$(cat "$tmp" 2>/dev/null)
    rm -f "$tmp"

    release=$(printf '%s\n' "$html" | grep -oP 'releases/download/\K[0-9.]+' | head -n1)
    url="https://git.ryujinx.app/Ryubing/Canary/releases/download/${release}/ryujinx-canary-${release}-x64.AppImage"
    dest="$WORK_DIR/ryujinx-emu.AppImage"

    if [[ -n "$release" ]] && wget_step "$url" "$dest" "ryujinx-emu" && deploy_if_valid "$dest"; then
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
        echo "RYUJINX_VERSION=$release" >> "$VERSIONS_FILE"
    else
        log "ERROR Ryujinx: download or deploy failed"
        echo "STATUS_RYUJINX=ERROR" >> "$STATUS_FILE"
    fi
}

update_yuzu() {
    log "START Yuzu EA 4176 AppImage download"
    fetch_and_deploy "yuzu" \
        "https://gitgud.io/YuzuRemnant/youuuuu-zuuuu-ea-4176/-/raw/master/Linux-Yuzu-EA-4176.AppImage" \
        "yuzu-emu.AppImage" "STATUS_YUZU" "YUZU_VERSION" "EA 4176"
}

fmt_line() {
    local label="$1" status="$2" ok_ver="$3" err_msg="$4"
    if [[ "$status" == "OK" ]]; then
        printf '%-14s : OK ---->(%s)' "$label" "$ok_ver"
    else
        printf '%-14s : ERROR %s' "$label" "$err_msg"
    fi
}

# ===============================
# RUN UPDATE
# ===============================
run_update() {
    GLOBAL_PERCENT=0
    (
        install_windowrules; GLOBAL_PERCENT=15
        update_citron;       GLOBAL_PERCENT=30
        update_nightly;      GLOBAL_PERCENT=45
        update_eden;         GLOBAL_PERCENT=60
        update_eden_pgo;     GLOBAL_PERCENT=75
        update_ryujinx;      GLOBAL_PERCENT=90
        update_yuzu;         GLOBAL_PERCENT=100
    ) | dialog --backtitle "$BACKTITLE" \
               --title "Updating Switch AppImages" \
               --gauge "\nDownloading files…" 12 60 0

    set -a
    source "$STATUS_FILE"
    source "$VERSIONS_FILE"
    set +a

    [[ "$STATUS_SYS" == "OK" ]] && SYS_LINE="System files   : OK" || SYS_LINE="System files   : Update failed"

    curl -s --max-time 2 http://127.0.0.1:1234/reloadgames >/dev/null 2>&1 || true

    dialog --backtitle "$BACKTITLE" \
           --title "Update completed" \
           --ok-label "OK" \
           --no-collapse \
           --msgbox "$(cat <<EOF

Update Result :

$SYS_LINE

$(fmt_line "Citron-Neo"   "$STATUS_CITRON"   "$CITRON_VERSION"   "[CITRON SERVERS DOWN!!] citron-emu NOT UPDATED")
$(fmt_line "Eden-Nightly" "$STATUS_NIGHTLY"  "$NIGHTLY_DATE"     "eden-nightly NOT UPDATED")
$(fmt_line "Eden"         "$STATUS_EDEN"     "$EDEN_VERSION"     "eden-emu NOT UPDATED")
$(fmt_line "Eden-PGO"     "$STATUS_EDEN_PGO" "$EDEN_PGO_VERSION" "eden-pgo NOT UPDATED")
$(fmt_line "Ryujinx"      "$STATUS_RYUJINX"  "$RYUJINX_VERSION"  "Ryujinx NOT UPDATED")
$(fmt_line "Yuzu"         "$STATUS_YUZU"     "$YUZU_VERSION"     "[YUZU SERVERS DOWN!!] yuzu-emu NOT UPDATED")

Logs : $LOG_FILE
EOF
)" 19 72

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
