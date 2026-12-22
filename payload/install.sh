#!/bin/bash
# Uygulama tarafından yönetici izniyle çalıştırılır. $1 = kullanıcı uid'i
set -e
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
SRC="$(cd "$(dirname "$0")" && pwd)"; BASE="/Library/Application Support/TetherBar"
P=/Library/LaunchDaemons/com.local.tetherbar.plist
case "$1" in ''|*[!0-9]*) echo "uid eksik"; exit 1;; esac
launchctl bootout system/com.local.tetherbar 2>/dev/null && sleep 2 || true
mkdir -p "$BASE/bin" "$BASE/ayar"
chown root:wheel "$BASE" "$BASE/bin"; chmod 755 "$BASE" "$BASE/bin"
chown "$1" "$BASE/ayar"; chmod 755 "$BASE/ayar"
install -m 755 -o root -g wheel "$SRC/bin/tetherkit-cli" "$SRC/bin/libusb-1.0.0.dylib" "$SRC/bin/netservice" "$BASE/bin/"
install -m 755 -o root -g wheel "$SRC/run.sh" "$BASE/run.sh"
install -m 644 -o root -g wheel "$SRC/com.local.tetherbar.plist" "$P"
# System Settings > Ağ'da "Android USB" girişi. Önce ağ ayarlarını yedekle (ilk yedek korunur).
# Olmazsa kurulum durmaz; bağlantı bu giriş olmadan da çalışır.
[ -e "$BASE/ag-ayarlari-yedek.plist" ] || install -m 600 -o root -g wheel \
  /Library/Preferences/SystemConfiguration/preferences.plist "$BASE/ag-ayarlari-yedek.plist" || true
"$BASE/bin/netservice" add >> /var/log/tetherbar.log 2>&1 || true
"$BASE/bin/netservice" prefer >> /var/log/tetherbar.log 2>&1 || true   # USB, Wi-Fi'den önce
launchctl bootstrap system "$P" || { sleep 3; launchctl bootstrap system "$P"; }
