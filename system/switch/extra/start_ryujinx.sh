#!/bin/bash
export LD_LIBRARY_PATH=/userdata/system/switch/appimages/ryujinx-extracted/usr/lib
export XDG_CONFIG_HOME=/userdata/system/configs
export XDG_DATA_HOME=/userdata/system/configs
export DOTNET_EnableAlternateStackCheck=1

exec /userdata/system/switch/extra/ryu_wrapper /userdata/system/switch/appimages/ryujinx-extracted/usr/bin/Ryujinx

