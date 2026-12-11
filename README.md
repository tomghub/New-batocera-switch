# New-batocera-switch

For Batocera V42&+ only
This version of the code requires a file system for userdata that supports symlinking (EXT4, BTRFS) and is for x86_64 only!!  
This version integrates work from Foclabroc, DreamerCG and Spirit.  It does not include the bios keys.  

## EASY INSTALL
From a terminal window, run the following:<br>
```curl -L https://raw.githubusercontent.com/tomghub/New-batocera-switch/refs/heads/main/newswitch.sh | bash```

## Key Changes & Features

### System Installer (`newswitch.sh`)
- **Streamlined single-flow setup (English only):** Removed language/mode menus and extra prompts; automatically launches `appimage_updater.sh` after installation.
- **Direct streaming install (`curl | tar`):** Pulls directly from `tomghub/New-batocera-switch` via `/tmp` without creating `.zip` archives on `/userdata/`.
- **Removed large ZIP bundles:** Dropped the 600 MB firmware/AppImage pack and redundant `Backup_Switch_save_mods_*.zip` archive creation.
- **Safe save & mod merging:**
  - Automatically merges existing **Yuzu / Eden / Citron** saves (`nand/user/save`) and mods (`load`) across `configs/`, `saves/`, and `.local/share/` using symlink detection (`readlink -f`) and newest-timestamp conflict resolution (older saves are backed up to `_merge_backup_*`).
  - Preserves `/userdata/bios/switch/`, existing `batocera.conf` Switch settings, and Ryujinx saves (`imkvdb.arc`).
  - Sets up symlinks (`eden`, `citron`, `yuzu-emu` -> `configs/yuzu` -> `/userdata/saves/switch/`) **after** merging.
- **Removed `.xci_config` apps:** Dropped `.xci_config` entries from `batocera.conf` and `roms/switch/gamelist.xml` (only the Ports updater entry remains).

### AppImage Updater (`appimage_updater.sh`)
- **Shortened & English-only:** Removed language selection, redundant system-pack downloads, and the separate firmware menu; unified download/progress helpers.
- **Added Yuzu EA 4176:** Re-added `update_yuzu()` (direct download from `gitgud.io`) and fixed the update loop & result summary.
- **Updated Citron & simplified Ryujinx:** Switched Citron to GitHub (`NextendoNetwork/citron-nextendo`) and removed Ryujinx fallback/Steam Deck tarballs in favor of direct Ryubing Canary AppImage extraction.
- **Lightweight `labwc` rules:** Uses a minimal `windowrules.sh` script on `x86-64-v3` instead of an inline `custom_service` block.

### Launcher & Desktop (`F1`) Support
- **Batocera v44/v45 (`batocera-launch`) ready:** `switch/launch/run.py` automatically switches between `batocera-launch` (v44+) and `configgen` (< v44), using shared helpers/defaults from `configgen/`.
- **Clean `F1` start scripts (`start_*.sh`):** Enforces `XDG_CONFIG_HOME` & `XDG_DATA_HOME=/userdata/system/configs` (plus `LD_LIBRARY_PATH`, `.NET` flags, and `ryu_wrapper` for Ryujinx) so desktop launches share the same saves, keys, and configs as EmulationStation.
