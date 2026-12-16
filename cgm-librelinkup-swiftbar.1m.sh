#!/bin/bash
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <xbar.title>Continuous Glucose Monitoring</xbar.title>
# <xbar.version>v1.0</xbar.version>
# <xbar.author>Grzegorz Danecki</xbar.author>
# <xbar.author.github>gdanecki</xbar.author.github>
# <xbar.desc>CGM Level in the menu bar</xbar.desc>
# <xbar.dependencies>jq</xbar.dependencies>
# <xbar.abouturl>https://github.com/gdanecki/cgm-librelinkup-swiftbar</xbar.abouturl>

# Europa (większość krajów, w tym Polska)	api-eu.libreview.io
# Europa 2	api-eu2.libreview.io
# Niemcy	api-de.libreview.io
# Francja	api-fr.libreview.io
# USA	api-us.libreview.io
# Kanada	api-ca.libreview.io
# Australia	api-au.libreview.io
# Azja i Pacyfik	api-ap.libreview.io
# Japonia	api-jp.libreview.io
# Bliski Wschód	api-ae.libreview.io
# Ameryka Łacińska	api-la.libreview.io

EMAIL="grzegorz@danecki.pl"

API="https://api-eu.libreview.io"
CACHE="$HOME/.cache/librelinkup"
LAST="$HOME/.cache/librelinkup-last"   # ostatni udany odczyt (używany, gdy brak połączenia)

# Katalog z logiem CSV (data,godzina,wartość). "" = wyłączony. Domyślnie poza katalogiem pluginów (patrz niżej).
LOG_DIR="${LOG_DIR-__DEFAULT__}"

# Alert o niskiej glikemii (okno systemowe). ALERT_LOW=0 wyłącza.
ALERT_LOW=70          # próg, mg/dL: alert gdy odczyt jest poniżej
ALERT_HYST=5          # alert „wraca do gotowości” dopiero od ALERT_LOW + ALERT_HYST
ALERT_REPEAT_MIN=15   # co ile minut powtarzać alert, dopóki glikemia jest niska
ALERT_STATE="$HOME/.cache/librelinkup-alert"

# Język: "" = automatycznie (z ustawień macOS), albo kod pliku z katalogu i18n (np. "en", "pl").
LANG_CODE=""

H=(-s -m 15 -H "Content-Type: application/json" -H "product: llu.android" -H "version: 4.16.0")

# --- i18n: ładowanie tekstów ---------------------------------------------------------------
# SwiftBar uznaje każdy plik w katalogu pluginów za plugin, więc tłumaczenia NIE mogą tam leżeć.
# Katalog i18n szukany kolejno: obok skryptu (po rozwiązaniu dowiązania symbolicznego, czyli w klonie
# repozytorium), w katalogu danych SwiftBara, w ~/.local/share/librelinkup.
src="${BASH_SOURCE[0]}"
while [ -L "$src" ]; do
  t=$(readlink "$src"); [[ $t == /* ]] && src=$t || src="$(dirname "$src")/$t"
done
SCRIPT_DIR="$(cd "$(dirname "$src")" 2>/dev/null && pwd)"
I18N_DIR=""
for d in "$SCRIPT_DIR/i18n" "${SWIFTBAR_PLUGIN_DATA_PATH:+$SWIFTBAR_PLUGIN_DATA_PATH/i18n}" \
         "$HOME/.local/share/librelinkup/i18n"; do
  [ -n "$d" ] && [ -f "$d/en.lang" ] && { I18N_DIR=$d; break; }
done

if [ -z "$LANG_CODE" ]; then
  # Pierwszy preferowany język macOS, np. "pl-PL" => "pl".
  LANG_CODE=$(defaults read -g AppleLanguages 2>/dev/null | sed -n 's/^[[:space:]]*"\{0,1\}\([A-Za-z]\{2,3\}\).*/\1/p' | head -n1 | tr 'A-Z' 'a-z')
fi
# Kod trafia do ścieżki pliku: tylko litery, i musi istnieć odpowiedni plik; w przeciwnym razie angielski.
[[ $LANG_CODE =~ ^[a-z]{2,3}$ && -f "$I18N_DIR/$LANG_CODE.lang" ]] || LANG_CODE="en"
# shellcheck disable=SC1090
source "$I18N_DIR/en.lang" 2>/dev/null          # wartości domyślne dla brakujących kluczy
[ "$LANG_CODE" = "en" ] || source "$I18N_DIR/$LANG_CODE.lang" 2>/dev/null

# tr TEXT KEY=VALUE...  - podstawia {klucz} wartościami (bez eval).
tr_() {
  local out=$1 kv; shift
  for kv in "$@"; do out=${out//"{${kv%%=*}}"/${kv#*=}}; done
  printf '%s' "$out"
}

# Domyślnie poza katalogiem pluginów: katalog danych SwiftBara (SWIFTBAR_PLUGIN_DATA_PATH), a gdy go
# brak (starsze wersje, uruchomienie z terminala) ~/.local/share/librelinkup.
[ "$LOG_DIR" = "__DEFAULT__" ] && LOG_DIR="${SWIFTBAR_PLUGIN_DATA_PATH:-$HOME/.local/share/librelinkup}/log"

# Dopisuje pomiar do log/dd-mm-yyyy.log (CSV, jeden plik na dzień): data, godzina (czas lokalny
# pomiaru), wartość mg/dL.
# Ten sam pomiar (ta sama minuta) nie jest zapisywany dwa razy.
log_reading() {
  local epoch=$1 value=$2 file d t
  [ -n "$LOG_DIR" ] || return 0
  d=$(date -r "$epoch" +%Y-%m-%d) && t=$(date -r "$epoch" +%H:%M) \
    && file="$LOG_DIR/$(date -r "$epoch" +%d-%m-%Y).log" || return 0
  ( umask 077; mkdir -p "$LOG_DIR" || exit 1
    [ -s "$file" ] || echo "date,time,value_mg_dl" > "$file"
    [[ $(tail -n1 "$file") == "$d,$t,"* ]] || echo "$d,$t,$value" >> "$file" ) 2>/dev/null
  return 0
}

# Okno z alertem przy niskiej glikemii. Tylko dla świeżych danych; powtarzane co ALERT_REPEAT_MIN
# minut, a po powrocie powyżej ALERT_LOW + ALERT_HYST stan jest zerowany.
check_alert() {
  local val=$1 arrow=$2 now last=0
  (( ALERT_LOW > 0 )) || return 0
  if (( val >= ALERT_LOW + ALERT_HYST )); then rm -f "$ALERT_STATE"; return 0; fi
  (( val < ALERT_LOW )) || return 0
  now=$(date +%s)
  [ -f "$ALERT_STATE" ] && read -r last < "$ALERT_STATE"
  [[ $last =~ ^[0-9]+$ ]] || last=0
  (( now - last >= ALERT_REPEAT_MIN * 60 )) || return 0
  ( umask 077; mkdir -p "$(dirname "$ALERT_STATE")" && echo "$now" > "$ALERT_STATE" ) 2>/dev/null
  # Teksty jako argumenty osascript (nie wklejane do kodu AppleScript). Wszystko w tle i bez
  # dziedziczenia wyjścia, żeby SwiftBar nie czekał na zamknięcie okna.
  ( afplay /System/Library/Sounds/Basso.aiff &
    osascript -e 'on run argv' \
              -e 'display alert (item 1 of argv) message (item 2 of argv) as critical giving up after 600' \
              -e 'end run' "$T_ALERT_TITLE" "$(tr_ "$T_ALERT_MSG" "v=$val" "a=$arrow")" ) \
    </dev/null >/dev/null 2>&1 &
}

login() {
  local pass resp
  pass=$(security find-generic-password -s librelinkup -a "$EMAIL" -w 2>/dev/null) || return 1
  # Hasło przekazywane przez środowisko i stdin, żeby nie trafiało do argumentów procesów (ps).
  resp=$(LLU_PASS=$pass jq -n --arg e "$EMAIL" '{email:$e,password:env.LLU_PASS}' \
         | curl "${H[@]}" -X POST "$API/llu/auth/login" -d @-)
  local token uid
  token=$(jq -r '.data.authTicket.token // empty' <<<"$resp")
  uid=$(jq -r '.data.user.id // empty' <<<"$resp")
  [ -n "$token" ] || return 1
  mkdir -p "$(dirname "$CACHE")"; umask 077
  printf '%s %s\n' "$token" "$uid" > "$CACHE"
}

fetch() {
  [ -f "$CACHE" ] || return 1
  local token uid aid
  read -r token uid < "$CACHE"
  aid=$(printf %s "$uid" | shasum -a 256 | cut -d' ' -f1)
  curl "${H[@]}" -H "Authorization: Bearer $token" -H "Account-Id: $aid" "$API/llu/connections"
}

data=$(fetch)
if ! jq -e '.data[0].glucoseMeasurement' >/dev/null 2>&1 <<<"$data"; then
  login && data=$(fetch)
fi

m=$(jq -c '.data[0].glucoseMeasurement // empty' <<<"$data" 2>/dev/null)

# Brak odpowiedzi (sieć, API, logowanie): pokaż ostatni znany odczyt z oznaczeniem "offline".
offline=""
if [ -z "$m" ]; then
  m=$(cat "$LAST" 2>/dev/null)
  if [ -z "$m" ]; then
    echo "🩸 ?"; echo "---"; echo "$T_NO_DATA"; exit 0
  fi
  offline=1
fi

val=$(jq -r '.ValueInMgPerDl' <<<"$m" 2>/dev/null)
trend=$(jq -r '.TrendArrow' <<<"$m" 2>/dev/null)
ts=$(jq -r '.Timestamp' <<<"$m" 2>/dev/null)
fts=$(jq -r '.FactoryTimestamp // empty' <<<"$m" 2>/dev/null)   # czas UTC, bez problemu ze strefą

# Dane z API są niezaufane: bash traktuje wartości w (( )) i w indeksie tablicy jako wyrażenia
# arytmetyczne (mogą zawierać $(...)), więc przed użyciem muszą być czystymi liczbami.
if ! [[ $val =~ ^[0-9]{1,4}$ ]]; then
  echo "🩸 ?"; echo "---"; echo "$T_BAD_READING"; exit 0
fi
val=$(( 10#$val ))                   # bez interpretacji zer wiodących jako ósemkowych
[[ $trend =~ ^[1-5]$ ]] || trend=0   # nieznany trend => "?"

# Zapisz zwalidowany, świeży odczyt na wypadek braku połączenia przy kolejnym odświeżeniu.
if [ -z "$offline" ]; then
  ( umask 077; mkdir -p "$(dirname "$LAST")" \
    && printf '%s\n' "$m" > "$LAST.tmp" && mv "$LAST.tmp" "$LAST" ) 2>/dev/null
fi

arrows=("?" "↓" "↘" "→" "↗" "↑")
arrow=${arrows[$trend]}

# Wiek pomiaru w minutach (sensor wysyła odczyt co ~1 min; powyżej progu dane są nieaktualne).
STALE_MIN=10
age=""
if epoch=$(date -j -u -f "%m/%d/%Y %I:%M:%S %p" "$fts" +%s 2>/dev/null); then
  age=$(( ( $(date +%s) - epoch ) / 60 ))
  (( age < 0 )) && age=0   # drobna rozbieżność zegarów
fi

# Log tylko świeżych, zwalidowanych odczytów (nie ostatniego znanego przy braku połączenia).
[ -z "$offline" ] && [ -n "${epoch:-}" ] && log_reading "$epoch" "$val"

age_short=""
if [ -z "$age" ]; then
  age_txt="$T_AGE_UNKNOWN"; stale=" ⚠️"
elif (( age < 1 )); then
  age_txt="$T_JUST_NOW"; stale=""
elif (( age >= 60 )); then
  age_short="$(( age / 60 ))h"
  age_txt=$(tr_ "$T_AGO_HM" "h=$(( age / 60 ))" "m=$(( age % 60 ))"); stale=" ⚠️${age_short}"
else
  age_short="${age}m"
  age_txt=$(tr_ "$T_AGO_MIN" "n=$age"); stale=""
  (( age >= STALE_MIN )) && stale=" ⚠️${age_short}"
fi

# Brak połączenia: zawsze ostrzeżenie, nawet gdy ostatni odczyt jest jeszcze świeży.
if [ -n "$offline" ]; then
  stale=" ⚠️${T_OFFLINE}${age_short:+ $age_short}"
fi

# Alert tylko przy świeżym odczycie (nie offline, nie nieaktualnym).
[ -z "$offline" ] && [ -n "$age" ] && (( age < STALE_MIN )) && check_alert "$val" "$arrow"

color=""
(( val < 70 ))  && color=" | color=red"
(( val > 180 )) && color=" | color=orange"
[ -n "$stale" ] && [ -z "$color" ] && color=" | color=gray"

echo "${val} ${arrow}${stale}${color}"
echo "---"
echo "$T_MEASURED: $ts ($age_txt)"
if [ -n "$offline" ]; then
  echo "$T_OFFLINE_MSG | color=red"
elif [ -n "$stale" ]; then
  echo "$T_STALE_MSG | color=red"
fi
exit 0
