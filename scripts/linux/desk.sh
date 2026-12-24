#!/bin/sh
# A screen with no monitor, and what a program needs to show its buttons by name. Source it: . desk.sh
export DISPLAY="${DISPLAY:-:99}" GTK_MODULES=gail:atk-bridge QT_ACCESSIBILITY=1 QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1
Xvfb "$DISPLAY" -screen 0 "${FLISK_SCREEN:-1280x800x24}" >/dev/null 2>&1 &
sleep 1
eval "$(dbus-launch --sh-syntax)"
/usr/libexec/at-spi-bus-launcher --launch-immediately >/dev/null 2>&1 &
openbox >/dev/null 2>&1 &
sleep 1
