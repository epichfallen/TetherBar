#!/bin/bash
# TetherBar servisi (root, launchd). Telefon USB tethering'de görününce sürücüyü
# başlatır, IP alır, internet gerçekten geliyorsa Wi-Fi'yi kapatır; telefon
# gidince Wi-Fi'yi açar.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
BASE="/Library/Application Support/TetherBar"
CLI="$BASE/bin/tetherkit-cli"
PREF="$BASE/ayar"            # kullanıcı yazar; burada yalnızca dosya var mı diye bakılır
MARK="$BASE/wifi-kapatildi"  # Wi-Fi'yi biz kapattık (çökme/yeniden başlatma için)
STATUS=/var/run/tetherbar.status
DRVLOG=/var/log/tetherbar-surucu.log
TICK=3

PID=""; IFACE=""; NEWIFS=""

log() { echo "$(date '+%F %T') $*"; }
status() { printf '%s|%s|%s\n' "$1" "$IFACE" "$2" > "$STATUS.tmp"; chmod 644 "$STATUS.tmp"; mv -f "$STATUS.tmp" "$STATUS"; }
wifi_dev() { networksetup -listallhardwareports | awk '/^Hardware Port: Wi-Fi/{getline; print $2; exit}'; }
wifi_off() {
  [ -e "$PREF/wifi-acik-kalsin" ] && return
  local d; d=$(wifi_dev); [ -n "$d" ] || return
  touch "$MARK"; networksetup -setairportpower "$d" off; log "Wi-Fi kapatıldı"
}
wifi_on() {
  [ -e "$MARK" ] || return
  local d; d=$(wifi_dev); [ -n "$d" ] || return
  networksetup -setairportpower "$d" on && rm -f "$MARK"; log "Wi-Fi açıldı"
}
phone_present() { "$CLI" --list 2>/dev/null | grep -q 'Bus [0-9]'; }
feths() { ifconfig -l | tr ' ' '\n' | grep '^feth' | sort -V; }
online() { ping -b "$IFACE" -c 1 -t 3 -q 1.1.1.1 >/dev/null 2>&1 || ping -b "$IFACE" -c 1 -t 3 -q 8.8.8.8 >/dev/null 2>&1; }

disconnect() {
  if [ -n "$PID" ]; then
    kill -TERM "$PID" 2>/dev/null
    for _ in 1 2 3 4 5 6; do kill -0 "$PID" 2>/dev/null || break; sleep 0.5; done
    kill -KILL "$PID" 2>/dev/null
    wait "$PID" 2>/dev/null
    # Sürücü temizleyemediyse yalnızca bizim açtığımız arayüzleri sil
    for i in $NEWIFS; do ifconfig "$i" destroy 2>/dev/null; done
    log "bağlantı kapatıldı"
  fi
  PID=""; IFACE=""; NEWIFS=""
  wifi_on
}
trap 'disconnect; rm -f "$STATUS"; exit 0' TERM INT

connect() {
  local before; before=$(feths)
  log "telefon bulundu, sürücü başlatılıyor"
  "$CLI" --stats 0 --no-color --lang en > "$DRVLOG" 2>&1 &
  PID=$!
  for _ in $(seq 1 20); do
    NEWIFS=$(comm -13 <(echo "$before" | sort) <(feths | sort))
    [ "$(echo "$NEWIFS" | grep -c feth)" -ge 2 ] && break
    kill -0 "$PID" 2>/dev/null || return 1
    sleep 0.5
  done
  IFACE=$(echo "$NEWIFS" | sort -V | head -1)   # ilk açılan: sistem tarafı
  [ -n "$IFACE" ] || return 1
  sleep 1
}

session() {
  local ip fails=0 noip=0 miss=0 wifidone=0 n=0
  while kill -0 "$PID" 2>/dev/null; do
    if [ -e "$PREF/duraklat" ]; then log "kullanıcı duraklattı"; return; fi
    # Ayar bağlıyken "Wi-Fi açık kalsın"a çevrildiyse hemen uygula
    [ -e "$PREF/wifi-acik-kalsin" ] && wifi_on
    # Kablo çekildi / tethering kapandı mı? (sürücünün kendi fark etmesi uzun sürüyor)
    if phone_present; then miss=0; else miss=$((miss+1)); [ $miss -ge 2 ] && { log "telefon gitti"; return; }; fi

    ip=$(ipconfig getifaddr "$IFACE" 2>/dev/null)
    if [ -z "$ip" ]; then
      # ipconfig'in geçici servisi ağ değişiminde düşebilir; ara ara yeniden iste
      [ $((noip % 5)) = 0 ] && ipconfig set "$IFACE" DHCP
      noip=$((noip+1)); status baglaniyor ""
      if [ $noip -ge 15 ]; then log "IP alınamadı"; return; fi
    else
      noip=0
      # Wi-Fi kapanana kadar her turda, sonra ~15 sn'de bir internet kontrolü
      if [ $wifidone = 0 ] || [ $fails -gt 0 ] || [ $((n % 5)) = 0 ]; then
        if online; then
          [ $fails -gt 0 ] && log "internet geri geldi"
          fails=0
          [ $wifidone = 0 ] && { log "bağlandı: $IFACE $ip"; wifi_off; wifidone=1; }
        else
          fails=$((fails+1))
          # Telefonda internet yoksa kullanıcıyı internetsiz bırakma
          [ $fails = 5 ] && { log "telefondan internet gelmiyor"; wifi_on; }
        fi
      fi
      if [ $fails -ge 3 ]; then status internetyok "$ip"
      elif [ $wifidone = 1 ]; then status bagli "$ip"
      else status baglaniyor "$ip"; fi
    fi
    n=$((n+1)); sleep $TICK
  done
  log "sürücü durdu"
}

log "servis başladı"
wifi_on   # önceki oturum Wi-Fi'yi kapalı bıraktıysa düzelt
while true; do
  if [ -e "$PREF/duraklat" ]; then status duraklatildi ""
  elif pgrep -x tetherkit-cli >/dev/null; then status elle ""   # Terminal'den elle açılmış
  elif phone_present; then
    status baglaniyor ""
    connect && session
    disconnect
  else status bekliyor ""; fi
  sleep $TICK
done
