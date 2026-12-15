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

H=(-s -m 15 -H "Content-Type: application/json" -H "product: llu.android" -H "version: 4.16.0")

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
    echo "🩸 ?"; echo "---"; echo "Brak danych / błąd logowania / brak połączenia"; exit 0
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
  echo "🩸 ?"; echo "---"; echo "Nieprawidłowy odczyt z API"; exit 0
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

age_short=""
if [ -z "$age" ]; then
  age_txt="wiek nieznany"; stale=" ⚠️"
elif (( age < 1 )); then
  age_txt="przed chwilą"; stale=""
elif (( age >= 60 )); then
  age_short="$(( age / 60 ))h"
  age_txt="$(( age / 60 )) h $(( age % 60 )) min temu"; stale=" ⚠️${age_short}"
else
  age_short="${age}m"
  age_txt="${age} min temu"; stale=""
  (( age >= STALE_MIN )) && stale=" ⚠️${age_short}"
fi

# Brak połączenia: zawsze ostrzeżenie, nawet gdy ostatni odczyt jest jeszcze świeży.
if [ -n "$offline" ]; then
  stale=" ⚠️offline${age_short:+ $age_short}"
fi

color=""
(( val < 70 ))  && color=" | color=red"
(( val > 180 )) && color=" | color=orange"
[ -n "$stale" ] && [ -z "$color" ] && color=" | color=gray"

echo "${val} ${arrow}${stale}${color}"
echo "---"
echo "Pomiar: $ts ($age_txt)"
if [ -n "$offline" ]; then
  echo "⚠️ Brak połączenia z LibreLinkUp, pokazuję ostatni znany odczyt | color=red"
elif [ -n "$stale" ]; then
  echo "⚠️ Dane mogą być nieaktualne | color=red"
fi
exit 0
