#!/bin/bash
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
launchctl bootout system/com.local.tetherbar 2>/dev/null; sleep 5
# Servis kapanırken Wi-Fi'yi açmaya yetişemediyse burada aç
if [ -e "/Library/Application Support/TetherBar/wifi-kapatildi" ]; then
  d=$(networksetup -listallhardwareports | awk '/^Hardware Port: Wi-Fi/{getline; print $2; exit}')
  [ -n "$d" ] && networksetup -setairportpower "$d" on
fi
"/Library/Application Support/TetherBar/bin/netservice" remove
rm -f /Library/LaunchDaemons/com.local.tetherbar.plist /var/run/tetherbar.status /var/log/tetherbar.log /var/log/tetherbar-surucu.log
rm -rf "/Library/Application Support/TetherBar"
