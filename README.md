# New-batocera-switch

For Batocera V42&+ only
This version of the code requires a file system for userdata that supports symlinking (EXT4, BTRFS) and is for x86_64 only!!  
This version integrates work from Foclabroc, DreamerCG and Spirit.  It does not include any BIOS, firmware or emulator.  

## EASY INSTALL
From a terminal window, run the following:<br>
```curl -L https://raw.githubusercontent.com/tomghub/New-batocera-switch/refs/heads/main/newswitch.sh | bash```

## Key Changes & Features

### System Installer (`newswitch.sh`)
- **Streamlined single-flow setup (English only):** Removed language/mode menus and extra prompts; automatically launches `appimage_updater.sh` after installation.
- **Direct streaming install (`curl | tar`):** Pulls directly from `tomghub/New-batocera-switch` via `/tmp` without creating `.zip` archives on `/userdata/`.
- **Removed large ZIP bundles:** Dropped the 600 MB firmware/AppImage pack and redundant `Backup_Switch_save_mods_*.zip` archive creation.
- **Safe save & mod merging:**
  - Automatically merges existing saves (`nand/user/save`) and mods (`load`) across `configs/`, `saves/`, and `.local/share/` using symlink detection (`readlink -f`) and newest-timestamp conflict resolution (older conflicts are backed up to `_merge_backup_*`).
  - Preserves `/userdata/bios/`, existing `batocera.conf` settings, and separate save databases (`imkvdb.arc`).
  - Links shared config and save directories into `/userdata/saves/` **after** merging.
- **Removed `.xci_config` apps:** Dropped `.xci_config` entries from `batocera.conf` and `roms/switch/gamelist.xml` (only the Ports updater entry remains).
- **Mouse toggle on controller:** Home+L3 on controller maps to batocera-mouse show/hide
- **Fullscreen toggle on controller:** Home+R3 on controller maps to F11 for fullscreen


### AppImage Updater (`appimage_updater.sh`)
- **Shortened & English-only:** Removed language selection, redundant system-pack downloads, and the separate firmware menu; unified download/progress helpers.
- **Updated emulator downloads:** Added direct AppImage support for legacy builds, switched sources to GitHub releases where applicable, and removed external fallback/device-specific tarballs in favor of direct AppImage extraction.
- **removed `labwc` rules:** Not neccessary for starting applications in F1, keeping code clean.

### Launcher & Desktop (`F1`) Support
- **Batocera v44/v45 (`batocera-launch`) ready:** `switch/launch/run.py` automatically switches between `batocera-launch` (v44+) and `configgen` (< v44), using shared helpers/defaults from `configgen/`.
- **`F1` application start scripts (`start_*.sh`):** Fallback to classic F1 applications as Standard in Batocera
