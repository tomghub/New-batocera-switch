#!/bin/bash
export XDG_CONFIG_HOME=/userdata/system/configs
export XDG_DATA_HOME=/userdata/system/configs
export XDG_CACHE_HOME=/userdata/system/.cache
export QT_QPA_PLATFORM="xcb"

exec /userdata/system/switch/appimages/eden-nightly.AppImage

