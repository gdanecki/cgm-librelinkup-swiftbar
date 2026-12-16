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

# SwiftBar często uruchamia pluginy z ograniczonym PATH (brak jq z Homebrew).
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

# --- Ustawienia ----------------------------------------------------------------------------
# Źródła (od najważniejszego): zmienne środowiskowe, plik ~/.config/librelinkup.conf, wartości domyślne
# poniżej. Plik to proste linie KLUCZ=wartość (patrz librelinkup.conf.example); jest PARSOWANY, nie
# wykonywany. Przykład z terminala: LLU_EMAIL=you@example.com ./cgm-librelinkup-swiftbar.1m.sh
CONF="${LLU_CONFIG:-$HOME/.config/librelinkup.conf}"
if [ -r "$CONF" ]; then
  conf_re='^[[:space:]]*([A-Z_]+)[[:space:]]*=[[:space:]]*(.*)$'
  while IFS= read -r line || [ -n "$line" ]; do
    line=${line%$'\r'}
    [[ $line =~ $conf_re ]] || continue          # komentarze (#) i puste linie pomijane
    k=${BASH_REMATCH[1]}; v=${BASH_REMATCH[2]}
    v=${v%"${v##*[![:space:]]}"}                 # bez spacji na końcu
    case $v in \"*\"|\'*\') v=${v:1:${#v}-2} ;; esac   # bez otaczających cudzysłowów
    case $k in
      LLU_EMAIL|LLU_REGION|GLUCOSE_LOW|GLUCOSE_HIGH|ALERT_LOW_ON|ALERT_HIGH_ON|ALERT_NODATA_MIN|\
      ALERT_REPEAT_MIN|ALERT_HYST|STALE_MIN|LOG_ENABLED|LOG_DIR|LANG_CODE)
        [ -z "${!k+x}" ] && printf -v "$k" %s "$v" ;;   # zmienna środowiskowa ma pierwszeństwo
    esac
  done < "$CONF"
fi

num()  { local n=$1; [[ ${!n-} =~ ^[0-9]+$ ]] && printf -v "$n" %d "$((10#${!n}))" || printf -v "$n" %s "$2"; }
flag() { case ${!1-} in 1|true|TRUE|True|yes|on) printf -v "$1" 1;; 0|false|FALSE|False|no|off) printf -v "$1" 0;; *) printf -v "$1" %s "$2";; esac; }

num GLUCOSE_LOW 70          # mg/dL: poniżej = czerwony i alert niskiej
num GLUCOSE_HIGH 180        # mg/dL: powyżej = pomarańczowy i alert wysokiej
flag ALERT_LOW_ON 1
flag ALERT_HIGH_ON 0
num ALERT_NODATA_MIN 20     # 0 = alert braku danych wyłączony
num ALERT_REPEAT_MIN 15
num ALERT_HYST 5
num STALE_MIN 10            # po tylu minutach odczyt jest nieaktualny
# Alert braku danych nie może wyprzedzać progu nieaktualności, inaczej nigdy by się nie uruchomił
# (odczyt młodszy niż STALE_MIN jest „świeży” i podlega alertom progowym).
(( ALERT_NODATA_MIN > 0 && ALERT_NODATA_MIN < STALE_MIN )) && ALERT_NODATA_MIN=$STALE_MIN
flag LOG_ENABLED 1
LOG_DIR="${LOG_DIR:-}"      # puste = domyślny katalog (patrz niżej)
LANG_CODE="${LANG_CODE:-}"  # puste = automatycznie z ustawień macOS
EMAIL="${LLU_EMAIL:-}"

# Region => host API. Nieznana wartość = Europa. (eu: większość Europy z Polską, eu2: Europa 2, de, fr,
# us, ca, au, ap: Azja i Pacyfik, jp, ae: Bliski Wschód, la: Ameryka Łacińska)
case ${LLU_REGION:-eu} in
  eu|eu2|de|fr|us|ca|au|ap|jp|ae|la) REGION=${LLU_REGION:-eu} ;;
  *) REGION=eu ;;
esac
API="https://api-$REGION.libreview.io"
# Serwer potrafi przekierować konto do innego regionu (odpowiedź logowania z data.redirect). Zapamiętany
# region obowiązuje tylko dopóki w konfiguracji jest ten sam region, dla którego go zapisano.
REGION_CACHE="$HOME/.cache/librelinkup-region"
if [ -r "$REGION_CACHE" ]; then
  read -r rc_cfg rc_dest < "$REGION_CACHE"
  [[ $rc_cfg == "$REGION" && $rc_dest =~ ^[a-z0-9]{2,5}$ ]] && API="https://api-$rc_dest.libreview.io"
fi

CACHE="$HOME/.cache/librelinkup"
LAST="$HOME/.cache/librelinkup-last"             # ostatni udany odczyt (używany, gdy brak połączenia)
LOGIN_FAIL="$HOME/.cache/librelinkup-loginfail"  # "czas rodzaj kod" ostatniej odrzuconej próby logowania (backoff)
LOGIN_BACKOFF_MIN=10                             # tyle minut przerwy po odrzuconym logowaniu
ALERT_STATE="$HOME/.cache/librelinkup-alert"     # + sufiks .low / .high / .nodata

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

# load_lang PLIK: wczytuje linie T_KLUCZ="wartość". Plik jest PARSOWANY, nie wykonywany (bez source/eval),
# więc cudzy plik tłumaczenia nie uruchomi kodu; $(...) i `...` w wartościach pozostają zwykłym tekstem.
# Znak "|" jest usuwany, bo w linii menu SwiftBar zaczynałby parametry (np. shell=).
load_lang() {
  local line k v re='^(T_[A-Z0-9_]+)=(.*)$'
  [ -r "$1" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line=${line%$'\r'}
    [[ $line =~ $re ]] || continue
    k=${BASH_REMATCH[1]}; v=${BASH_REMATCH[2]}
    case $v in \"*\"|\'*\') v=${v:1:${#v}-2} ;; esac
    printf -v "$k" %s "${v//|/}"
  done < "$1"
}
load_lang "$I18N_DIR/en.lang"                    # wartości domyślne dla brakujących kluczy
[ "$LANG_CODE" = "en" ] || load_lang "$I18N_DIR/$LANG_CODE.lang"

# tr TEXT KEY=VALUE...  - podstawia {klucz} wartościami (bez eval).
tr_() {
  local out=$1 kv; shift
  for kv in "$@"; do out=${out//"{${kv%%=*}}"/${kv#*=}}; done
  printf '%s' "$out"
}

# Domyślnie poza katalogiem pluginów: katalog danych SwiftBara (SWIFTBAR_PLUGIN_DATA_PATH), a gdy go
# brak (starsze wersje, uruchomienie z terminala) ~/.local/share/librelinkup.
(( LOG_ENABLED )) || LOG_DIR=""
[ -z "$LOG_DIR" ] && (( LOG_ENABLED )) && LOG_DIR="${SWIFTBAR_PLUGIN_DATA_PATH:-$HOME/.local/share/librelinkup}/log"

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

# --- alerty ---------------------------------------------------------------------------------
# alert_due KIND: 0, jeśli od ostatniego alertu tego rodzaju minęło ALERT_REPEAT_MIN; zapisuje czas.
alert_due() {
  local f="$ALERT_STATE.$1" now last=0
  now=$(date +%s)
  [ -f "$f" ] && read -r last < "$f"
  [[ $last =~ ^[0-9]+$ ]] || last=0
  (( now - last >= ALERT_REPEAT_MIN * 60 )) || return 1
  ( umask 077; mkdir -p "$(dirname "$f")" && echo "$now" > "$f" ) 2>/dev/null
  return 0
}
alert_clear() { rm -f "$ALERT_STATE.$1"; }

# show_alert TITLE MESSAGE: teksty jako argumenty osascript (nie wklejane do kodu AppleScript).
# Wszystko w tle i bez dziedziczenia wyjścia, żeby SwiftBar nie czekał na zamknięcie okna.
show_alert() {
  ( afplay /System/Library/Sounds/Basso.aiff &
    osascript -e 'on run argv' \
              -e 'display alert (item 1 of argv) message (item 2 of argv) as critical giving up after 600' \
              -e 'end run' "$1" "$2" ) </dev/null >/dev/null 2>&1 &
}

# Alerty progowe; wywoływane tylko dla świeżego odczytu.
check_alert() {
  local val=$1 arrow=$2 msg
  alert_clear nodata
  msg=$(tr_ "$T_ALERT_MSG" "v=$val" "a=$arrow")
  if (( ALERT_LOW_ON )); then
    if (( val >= GLUCOSE_LOW + ALERT_HYST )); then alert_clear low
    elif (( val < GLUCOSE_LOW )) && alert_due low; then show_alert "$T_ALERT_LOW_TITLE" "$msg"; fi
  fi
  if (( ALERT_HIGH_ON )); then
    if (( val <= GLUCOSE_HIGH - ALERT_HYST )); then alert_clear high
    elif (( val > GLUCOSE_HIGH )) && alert_due high; then show_alert "$T_ALERT_HIGH_TITLE" "$msg"; fi
  fi
}

# Alert braku danych: wiek ostatniego odczytu (min) >= ALERT_NODATA_MIN.
check_nodata_alert() {
  local age=$1
  (( ALERT_NODATA_MIN > 0 && age >= ALERT_NODATA_MIN )) || return 0
  alert_due nodata && show_alert "$T_ALERT_NODATA_TITLE" "$(tr_ "$T_ALERT_NODATA_MSG" "n=$age")"
  return 0
}

# http CURL_ARGS...: wykonuje żądanie, ustawia HTTP_BODY i HTTP_CODE ("000" = brak połączenia).
http() {
  local out
  out=$(curl "${H[@]}" -w $'\n%{http_code}' "$@")
  HTTP_CODE=${out##*$'\n'}
  HTTP_BODY=${out%$'\n'*}
  [[ $HTTP_CODE =~ ^[0-9]{3}$ ]] || HTTP_CODE=000
}

# Po odrzuconym logowaniu (zły e-mail/hasło, blokada, limit, nowe warunki) nie próbujemy ponownie przez
# LOGIN_BACKOFF_MIN minut, żeby nie spamować API co minutę i nie doprowadzić do blokady konta.
# Plik LOGIN_FAIL: "czas rodzaj kod". W okresie przerwy ustawia reason/LOGIN_CODE/BACKOFF_LEFT.
login_allowed() {
  local last=0 kind="" code="" left
  [ -f "$LOGIN_FAIL" ] && read -r last kind code < "$LOGIN_FAIL"
  [[ $last =~ ^[0-9]+$ ]] || last=0
  left=$(( LOGIN_BACKOFF_MIN * 60 - ( $(date +%s) - last ) ))
  (( left > 0 )) || return 0
  BACKOFF_LEFT=$(( (left + 59) / 60 ))
  [[ $kind =~ ^(rejected|terms)$ ]] || kind=rejected
  [[ $code =~ ^[0-9]{3}$ ]] || code="?"
  reason=$kind; LOGIN_CODE=$code
  return 1
}

login_failed() {  # login_failed KIND CODE: zapisuje przerwę i przyczynę
  LOGIN_ERR=$1; LOGIN_CODE=$2
  ( umask 077; mkdir -p "$(dirname "$LOGIN_FAIL")" && echo "$(date +%s) $1 $2" > "$LOGIN_FAIL" ) 2>/dev/null
}

# login: 0 = mamy nowy token; 1 = błąd, przyczyna w LOGIN_ERR (nopass|network|rejected|terms).
# Obsługuje przekierowanie regionu (data.redirect) i wymóg akceptacji warunków (data.step).
login() {
  local pass token uid step region try
  LOGIN_ERR=""; LOGIN_CODE=""
  umask 077
  pass=$(security find-generic-password -s librelinkup -a "$EMAIL" -w 2>/dev/null) || { LOGIN_ERR=nopass; return 1; }
  for try in 1 2; do
    # Hasło przekazywane przez środowisko i stdin, żeby nie trafiało do argumentów procesów (ps).
    http -X POST "$API/llu/auth/login" -d @- < <(LLU_PASS=$pass jq -n --arg e "$EMAIL" '{email:$e,password:env.LLU_PASS}')
    if [ "$(jq -r '.data.redirect // false' <<<"$HTTP_BODY" 2>/dev/null)" = true ]; then
      region=$(jq -r '.data.region // empty' <<<"$HTTP_BODY" 2>/dev/null)
      if (( try == 1 )) && [[ $region =~ ^[a-z0-9]{2,5}$ ]]; then
        API="https://api-$region.libreview.io"
        ( mkdir -p "$(dirname "$REGION_CACHE")" && echo "$REGION $region" > "$REGION_CACHE" ) 2>/dev/null
        continue   # ponów logowanie na serwerze właściwego regionu
      fi
    fi
    break
  done
  step=$(jq -r '.data.step.type // empty' <<<"$HTTP_BODY" 2>/dev/null)
  if [ -n "$step" ]; then login_failed terms "$HTTP_CODE"; return 1; fi   # warunki/polityka do zaakceptowania w aplikacji
  token=$(jq -r '.data.authTicket.token // empty' <<<"$HTTP_BODY" 2>/dev/null)
  uid=$(jq -r '.data.user.id // empty' <<<"$HTTP_BODY" 2>/dev/null)
  if [ -z "$token" ]; then
    # 000 = brak połączenia: to nie wina danych logowania, więc bez przerwy.
    if [ "$HTTP_CODE" = 000 ]; then LOGIN_ERR=network; else login_failed rejected "$HTTP_CODE"; fi
    return 1
  fi
  rm -f "$LOGIN_FAIL"
  mkdir -p "$(dirname "$CACHE")" 2>/dev/null; printf '%s %s\n' "$token" "$uid" > "$CACHE"
}

fetch() {
  local token uid aid
  read -r token uid < "$CACHE"
  aid=$(printf %s "$uid" | shasum -a 256 | cut -d' ' -f1)
  http -H "Authorization: Bearer $token" -H "Account-Id: $aid" "$API/llu/connections"
}

if [ -z "$EMAIL" ]; then
  echo "🩸 ?"; echo "---"; echo "$T_NO_EMAIL"; exit 0
fi

# derive_reason: przyczyna braku odczytu na podstawie ostatniej odpowiedzi serwera.
derive_reason() {
  case $HTTP_CODE in
    000) echo network ;;
    429) echo ratelimit ;;
    5??) echo server ;;
    200) jq -e '.data | type == "array" and length == 0' >/dev/null 2>&1 <<<"$HTTP_BODY" && echo noconn || echo unknown ;;
    *)   echo unknown ;;
  esac
}

# reason_text: czytelny opis przyczyny (w języku użytkownika), z informacją o czasie do kolejnej próby.
reason_text() {
  local t=""
  case $reason in
    nopass)    t=$T_ERR_NOPASS ;;
    rejected)  t=$(tr_ "$T_ERR_REJECTED" "c=$LOGIN_CODE") ;;
    terms)     t=$T_ERR_TERMS ;;
    network)   t=$T_ERR_NETWORK ;;
    ratelimit) t=$T_ERR_RATELIMIT ;;
    server)    t=$(tr_ "$T_ERR_SERVER" "c=$HTTP_CODE") ;;
    noconn)    t=$T_ERR_NOCONN ;;
    *)         t=$(tr_ "$T_ERR_UNKNOWN" "c=$HTTP_CODE") ;;
  esac
  [ -n "${BACKOFF_LEFT:-}" ] && t="$t $(tr_ "$T_ERR_RETRY" "n=$BACKOFF_LEFT")"
  printf '%s' "$t"
}

HTTP_CODE=""; HTTP_BODY=""; reason=""; BACKOFF_LEFT=""; LOGIN_CODE=""
[ -f "$CACHE" ] && fetch
data=$HTTP_BODY
if ! jq -e '.data[0].glucoseMeasurement' >/dev/null 2>&1 <<<"$data"; then
  # Logujemy się tylko, gdy brakuje tokena albo serwer go odrzucił (401/403). Błąd sieci, 5xx czy 429
  # nie są powodem do ponownego logowania: pokazujemy ostatni znany odczyt.
  if [ ! -f "$CACHE" ] || [[ $HTTP_CODE == 401 || $HTTP_CODE == 403 ]] \
     || jq -e '.message == "notAuthenticated"' >/dev/null 2>&1 <<<"$data"; then
    if login_allowed; then   # przy przerwie login_allowed ustawia reason
      if login; then fetch; data=$HTTP_BODY; else reason=$LOGIN_ERR; fi
    fi
  fi
fi

m=$(jq -c '.data[0].glucoseMeasurement // empty' <<<"$data" 2>/dev/null)

# Brak odpowiedzi (sieć, API, logowanie): pokaż ostatni znany odczyt z oznaczeniem "offline".
offline=""
if [ -z "$m" ]; then
  [ -n "$reason" ] || reason=$(derive_reason)
  m=$(cat "$LAST" 2>/dev/null)
  if [ -z "$m" ]; then
    echo "🩸 ?"; echo "---"; echo "$T_NO_DATA"; echo "$(reason_text) | color=red"; exit 0
  fi
  offline=1
fi

val=$(jq -r '.ValueInMgPerDl' <<<"$m" 2>/dev/null)
trend=$(jq -r '.TrendArrow' <<<"$m" 2>/dev/null)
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
# LC_ALL=C: znaczniki AM/PM w FactoryTimestamp są angielskie, niezależnie od ustawień regionalnych macOS.
age=""
if epoch=$(LC_ALL=C date -j -u -f "%m/%d/%Y %I:%M:%S %p" "$fts" +%s 2>/dev/null); then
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

# Alerty: progowe tylko przy świeżym odczycie; przy braku świeżych danych (offline lub sensor
# milczy) alert braku danych, liczony od wieku ostatniego znanego odczytu.
if [ -n "$age" ]; then
  if [ -z "$offline" ] && (( age < STALE_MIN )); then check_alert "$val" "$arrow"
  else check_nodata_alert "$age"; fi
fi

color=""
(( val < GLUCOSE_LOW ))  && color=" | color=red"
(( val > GLUCOSE_HIGH )) && color=" | color=orange"
[ -n "$stale" ] && [ -z "$color" ] && color=" | color=gray"

echo "${val} ${arrow}${stale}${color}"
echo "---"
# Czas pomiaru wyświetlamy sami, z epoch (czas lokalny). Surowy tekst z API trafiłby do menu, gdzie
# "|" rozpoczyna parametry SwiftBara (wstrzyknięcie np. shell=), więc nigdy go nie wypisujemy.
when_txt="?"
[ -n "${epoch:-}" ] && when_txt=$(date -r "$epoch" '+%d-%m-%Y %H:%M:%S' 2>/dev/null || echo "?")
echo "$T_MEASURED: $when_txt ($age_txt)"
if [ -n "$offline" ]; then
  echo "$T_OFFLINE_MSG | color=red"
  echo "$(reason_text) | color=red"
elif [ -n "$stale" ]; then
  echo "$T_STALE_MSG | color=red"
fi
exit 0
