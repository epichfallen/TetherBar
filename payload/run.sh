#!/bin/bash
# TetherBar servisi (root, launchd). Telefon USB tethering'de görününce sürücüyü
# başlatır ve internet gelip gelmediğini izler. Wi-Fi hep açık kalır; hangisinin
# kullanılacağını ağ servis sırası belirler (USB önde).
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
BASE="/Library/Application Support/TetherBar"
CLI="$BASE/bin/tetherkit-cli"
PREF="$BASE/ayar"            # kullanıcı yazar; burada yalnızca dosya var mı diye bakılır
NETSVC="$BASE/bin/netservice"
MARK="$BASE/wifi-kapatildi"
YIELD="$BASE/wifi-onde"       # önceliği geçici olarak Wi-Fi'ye verdik
STATUS=/var/run/tetherbar.status
DRVLOG=/var/log/tetherbar-surucu.log
TICK=3

PID=""; IFACE=""; NEWIFS=""

log() { echo "$(date '+%F %T') $*"; }
status() { printf '%s|%s|%s\n' "$1" "$IFACE" "$2" > "$STATUS.tmp"; chmod 644 "$STATUS.tmp"; mv -f "$STATUS.tmp" "$STATUS"; }
wifi_dev() { networksetup -listallhardwareports | awk '/^Hardware Port: Wi-Fi/{getline; print $2; exit}'; }
# Eski sürüm Wi-Fi'yi kapatıyordu; öyle kaldıysa bir kez aç
wifi_restore() {
  [ -e "$MARK" ] || return
  local d; d=$(wifi_dev); [ -n "$d" ] || return
  networksetup -setairportpower "$d" on && rm -f "$MARK"; log "Wi-Fi açıldı"
}
# Normalde USB, Wi-Fi'nin önündedir. Telefonda internet yoksa geçici olarak arkaya alınır.
usb_yield() { [ -e "$YIELD" ] && return; touch "$YIELD"; "$NETSVC" yield && log "öncelik Wi-Fi'ye geçti"; }
usb_prefer() { [ -e "$YIELD" ] || return; "$NETSVC" prefer && rm -f "$YIELD" && log "öncelik USB'ye döndü"; }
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
  usb_prefer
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
  local ip fails=0 oks=0 noip=0 miss=0 up=0 n=0 limit
  while kill -0 "$PID" 2>/dev/null; do
    if [ -e "$PREF/duraklat" ]; then log "kullanıcı duraklattı"; return; fi
    # Kablo çekildi / tethering kapandı mı? (sürücünün kendi fark etmesi uzun sürüyor)
    if phone_present; then miss=0; else miss=$((miss+1)); [ $miss -ge 2 ] && { log "telefon gitti"; return; }; fi

    ip=$(ipconfig getifaddr "$IFACE" 2>/dev/null)
    if [ -z "$ip" ]; then
      # "Android USB" servisi varsa adresi macOS kendisi alır; gelmezse elle iste
      [ $((noip % 5)) = 2 ] && ipconfig set "$IFACE" DHCP
      noip=$((noip+1)); status baglaniyor ""
      if [ $noip -ge 15 ]; then log "IP alınamadı"; return; fi
    else
      noip=0
      # Sorun varken her turda, yoksa ~15 sn'de bir internet kontrolü
      if [ $up = 0 ] || [ $fails -gt 0 ] || [ -e "$YIELD" ] || [ $((n % 5)) = 0 ]; then
        if online; then
          fails=0; oks=$((oks+1))
          [ $up = 0 ] && { log "bağlandı: $IFACE $ip"; up=1; }
          # Kısa süreli gelip gitmelerde ileri geri atlama: üst üste 3 başarı iste
          [ $oks -ge 3 ] && usb_prefer
        else
          oks=0; fails=$((fails+1)); limit=3; [ $up = 0 ] && limit=2
          [ $fails = $limit ] && { log "telefondan internet gelmiyor"; usb_yield; }
        fi
      fi
      if [ -e "$YIELD" ]; then status internetyok "$ip"
      elif [ $up = 1 ]; then status bagli "$ip"
      else status baglaniyor "$ip"; fi
    fi
    n=$((n+1)); sleep $TICK
  done
  log "sürücü durdu"
}

log "servis başladı"
wifi_restore; usb_prefer   # yarım kalan önceki oturumu düzelt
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
