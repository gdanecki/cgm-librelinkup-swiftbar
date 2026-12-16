#!/bin/bash
# <swiftbar.hideRunInTerminal>true</swiftbar.hideRunInTerminal>
# <swiftbar.hideDisablePlugin>true</swiftbar.hideDisablePlugin>
# <xbar.title>Continuous Glucose Monitoring</xbar.title>
# <xbar.version>v1.2.0</xbar.version>
# <xbar.author>Grzegorz Danecki</xbar.author>
# <xbar.author.github>gdanecki</xbar.author.github>
# <xbar.desc>CGM Level in the menu bar</xbar.desc>
# <xbar.dependencies>jq</xbar.dependencies>
# <xbar.abouturl>https://github.com/gdanecki/cgm-librelinkup-swiftbar</xbar.abouturl>

# SwiftBar często uruchamia pluginy z ograniczonym PATH (brak jq z Homebrew).
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

# Skrypt uruchamia się co minutę, więc unikamy zbędnych procesów (fork/exec): tam, gdzie się da,
# używamy wbudowanych mechanizmów basha zamiast dirname/sed/tail/cat/rm itp.
umask 077                 # wszystkie tworzone pliki prywatne (token, cache, log)
NOW=$(date +%s)

# ensure_dir KATALOG: tworzy katalog tylko wtedy, gdy go nie ma (zero procesów w typowym przebiegu).
ensure_dir() { [ -d "$1" ] || mkdir -p "$1" 2>/dev/null; }

# --- Katalog roboczy ------------------------------------------------------------------------
# Wszystko, co wtyczka tworzy, leży w jednym katalogu (poza katalogiem pluginów SwiftBara, który
# traktuje każdy plik jako plugin):
#   ~/.cgm-librelinkup-swiftbar/config   ustawienia (KLUCZ=wartość)
#   ~/.cgm-librelinkup-swiftbar/cache/   token, ostatni odczyt, stan alertów itd.
#   ~/.cgm-librelinkup-swiftbar/log/     logi CSV (dd-mm-yyyy.log)
#   ~/.cgm-librelinkup-swiftbar/i18n/    tłumaczenia (*.lang)
BASE="${CGM_HOME:-$HOME/.cgm-librelinkup-swiftbar}"
CACHE_DIR="$BASE/cache"

# --- Ostrzeżenia o konfiguracji -------------------------------------------------------------
# Błędy w ustawieniach nie przerywają działania (obowiązują wartości domyślne), ale są pokazywane w menu.
WK=(); WKEY=(); WVAL=(); WDEF=()
cfg_warn() {  # cfg_warn RODZAJ KLUCZ [WARTOŚĆ] [DOMYŚLNA]; wartość skracamy i bez "|" (parametry SwiftBara)
  local v=${3//|/}
  WK+=("$1"); WKEY+=("$2"); WVAL+=("${v:0:30}"); WDEF+=("${4:-}")
}

# --- Ustawienia ----------------------------------------------------------------------------
# Źródła (od najważniejszego): zmienne środowiskowe, plik ~/.cgm-librelinkup-swiftbar/config, wartości domyślne
# poniżej. Plik to proste linie KLUCZ=wartość (patrz config.example); jest PARSOWANY, nie
# wykonywany. Przykład z terminala: LLU_EMAIL=you@example.com ./cgm-librelinkup-swiftbar.1m.sh
CONF="${LLU_CONFIG:-$BASE/config}"
if [ -r "$CONF" ]; then
  conf_re='^[[:space:]]*([A-Z_]+)[[:space:]]*=[[:space:]]*(.*)$'
  CFG_KEYS=" LLU_EMAIL LLU_REGION LLU_CLIENT_VERSION GLUCOSE_LOW GLUCOSE_HIGH ALERT_LOW_ON ALERT_HIGH_ON ALERT_NODATA_MIN ALERT_REPEAT_MIN ALERT_HYST STALE_MIN LOG_ENABLED LOG_DIR LOG_BACKFILL_MIN LANG_CODE GLUCOSE_UNIT STATS_ENABLED GMI_ENABLED MENUBAR_STYLE "
  lineno=0
  while IFS= read -r line || [ -n "$line" ]; do
    lineno=$(( lineno + 1 ))
    line=${line%$'\r'}
    [[ $line =~ ^[[:space:]]*(#.*)?$ ]] && continue                          # komentarze i puste linie
    if ! [[ $line =~ $conf_re ]]; then cfg_warn line "$lineno"; continue; fi   # nie KLUCZ=wartość
    k=${BASH_REMATCH[1]}; v=${BASH_REMATCH[2]}
    v=${v%"${v##*[![:space:]]}"}                 # bez spacji na końcu
    case $v in \"*\"|\'*\') v=${v:1:${#v}-2} ;; esac   # bez otaczających cudzysłowów
    if [[ $CFG_KEYS == *" $k "* ]]; then
      [ -z "${!k+x}" ] && printf -v "$k" %s "$v"   # zmienna środowiskowa ma pierwszeństwo
    else
      cfg_warn unknown "$k"
    fi
  done < "$CONF"
fi

# num NAZWA DOMYŚLNA: liczba całkowita 0-99999 (limit cyfr chroni przed przepełnieniem 64-bitowej arytmetyki).
# Niepoprawna (niepusta) wartość daje ostrzeżenie w menu i wartość domyślną.
num()  { local n=$1 raw=${!1-}
  if [[ $raw =~ ^[0-9]{1,5}$ ]]; then printf -v "$n" %d "$((10#$raw))"
  else [ -n "$raw" ] && cfg_warn invalid "$n" "$raw" "$2"; printf -v "$n" %s "$2"; fi; }
flag() { local n=$1 raw=${!1-}
  case $raw in 1|true|TRUE|True|yes|on) printf -v "$n" 1;; 0|false|FALSE|False|no|off) printf -v "$n" 0;;
    *) [ -n "$raw" ] && cfg_warn invalid "$n" "$raw" "$2"; printf -v "$n" %s "$2";; esac; }

# Jednostka wyświetlania: mgdl (domyślnie) lub mmol. Wewnątrz zawsze liczymy w mg/dL; progi z konfiguracji
# podaje się w wybranej jednostce (w mmol/L z częścią dziesiętną, np. 3.9), a logi zostają w mg/dL.
case ${GLUCOSE_UNIT:-mgdl} in
  mgdl|MGDL|mg/dL|mg) GLUCOSE_UNIT=mgdl ;;
  mmol|MMOL|mmol/L)   GLUCOSE_UNIT=mmol ;;
  *) cfg_warn invalid GLUCOSE_UNIT "$GLUCOSE_UNIT" mgdl; GLUCOSE_UNIT=mgdl ;;
esac
UNIT_TXT="mg/dL"; [ "$GLUCOSE_UNIT" = mmol ] && UNIT_TXT="mmol/L"

# fmt_into ZMIENNA MG: zapisuje wartość MG (mg/dL) w jednostce użytkownika (mmol/L: jedno miejsce po przecinku).
fmt_into() {
  local t
  if [ "$GLUCOSE_UNIT" = mmol ]; then
    t=$(( ($2 * 10000 + 9009) / 18018 )); printf -v "$1" '%d.%d' $(( t / 10 )) $(( t % 10 ))
  else printf -v "$1" %d "$2"; fi
}

# thr NAZWA DOMYŚLNA_MG: próg podany w jednostce użytkownika -> mg/dL. Błędna wartość: ostrzeżenie + domyślna.
thr() {
  local n=$1 def=$2 raw=${!1-} ip fp d
  if [ "$GLUCOSE_UNIT" = mmol ]; then
    if [[ $raw =~ ^([0-9]{1,2})(\.([0-9]{1,2}))?$ ]]; then
      ip=${BASH_REMATCH[1]}; fp=${BASH_REMATCH[3]}00; fp=${fp:0:2}
      printf -v "$n" %d $(( ( (10#$ip * 100 + 10#$fp) * 18018 + 50000 ) / 100000 )); return 0
    fi
  elif [[ $raw =~ ^[0-9]{1,5}$ ]]; then printf -v "$n" %d "$((10#$raw))"; return 0
  fi
  if [ -n "$raw" ]; then fmt_into d "$def"; cfg_warn invalid "$n" "$raw" "$d"; fi
  printf -v "$n" %s "$def"
}

thr GLUCOSE_LOW 70          # poniżej = czerwony i alert niskiej (domyślnie 70 mg/dL = 3.9 mmol/L)
thr GLUCOSE_HIGH 180        # powyżej = pomarańczowy i alert wysokiej (180 mg/dL = 10.0 mmol/L)
flag ALERT_LOW_ON 1
flag ALERT_HIGH_ON 0
num ALERT_NODATA_MIN 20     # 0 = alert braku danych wyłączony
num ALERT_REPEAT_MIN 15
thr ALERT_HYST 5           # histereza alertów (5 mg/dL = 0.3 mmol/L)
num STALE_MIN 10            # po tylu minutach odczyt jest nieaktualny
# Alert braku danych nie może wyprzedzać progu nieaktualności, inaczej nigdy by się nie uruchomił
# (odczyt młodszy niż STALE_MIN jest „świeży” i podlega alertom progowym).
if (( ALERT_NODATA_MIN > 0 && ALERT_NODATA_MIN < STALE_MIN )); then
  cfg_warn adjusted ALERT_NODATA_MIN "$ALERT_NODATA_MIN" "$STALE_MIN"; ALERT_NODATA_MIN=$STALE_MIN
fi
if (( GLUCOSE_LOW >= GLUCOSE_HIGH )); then
  fmt_into lo_t "$GLUCOSE_LOW"; fmt_into hi_t "$GLUCOSE_HIGH"; cfg_warn range GLUCOSE_LOW "$lo_t" "$hi_t"
fi
# Wygląd paska: text (domyślnie) albo image. W trybie image wartość jest rysowana jako obrazek (PNG),
# a pozycja nie ma tytułu tekstowego, który zmienia się co minutę (pomaga m.in. Bartenderowi).
case ${MENUBAR_STYLE:-text} in
  text|image) ;;
  *) cfg_warn invalid MENUBAR_STYLE "$MENUBAR_STYLE" text; MENUBAR_STYLE=text ;;
esac
MENUBAR_STYLE=${MENUBAR_STYLE:-text}
flag STATS_ENABLED 1
flag GMI_ENABLED 1
flag LOG_ENABLED 1
num LOG_BACKFILL_MIN 20     # luka w logu dłuższa niż tyle minut jest uzupełniana z historii serwera (0 = wyłączone)
LOG_DIR="${LOG_DIR:-}"      # puste = domyślny katalog (patrz niżej)
LANG_CODE="${LANG_CODE:-}"  # puste = automatycznie z ustawień macOS
EMAIL="${LLU_EMAIL:-}"

# Region => host API. Nieznana wartość = Europa. (eu: większość Europy z Polską, eu2: Europa 2, de, fr,
# us, ca, au, ap: Azja i Pacyfik, jp, ae: Bliski Wschód, la: Ameryka Łacińska)
case ${LLU_REGION:-eu} in
  eu|eu2|de|fr|us|ca|au|ap|jp|ae|la) REGION=${LLU_REGION:-eu} ;;
  *) cfg_warn invalid LLU_REGION "$LLU_REGION" eu; REGION=eu ;;
esac
API="https://api-$REGION.libreview.io"
# Serwer potrafi przekierować konto do innego regionu (odpowiedź logowania z data.redirect). Zapamiętany
# region obowiązuje tylko dopóki w konfiguracji jest ten sam region, dla którego go zapisano.
REGION_CACHE="$CACHE_DIR/region"
if [ -r "$REGION_CACHE" ]; then
  read -r rc_cfg rc_dest < "$REGION_CACHE"
  [[ $rc_cfg == "$REGION" && $rc_dest =~ ^[a-z0-9]{2,5}$ ]] && API="https://api-$rc_dest.libreview.io"
fi

CACHE="$CACHE_DIR/token"
LAST="$CACHE_DIR/last"                                # ostatni udany odczyt (używany, gdy brak połączenia)
LOGIN_FAIL="$CACHE_DIR/loginfail"                    # "czas rodzaj kod" ostatniej odrzuconej próby logowania (backoff)
LOGIN_BACKOFF_MIN=10                             # tyle minut przerwy po odrzuconym logowaniu
ALERT_STATE="$CACHE_DIR/alert"                     # + sufiks .low / .high / .nodata

# --- Wersja klienta API ----------------------------------------------------------------------
# API odrzuca zbyt stare wersje aplikacji. Domyślna wersja może być zmieniona w konfiguracji
# (LLU_CLIENT_VERSION), a gdy serwer zażąda nowszej (data.minimumVersion), wtyczka przyjmuje ją sama
# i zapamiętuje w cache/client_version.
ver_re='^[0-9]{1,4}(\.[0-9]{1,4}){1,3}$'
ver_gt() {  # ver_gt A B: 0, jeśli wersja A jest nowsza od B
  local IFS=. i x y; local -a a=($1) b=($2)
  for i in 0 1 2 3; do
    x=$(( 10#${a[i]:-0} )); y=$(( 10#${b[i]:-0} ))
    (( x > y )) && return 0
    (( x < y )) && return 1
  done
  return 1
}
CLIENT_VERSION=4.16.0
if [ -n "${LLU_CLIENT_VERSION:-}" ]; then
  if [[ $LLU_CLIENT_VERSION =~ $ver_re ]]; then CLIENT_VERSION=$LLU_CLIENT_VERSION
  else cfg_warn invalid LLU_CLIENT_VERSION "$LLU_CLIENT_VERSION" "$CLIENT_VERSION"; fi
fi
VERSION_CACHE="$CACHE_DIR/client_version"
if [ -r "$VERSION_CACHE" ]; then
  read -r cv < "$VERSION_CACHE"
  [[ $cv =~ $ver_re ]] && ver_gt "$cv" "$CLIENT_VERSION" && CLIENT_VERSION=$cv
fi
set_headers() {
  # --connect-timeout: zawieszona sieć (np. portal logowania) nie blokuje menu na pełne 15 s.
  H=(-s --connect-timeout 5 -m 15 -H "Content-Type: application/json" -H "product: llu.android" -H "version: $CLIENT_VERSION")
}
set_headers

# learn_version: jeśli odpowiedź serwera zawiera data.minimumVersion nowszą niż nasza, przyjmuje ją,
# zapamiętuje i zwraca 0 (wywołujący powinien powtórzyć żądanie). W przeciwnym razie 1.
learn_version() {
  local v
  [[ $HTTP_BODY == *minimumVersion* ]] || return 1
  v=$(jq -r '.data.minimumVersion // empty' <<<"$HTTP_BODY" 2>/dev/null)
  [[ $v =~ $ver_re ]] && ver_gt "$v" "$CLIENT_VERSION" || return 1
  CLIENT_VERSION=$v; set_headers
  ensure_dir "${VERSION_CACHE%/*}"; echo "$v" > "$VERSION_CACHE" 2>/dev/null
  return 0
}

# --- i18n: ładowanie tekstów ---------------------------------------------------------------
# SwiftBar uznaje każdy plik w katalogu pluginów za plugin, więc tłumaczenia NIE mogą tam leżeć.
# Katalog i18n szukany kolejno: obok skryptu (po rozwiązaniu dowiązania symbolicznego, czyli w klonie
# repozytorium), potem w katalogu roboczym ($BASE/i18n).
src="${BASH_SOURCE[0]}"
while [ -L "$src" ]; do
  t=$(readlink "$src"); [[ $t == /* ]] && src=$t || src="${src%/*}/$t"
done
SCRIPT_DIR=${src%/*}; [[ $src == */* ]] || SCRIPT_DIR=.
[[ $SCRIPT_DIR == /* ]] || SCRIPT_DIR=$(cd "$SCRIPT_DIR" 2>/dev/null && pwd)
I18N_DIR=""
for d in "$SCRIPT_DIR/i18n" "$BASE/i18n"; do
  [ -n "$d" ] && [ -f "$d/en.lang" ] && { I18N_DIR=$d; break; }
done

LANG_USER=$LANG_CODE   # wartość podana przez użytkownika (do ostrzeżenia, gdy brak pliku języka)
if [ -z "$LANG_CODE" ]; then
  # Pierwszy preferowany język macOS, np. "pl-PL" => "pl". Wynik jest w pamięci podręcznej i liczony
  # od nowa dopiero po zmianie ustawień globalnych macOS (plik nowszy niż cache), bo `defaults` jest wolne.
  LANG_CACHE="$CACHE_DIR/lang"
  if [ -r "$LANG_CACHE" ] && [ "$LANG_CACHE" -nt "$HOME/Library/Preferences/.GlobalPreferences.plist" ]; then
    read -r LANG_CODE < "$LANG_CACHE"
  else
    out=$(defaults read -g AppleLanguages 2>/dev/null)
    lang_re='"([a-z]{2,3})[-_"]'
    [[ $out =~ $lang_re ]] && LANG_CODE=${BASH_REMATCH[1]} || LANG_CODE=en
    ensure_dir "${LANG_CACHE%/*}"; echo "$LANG_CODE" > "$LANG_CACHE" 2>/dev/null
  fi
fi
# Kod trafia do ścieżki pliku: tylko litery, i musi istnieć odpowiedni plik; w przeciwnym razie angielski.
[[ $LANG_CODE =~ ^[a-z]{2,3}$ && -f "$I18N_DIR/$LANG_CODE.lang" ]] || { [ -n "$LANG_USER" ] && cfg_warn invalid LANG_CODE "$LANG_USER" en; LANG_CODE="en"; }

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

# SwiftBar wyszarza pozycje bez żadnej akcji, a wyszarzona pozycja nadrzędna nie rozwija podmenu. Dlatego
# zarówno pozycje nadrzędne, jak i informacyjne wiersze podmenu dostają nieszkodliwą akcję: kliknięcie
# w wiersz nic nie robi, a nadrzędna pozycja rozwija podmenu (jej akcja nie jest wtedy uruchamiana).
NOOP="shell=/usr/bin/true terminal=false"

# safe_path ŚCIEŻKA: ścieżka trafia do parametrów shell= w menu bez cudzysłowów, więc musi mieć tylko
# bezpieczne znaki (bez spacji, cudzysłowów, "|" itp.); w przeciwnym razie pozycji nie pokazujemy.
safe_path() { [[ $1 =~ ^[A-Za-z0-9._/~+@-]+$ ]]; }

# print_footer: dolna część menu. Ostrzeżenia o konfiguracji w jednym podmenu (jeśli są) i podmenu narzędzi.
# W podmenu pozycje mają przedrostek "--". Pokazywana też na ekranach błędów (tam narzędzia są najpotrzebniejsze).
print_footer() {
  local i t
  echo "---"
  if (( ${#WK[@]} > 0 )); then
    echo "⚠️ $(tr_ "$T_CFG_TITLE" "n=${#WK[@]}") | color=orange $NOOP"
    for i in "${!WK[@]}"; do
      case ${WK[$i]} in
        unknown)  t=$(tr_ "$T_CFG_UNKNOWN" "k=${WKEY[$i]}") ;;
        line)     t=$(tr_ "$T_CFG_LINE" "n=${WKEY[$i]}") ;;
        adjusted) t=$(tr_ "$T_CFG_ADJUSTED" "k=${WKEY[$i]}" "v=${WVAL[$i]}" "d=${WDEF[$i]}") ;;
        range)    t=$(tr_ "$T_CFG_RANGE" "l=${WVAL[$i]}" "h=${WDEF[$i]}") ;;
        *)        t=$(tr_ "$T_CFG_INVALID" "k=${WKEY[$i]}" "v=${WVAL[$i]}" "d=${WDEF[$i]}") ;;
      esac
      echo "--${t//|/} | $NOOP"
    done
  fi
  echo "$T_TOOLS | $NOOP"
  # Otwiera konfigurację w edytorze; jeśli pliku nie ma, najpierw tworzy go z pustym LLU_EMAIL.
  if safe_path "$CONF" && safe_path "$BASE"; then
    echo "--$T_TOOL_CONFIG | shell=/bin/sh param1=-c param2=\"if [ ! -e $CONF ]; then mkdir -p $BASE; echo LLU_EMAIL= > $CONF; fi; open -e $CONF\" terminal=false"
  fi
  if [ -n "$LOG_DIR" ] && [ -d "$LOG_DIR" ] && safe_path "$LOG_DIR"; then
    echo "--$T_TOOL_LOGS | shell=/usr/bin/open param1=$LOG_DIR terminal=false"
  fi
  # Zapomina sesję i przerwę po odrzuconym logowaniu: następne odświeżenie loguje się od nowa.
  if { [ -e "$CACHE" ] || [ -e "$LOGIN_FAIL" ]; } && safe_path "$CACHE" && safe_path "$LOGIN_FAIL"; then
    echo "--$T_TOOL_RELOGIN | shell=/bin/rm param1=-f param2=$CACHE param3=$LOGIN_FAIL terminal=false refresh=true"
  fi
  echo "--$T_TOOL_REFRESH | refresh=true"
  echo "--$T_TOOL_ABOUT | href=https://github.com/gdanecki/cgm-librelinkup-swiftbar"
}

# Domyślnie $BASE/log (poza katalogiem pluginów).
(( LOG_ENABLED )) || LOG_DIR=""
[ -z "$LOG_DIR" ] && (( LOG_ENABLED )) && LOG_DIR="$BASE/log"

# Dopisuje pomiar do dd-mm-yyyy.log (CSV, jeden plik na dzień): data, godzina (czas lokalny pomiaru),
# wartość mg/dL. Ten sam pomiar nie jest zapisywany dwa razy (zapamiętujemy epoch ostatniego zapisu).
# Pola czasu (d_iso, t_hm, d_file) ustawia główny przebieg jednym wywołaniem `date`.
LOG_STATE="$CACHE_DIR/logged"
log_reading() {
  local epoch=$1 value=$2 file="$LOG_DIR/$d_file.log" prev=""
  [ -n "$LOG_DIR" ] && [ -n "$d_file" ] || return 0
  [ -r "$LOG_STATE" ] && read -r prev < "$LOG_STATE"
  [ "$prev" = "$epoch" ] && return 0
  ensure_dir "$LOG_DIR" || return 0
  {
    [ -s "$file" ] || echo "date,time,value_mg_dl" > "$file"
    echo "$d_iso,$t_hm,$value" >> "$file" && echo "$epoch" > "$LOG_STATE"
  } 2>/dev/null
  return 0
}

# --- alerty ---------------------------------------------------------------------------------
# alert_due KIND: 0, jeśli od ostatniego alertu tego rodzaju minęło ALERT_REPEAT_MIN; zapisuje czas.
alert_due() {
  local f="$ALERT_STATE.$1" last=0
  [ -f "$f" ] && read -r last < "$f"
  [[ $last =~ ^[0-9]+$ ]] || last=0
  (( NOW - last >= ALERT_REPEAT_MIN * 60 )) || return 1
  ensure_dir "${f%/*}"; echo "$NOW" > "$f" 2>/dev/null
  return 0
}
# Usuwa plik stanu tylko jeśli istnieje (bez uruchamiania rm przy każdym odświeżeniu).
alert_clear() { local f="$ALERT_STATE.$1"; [ -e "$f" ] && rm -f "$f"; return 0; }

# show_alert RODZAJ TYTUŁ TREŚĆ: okno alertu (osascript), a gdy nie da się go pokazać (brak zgody macOS,
# błąd AppleScript), zwykłe powiadomienie systemowe. Jeśli nie uda się żadne, kasujemy znacznik czasu
# alertu, żeby następne odświeżenie spróbowało ponownie, zamiast czekać ALERT_REPEAT_MIN minut w ciszy.
# Teksty idą jako argumenty osascript (nie są wklejane do kodu AppleScript). Wszystko w tle i bez
# dziedziczenia wyjścia, żeby SwiftBar nie czekał na zamknięcie okna.
show_alert() {
  local kind=$1 title=$2 msg=$3
  ( afplay /System/Library/Sounds/Basso.aiff &
    osascript -e 'on run argv' \
              -e 'display alert (item 1 of argv) message (item 2 of argv) as critical giving up after 600' \
              -e 'end run' "$title" "$msg" \
    || osascript -e 'on run argv' \
                 -e 'display notification (item 2 of argv) with title (item 1 of argv) sound name "Basso"' \
                 -e 'end run' "$title" "$msg" \
    || rm -f "$ALERT_STATE.$kind" ) </dev/null >/dev/null 2>&1 &
}

# Alerty progowe; wywoływane tylko dla świeżego odczytu.
check_alert() {
  local val=$1 arrow=$2 msg
  alert_clear nodata
  msg=$(tr_ "$T_ALERT_MSG" "v=$vtxt" "u=$UNIT_TXT" "a=$arrow")
  if (( ALERT_LOW_ON )); then
    if (( val >= GLUCOSE_LOW + ALERT_HYST )); then alert_clear low
    elif (( val < GLUCOSE_LOW )) && alert_due low; then show_alert low "$T_ALERT_LOW_TITLE" "$msg"; fi
  fi
  if (( ALERT_HIGH_ON )); then
    if (( val <= GLUCOSE_HIGH - ALERT_HYST )); then alert_clear high
    elif (( val > GLUCOSE_HIGH )) && alert_due high; then show_alert high "$T_ALERT_HIGH_TITLE" "$msg"; fi
  fi
}

# Alert braku danych: wiek ostatniego odczytu (min) >= ALERT_NODATA_MIN.
check_nodata_alert() {
  local age=$1
  (( ALERT_NODATA_MIN > 0 && age >= ALERT_NODATA_MIN )) || return 0
  alert_due nodata && show_alert nodata "$T_ALERT_NODATA_TITLE" "$(tr_ "$T_ALERT_NODATA_MSG" "n=$age")"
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
  left=$(( LOGIN_BACKOFF_MIN * 60 - ( NOW - last ) ))
  (( left > 0 )) || return 0
  BACKOFF_LEFT=$(( (left + 59) / 60 ))
  [[ $kind =~ ^(rejected|terms)$ ]] || kind=rejected
  [[ $code =~ ^[0-9]{3}$ ]] || code="?"
  reason=$kind; LOGIN_CODE=$code
  return 1
}

login_failed() {  # login_failed KIND CODE: zapisuje przerwę i przyczynę
  LOGIN_ERR=$1; LOGIN_CODE=$2
  ensure_dir "${LOGIN_FAIL%/*}"; echo "$NOW $1 $2" > "$LOGIN_FAIL" 2>/dev/null
}

# login: 0 = mamy nowy token; 1 = błąd, przyczyna w LOGIN_ERR (nopass|network|rejected|terms).
# Obsługuje przekierowanie regionu (data.redirect) i wymóg akceptacji warunków (data.step).
login() {
  local pass token uid aid step region try
  LOGIN_ERR=""; LOGIN_CODE=""
  pass=$(security find-generic-password -s librelinkup -a "$EMAIL" -w 2>/dev/null) || { LOGIN_ERR=nopass; return 1; }
  local redirected=""
  for try in 1 2 3; do
    # Hasło przekazywane przez środowisko i stdin, żeby nie trafiało do argumentów procesów (ps).
    http -X POST "$API/llu/auth/login" -d @- < <(LLU_PASS=$pass jq -n --arg e "$EMAIL" '{email:$e,password:env.LLU_PASS}')
    if [ "$(jq -r '.data.redirect // false' <<<"$HTTP_BODY" 2>/dev/null)" = true ]; then
      region=$(jq -r '.data.region // empty' <<<"$HTTP_BODY" 2>/dev/null)
      if [ -z "$redirected" ] && [[ $region =~ ^[a-z0-9]{2,5}$ ]]; then
        redirected=1; API="https://api-$region.libreview.io"
        ensure_dir "${REGION_CACHE%/*}"; echo "$REGION $region" > "$REGION_CACHE" 2>/dev/null
        continue   # ponów logowanie na serwerze właściwego regionu
      fi
    elif learn_version; then
      continue     # serwer zażądał nowszej wersji klienta: ponów z nową wersją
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
  if ! [[ $token =~ ^[A-Za-z0-9._~+/=-]+$ ]]; then login_failed rejected "$HTTP_CODE"; return 1; fi   # nietypowy token: nie zapisujemy
  rm -f "$LOGIN_FAIL"
  # Skrót konta (Account-Id) liczymy raz, przy logowaniu, i trzymamy w pliku razem z tokenem.
  aid=$(printf %s "$uid" | shasum -a 256 | cut -d' ' -f1)
  ensure_dir "${CACHE%/*}"; printf '%s %s %s\n' "$token" "$uid" "$aid" > "$CACHE"
}

# Token nie może trafić do argumentów curl (widoczne w `ps`), więc nagłówki podajemy w pliku konfiguracji
# curl (-K) z deskryptora procesu, tak samo jak hasło przy logowaniu. Token i skrót trafiają do cudzysłowu
# w tym pliku, dlatego muszą mieć bezpieczny zestaw znaków (JWT: litery, cyfry, . _ - ~ + / =).
# api_get ŚCIEŻKA: GET z tokenem z cache; wynik w HTTP_CODE/HTTP_BODY.
api_get() {
  local token uid aid safe='^[A-Za-z0-9._~+/=-]+$'
  read -r token uid aid < "$CACHE"
  [ -n "$aid" ] || aid=$(printf %s "$uid" | shasum -a 256 | cut -d' ' -f1)   # plik w starym formacie
  if ! [[ $token =~ $safe && $aid =~ ^[0-9a-f]{64}$ ]]; then HTTP_CODE=401; HTTP_BODY=""; return 1; fi   # uszkodzony plik => nowe logowanie
  http -K <(printf 'header = "Authorization: Bearer %s"\nheader = "Account-Id: %s"\n' "$token" "$aid") "$API$1"
}
# fetch: lista połączeń; przy żądaniu nowszej wersji klienta powtarza zapytanie z nową wersją.
fetch() {
  api_get /llu/connections
  if learn_version; then api_get /llu/connections; fi
}

# backfill_log CUR: uzupełnia log punktami z historii serwera (graph, ok. 12 h co 15 min), gdy od ostatniego
# zapisu minęło co najmniej LOG_BACKFILL_MIN minut (np. Mac był wyłączony). Bez znacznika ostatniego zapisu
# robi to tylko wtedy, gdy w katalogu logów nie ma jeszcze żadnych plików (pierwsze uruchomienie).
# Punkty trafiają do plików dziennych w kolejności czasu. jq liczy czas lokalny (strflocaltime).
bf_re='^([0-9]{9,11})\|([0-9]{4}-[0-9]{2}-[0-9]{2})\|([0-9]{2}:[0-9]{2})\|([0-9]{2}-[0-9]{2}-[0-9]{4})\|([0-9]{1,4})$'
backfill_log() {
  local cur=$1 prev="" line f
  [ -n "$LOG_DIR" ] && (( LOG_BACKFILL_MIN > 0 )) && [[ ${pid:-} =~ ^[A-Za-z0-9-]{8,64}$ ]] || return 0
  [ -r "$LOG_STATE" ] && read -r prev < "$LOG_STATE"
  if [[ $prev =~ ^[0-9]+$ ]]; then
    (( cur - prev >= LOG_BACKFILL_MIN * 60 )) || return 0
  else
    prev=0
    compgen -G "$LOG_DIR/*.log" >/dev/null && return 0
  fi
  api_get "/llu/connections/$pid/graph" && [ "$HTTP_CODE" = 200 ] || return 0
  ensure_dir "$LOG_DIR" || return 0
  while IFS= read -r line; do
    [[ $line =~ $bf_re ]] || continue
    f="$LOG_DIR/${BASH_REMATCH[4]}.log"
    {
      [ -s "$f" ] || echo "date,time,value_mg_dl" > "$f"
      echo "${BASH_REMATCH[2]},${BASH_REMATCH[3]},${BASH_REMATCH[5]}" >> "$f"
    } 2>/dev/null
  done < <(LC_ALL=C jq -r --argjson prev "$prev" --argjson cur "$cur" '
      [ .data.graphData[]? | select(.ValueInMgPerDl | type == "number")
        | (try (.FactoryTimestamp | strptime("%m/%d/%Y %I:%M:%S %p") | mktime) catch null) as $e
        | select($e != null and $e > $prev and $e < $cur - 30)
        | {e: $e, v: (.ValueInMgPerDl | floor)} ]
      | sort_by(.e)[]
      | [.e, (.e | strflocaltime("%Y-%m-%d")), (.e | strflocaltime("%H:%M")), (.e | strflocaltime("%d-%m-%Y")), .v]
      | join("|")' <<<"$HTTP_BODY" 2>/dev/null)
}

if [ -z "$EMAIL" ]; then
  echo "🩸 ?"; echo "---"; echo "$T_NO_EMAIL"; print_footer; exit 0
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

# extract_m: z odpowiedzi /llu/connections bierze patientId (pid) i najnowszy odczyt (m, zwarty JSON).
extract_m() {
  pid=""; m=""
  { IFS= read -r pid; IFS= read -r m; } < <(jq -r '(.data[0].patientId // ""), (.data[0].glucoseMeasurement // empty | tojson)' <<<"$data" 2>/dev/null)
}

HTTP_CODE=""; HTTP_BODY=""; reason=""; BACKOFF_LEFT=""; LOGIN_CODE=""
[ -f "$CACHE" ] && fetch
data=$HTTP_BODY
extract_m
if [ -z "$m" ]; then
  # Logujemy się tylko, gdy brakuje tokena albo serwer go odrzucił (401/403). Błąd sieci, 5xx czy 429
  # nie są powodem do ponownego logowania: pokazujemy ostatni znany odczyt.
  if [ ! -f "$CACHE" ] || [[ $HTTP_CODE == 401 || $HTTP_CODE == 403 ]] \
     || jq -e '.message == "notAuthenticated"' >/dev/null 2>&1 <<<"$data"; then
    if login_allowed; then   # przy przerwie login_allowed ustawia reason
      if login; then
        fetch; data=$HTTP_BODY
        extract_m
      else reason=$LOGIN_ERR; fi
    fi
  fi
fi

# Brak odpowiedzi (sieć, API, logowanie): pokaż ostatni znany odczyt z oznaczeniem "offline".
offline=""
if [ -z "$m" ]; then
  [ -n "$reason" ] || reason=$(derive_reason)
  m=""; [ -r "$LAST" ] && read -r m < "$LAST"
  if [ -z "$m" ]; then
    echo "🩸 ?"; echo "---"; echo "$T_NO_DATA"; echo "$(reason_text) | color=red"; print_footer; exit 0
  fi
  offline=1
fi

# Jedno wywołanie jq na wszystkie trzy pola (FactoryTimestamp to czas UTC, bez problemu ze strefą).
IFS='|' read -r val trend fts <<<"$(jq -r '[.ValueInMgPerDl, .TrendArrow, (.FactoryTimestamp // "")] | map(tostring) | join("|")' <<<"$m" 2>/dev/null)"

# Dane z API są niezaufane: bash traktuje wartości w (( )) i w indeksie tablicy jako wyrażenia
# arytmetyczne (mogą zawierać $(...)), więc przed użyciem muszą być czystymi liczbami.
if ! [[ $val =~ ^[0-9]{1,4}$ ]]; then
  echo "🩸 ?"; echo "---"; echo "$T_BAD_READING"; print_footer; exit 0
fi
val=$(( 10#$val ))                   # bez interpretacji zer wiodących jako ósemkowych
[[ $trend =~ ^[1-5]$ ]] || trend=0   # nieznany trend => "?"

# Zapisz zwalidowany, świeży odczyt na wypadek braku połączenia przy kolejnym odświeżeniu.
if [ -z "$offline" ]; then
  ensure_dir "${LAST%/*}"
  # Plik tymczasowy z PID: równoległe uruchomienia (ręczne + automatyczne odświeżenie) nie nadpisują sobie danych.
  { printf '%s\n' "$m" > "$LAST.tmp.$$" && mv "$LAST.tmp.$$" "$LAST"; } 2>/dev/null || rm -f "$LAST.tmp.$$"
fi

arrows=("?" "↓" "↘" "→" "↗" "↑")
arrow=${arrows[$trend]}

# Wiek pomiaru w minutach (sensor wysyła odczyt co ~1 min; powyżej progu dane są nieaktualne).
# FactoryTimestamp ("MM/DD/YYYY H:MM:SS AM|PM", UTC) parsujemy samodzielnie, bez `date`: nie zależy to od
# ustawień regionalnych macOS, a oszczędza proces. Wynik: epoch (lub puste przy złym formacie).
parse_fts() {
  local re='^([0-9]{1,2})/([0-9]{1,2})/([0-9]{4}) ([0-9]{1,2}):([0-9]{2}):([0-9]{2}) (AM|PM)$'
  local mo d y h mi sec era yoe doy doe
  [[ $1 =~ $re ]] || return 1
  mo=$((10#${BASH_REMATCH[1]})); d=$((10#${BASH_REMATCH[2]})); y=${BASH_REMATCH[3]}
  h=$((10#${BASH_REMATCH[4]})); mi=$((10#${BASH_REMATCH[5]})); sec=$((10#${BASH_REMATCH[6]}))
  (( mo >= 1 && mo <= 12 && d >= 1 && d <= 31 && h >= 1 && h <= 12 && mi < 60 && sec < 61 )) || return 1
  h=$(( h % 12 )); [ "${BASH_REMATCH[7]}" = PM ] && h=$(( h + 12 ))
  # dni od 1970-01-01 (algorytm "days from civil")
  (( mo <= 2 )) && y=$(( y - 1 ))
  era=$(( y / 400 )); yoe=$(( y - era * 400 ))
  doy=$(( (153 * (mo + (mo > 2 ? -3 : 9)) + 2) / 5 + d - 1 ))
  doe=$(( yoe * 365 + yoe / 4 - yoe / 100 + doy ))
  epoch=$(( (era * 146097 + doe - 719468) * 86400 + h * 3600 + mi * 60 + sec ))
}
age=""; epoch=""; d_iso=""; t_hm=""; d_file=""; when_txt="?"
if parse_fts "$fts"; then
  age=$(( ( NOW - epoch ) / 60 ))
  (( age < 0 )) && age=0   # drobna rozbieżność zegarów
  # Jedno wywołanie `date` daje wszystkie lokalne postaci czasu (log i napis w menu).
  IFS='|' read -r d_iso t_hm d_file when_txt <<<"$(date -r "$epoch" '+%Y-%m-%d|%H:%M|%d-%m-%Y|%d-%m-%Y %H:%M:%S' 2>/dev/null)"
  [ -n "$when_txt" ] || when_txt="?"
fi

# Wyświetlana postać wartości (mg/dL lub mmol/L) dla paska menu, alertów i dropdownu.
fmt_into vtxt "$val"

# update_delta: zmiana względem poprzedniego (innego) odczytu. Plik cache/delta trzyma
# "epoch wartość epoch_poprzedniego wartość_poprzedniego", więc poprzednia wartość nie ginie, gdy
# ten sam odczyt zobaczymy w kilku kolejnych odświeżeniach. Zmianę pokazujemy, jeśli odstęp to 1-30 min.
DELTA_FILE="$CACHE_DIR/delta"
delta_txt=""
update_delta() {
  local ce="" cv="" pe="" pv="" dmg abs n sign dtxt t
  [ -r "$DELTA_FILE" ] && read -r ce cv pe pv < "$DELTA_FILE"
  if [ "$ce" != "$epoch" ]; then
    [ -n "$offline" ] && return 0            # tryb offline: stan dotyczy innego odczytu
    pe=$ce; pv=$cv
    ensure_dir "${DELTA_FILE%/*}"; echo "$epoch $val $pe $pv" > "$DELTA_FILE" 2>/dev/null
  fi
  [[ $pe =~ ^[0-9]+$ && $pv =~ ^[0-9]+$ ]] || return 0
  n=$(( (epoch - pe) / 60 ))
  (( n >= 1 && n <= 30 )) || return 0
  dmg=$(( val - pv )); abs=$dmg; (( abs < 0 )) && abs=$(( -abs ))
  sign=""; (( dmg > 0 )) && sign="+"; (( dmg < 0 )) && sign="-"
  if [ "$GLUCOSE_UNIT" = mmol ]; then
    t=$(( (abs * 10000 + 9009) / 18018 )); dtxt="$(( t / 10 )).$(( t % 10 ))"
    (( t == 0 )) && sign=""
  else dtxt=$abs; fi
  delta_txt=$(tr_ "$T_DELTA" "d=$sign$dtxt" "u=$UNIT_TXT" "n=$n")
}
[ -n "${epoch:-}" ] && update_delta

# compute_stats: statystyki z logu za ostatnie 24 h (dzisiejszy i wczorajszy plik): liczba, min, max, średnia,
# udział czasu poniżej/w/powyżej zakresu oraz godzinowy wykres tekstowy (skala stała 40-300 mg/dL, "·" = brak
# danych w danej godzinie). Jeden `date` i jeden `awk`.
compute_stats() {
  local y t24 f1 f2 out
  s_n=""
  [ -n "$LOG_DIR" ] && (( STATS_ENABLED )) && [ -n "$d_file" ] || return 1
  IFS='|' read -r y t24 <<<"$(date -r $(( NOW - 86400 )) '+%d-%m-%Y|%Y-%m-%d %H:%M' 2>/dev/null)"
  [ -n "$t24" ] || return 1
  f1="$LOG_DIR/$y.log"; f2="$LOG_DIR/$d_file.log"
  [ -r "$f1" ] || f1=/dev/null
  [ -r "$f2" ] && [ "$y" != "$d_file" ] || f2=/dev/null
  out=$(LC_ALL=C awk -F, -v thr="$t24" -v lo="$GLUCOSE_LOW" -v hi="$GLUCOSE_HIGH" '
    function dn(y, m, d,   era, yoe, doy) {
      if (m <= 2) y--
      era = int(y / 400); yoe = y - era * 400
      doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
      return era * 146097 + yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
    }
    BEGIN { c[0]="▁"; c[1]="▂"; c[2]="▃"; c[3]="▄"; c[4]="▅"; c[5]="▆"; c[6]="▇"; c[7]="█" }
    $1 == "date" { next }
    { key = $1 " " $2; if (key < thr) next
      v = $3 + 0; if (v <= 0) next
      n++; sum += v; if (min == "" || v < min) min = v; if (v > max) max = v
      if (v < lo) b++; else if (v > hi) a++
      split($1, D, "-"); split($2, T, ":")
      h = dn(D[1] + 0, D[2] + 0, D[3] + 0) * 24 + T[1]
      bs[h] += v; bc[h]++
      if (first == "" || h < first) first = h; if (h > last) last = h }
    END {
      if (n < 2) exit
      for (h = first; h <= last; h++) {
        if (bc[h] > 0) { l = int((bs[h] / bc[h] - 40) / 260 * 8); if (l < 0) l = 0; if (l > 7) l = 7; sp = sp c[l] }
        else sp = sp "·"
      }
      pb = int(b * 100 / n + 0.5); pa = int(a * 100 / n + 0.5); pr = 100 - pb - pa; if (pr < 0) pr = 0
      printf "%d|%d|%d|%d|%d|%d|%d|%s\n", n, min, max, sum / n + 0.5, pb, pr, pa, sp
    }' "$f1" "$f2" 2>/dev/null)
  IFS='|' read -r s_n s_min s_max s_avg s_below s_in s_above s_spark <<<"$out"
  [[ $s_n$s_min$s_max$s_avg$s_below$s_in$s_above =~ ^[0-9]+$ ]] && (( s_n >= 2 ))
}

# print_stats: podmenu "Ostatnie 24 h" z wykresem w nagłówku.
print_stats() {
  local a b c lo hi
  compute_stats || return 0
  fmt_into a "$s_min"; fmt_into b "$s_max"; fmt_into c "$s_avg"; fmt_into lo "$GLUCOSE_LOW"; fmt_into hi "$GLUCOSE_HIGH"
  echo "📊 $T_STATS_TITLE  $s_spark | $NOOP"
  echo "--$(tr_ "$T_STATS_COUNT" "n=$s_n") | $NOOP"
  echo "--$(tr_ "$T_STATS_MINMAX" "a=$a" "b=$b" "u=$UNIT_TXT") | $NOOP"
  echo "--$(tr_ "$T_STATS_AVG" "a=$c" "u=$UNIT_TXT") | $NOOP"
  echo "--$(tr_ "$T_STATS_TIR" "lo=$lo" "hi=$hi" "u=$UNIT_TXT" "r=$s_in") | $NOOP"
  echo "--$(tr_ "$T_STATS_OUT" "b=$s_below" "a=$s_above") | $NOOP"
}

# --- GMI (szacowana HbA1c) -----------------------------------------------------------------
# GMI (%) = 3.31 + 0.02392 * średnia glikemia (mg/dL) (Bergenstal i in., 2018). Liczone z logu dla okien
# 14/30/90 dni jako średnia ze średnich godzinowych (każda godzina liczy się raz, więc gęstość zapisów, np.
# punkty z uzupełniania luk co 15 min, nie fałszuje wyniku). Pokrycie = godziny z danymi / wszystkie godziny okna.
# Wartość pokazujemy jako wiarygodną przy pokryciu >= 70% (zalecenie konsensusu CGM). To szacunek, nie wynik
# laboratoryjny. Wynik jest w cache/gmi i liczony najwyżej raz na godzinę (jeden date x3, find i awk).
GMI_FILE="$CACHE_DIR/gmi"
GMI_MIN_COVERAGE=70
gmi_refresh() {
  local last=0 d t files=() f ts=""
  [ -r "$GMI_FILE" ] && read -r last < "$GMI_FILE"
  [[ $last =~ ^[0-9]+$ ]] && (( NOW - last < 3600 )) && return 0
  for d in 14 30 90; do
    t=$(date -r $(( NOW - d * 86400 )) '+%Y-%m-%d %H:%M' 2>/dev/null) || return 0
    ts="$ts${ts:+,}$t"
  done
  while IFS= read -r f; do files+=("$f"); done < <(find "$LOG_DIR" -maxdepth 1 -name '*.log' -mtime -92 2>/dev/null)
  ensure_dir "${GMI_FILE%/*}"
  {
    echo "$NOW"
    (( ${#files[@]} )) && LC_ALL=C awk -F, -v thr="$ts" '
      function dn(y, m, d,   era, yoe, doy) {
        if (m <= 2) y--
        era = int(y / 400); yoe = y - era * 400
        doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
        return era * 146097 + yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
      }
      BEGIN { split(thr, TT, ","); DD[1] = 14; DD[2] = 30; DD[3] = 90 }
      $1 == "date" { next }
      { key = $1 " " $2; v = $3 + 0; if (v <= 0) next
        split($1, D, "-"); split($2, T, ":")
        h = dn(D[1] + 0, D[2] + 0, D[3] + 0) * 24 + T[1]
        for (w = 1; w <= 3; w++) if (key >= TT[w]) {
          s[w, h] += v; c[w, h]++
          if (!((w, h) in seen)) { seen[w, h] = 1; hrs[w]++ } } }
      END {
        for (k in s) { split(k, P, SUBSEP); tot[P[1]] += s[k] / c[k] }
        for (w = 1; w <= 3; w++) {
          if (hrs[w] == 0) continue
          mean = tot[w] / hrs[w]; cov = 100 * hrs[w] / (DD[w] * 24); if (cov > 100) cov = 100
          printf "%d|%d|%.1f|%d\n", DD[w], mean + 0.5, 3.31 + 0.02392 * mean, cov + 0.5
        }
      }' "${files[@]}" 2>/dev/null
  } > "$GMI_FILE.tmp.$$" 2>/dev/null && mv "$GMI_FILE.tmp.$$" "$GMI_FILE" 2>/dev/null
  return 0
}

# print_gmi: podmenu z GMI dla okien 14/30/90 dni; nagłówek pokazuje pierwszą wiarygodną wartość.
print_gmi() {
  local d n line mean g cov best_g="" best_d="" rows="" disp
  (( GMI_ENABLED )) && [ -n "$LOG_DIR" ] && [ -d "$LOG_DIR" ] || return 0
  gmi_refresh
  [ -r "$GMI_FILE" ] || return 0
  for d in 14 30 90; do printf -v "gm_$d" %s ""; printf -v "gg_$d" %s ""; printf -v "gc_$d" %s 0; done
  { read -r line   # pierwsza linia: czas obliczenia
    while IFS='|' read -r d mean g cov; do
      [[ $d =~ ^(14|30|90)$ && $mean =~ ^[0-9]{1,4}$ && $g =~ ^[0-9]{1,2}\.[0-9]$ && $cov =~ ^[0-9]{1,3}$ ]] || continue
      printf -v "gm_$d" %s "$mean"; printf -v "gg_$d" %s "$g"; printf -v "gc_$d" %s "$cov"
    done; } < "$GMI_FILE"
  for d in 14 30 90; do
    n=gg_$d; g=${!n}; n=gc_$d; cov=${!n}; n=gm_$d; mean=${!n}   # pośrednie odwołanie, bez eval
    if [ -n "$g" ] && (( cov >= GMI_MIN_COVERAGE )); then
      [ -n "$best_g" ] || { best_g=$g; best_d=$d; }
      fmt_into disp "$mean"
      rows="$rows--$(tr_ "$T_GMI_ROW" "d=$d" "g=$g" "m=$disp" "u=$UNIT_TXT" "c=$cov") | $NOOP"$'\n'
    else
      rows="$rows--$(tr_ "$T_GMI_LOW" "d=$d" "c=$cov") | $NOOP"$'\n'
    fi
  done
  if [ -n "$best_g" ]; then echo "🩸 $(tr_ "$T_GMI_TITLE" "g=$best_g" "d=$best_d") | $NOOP"
  else echo "🩸 $T_GMI_NONE | $NOOP"; fi
  printf '%s' "$rows"
  # Ostatni wiersz otwiera w przeglądarce stronę ADA o A1C (wyjaśnienie, czym jest i jak się ją interpretuje).
  echo "--$T_GMI_NOTE | href=https://diabetes.org/about-diabetes/a1c"
}

# Log tylko świeżych, zwalidowanych odczytów (nie ostatniego znanego przy braku połączenia).
if [ -z "$offline" ] && [ -n "${epoch:-}" ]; then
  backfill_log "$epoch"    # najpierw uzupełnienie luki (zapisy starsze niż bieżący), potem bieżący odczyt
  log_reading "$epoch" "$val"
fi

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

# --- pasek menu jako obrazek -----------------------------------------------------------------
# Obrazek (PNG, 2x) jest rysowany przez AppKit z JavaScript for Automation (osascript, bez zależności) i
# zapamiętywany w cache/img/<klucz>.b64, więc rysowanie (ok. 0,1 s) zdarza się tylko dla nowej kombinacji
# wartość/strzałka/kolor. Zwykły stan i stan nieaktualny to obrazy szablonowe (templateImage: macOS sam
# dopasowuje kolor do jasnego/ciemnego paska), czerwony i pomarańczowy to obrazy kolorowe. Tekst trafia do
# osascript wyłącznie jako argument, nigdy do kodu skryptu.
JXA='ObjC.import("AppKit");
function run(argv) {
  var text = argv[0], r = +argv[1], g = +argv[2], b = +argv[3], a = +argv[4], scale = 2;
  var font = $.NSFont.monospacedDigitSystemFontOfSizeWeight(13 * scale, $.NSFontWeightMedium);
  var color = $.NSColor.colorWithSRGBRedGreenBlueAlpha(r, g, b, a);
  var attrs = $.NSMutableDictionary.alloc.init;
  attrs.setObjectForKey(font, $.NSFontAttributeName);
  attrs.setObjectForKey(color, $.NSForegroundColorAttributeName);
  var str = $.NSString.stringWithString(text);
  var size = str.sizeWithAttributes(attrs);
  var w = Math.ceil(size.width) + 2, h = 22 * scale;
  var rep = $.NSBitmapImageRep.alloc.initWithBitmapDataPlanesPixelsWidePixelsHighBitsPerSampleSamplesPerPixelHasAlphaIsPlanarColorSpaceNameBytesPerRowBitsPerPixel(null, w, h, 8, 4, true, false, $.NSDeviceRGBColorSpace, 0, 0);
  var ctx = $.NSGraphicsContext.graphicsContextWithBitmapImageRep(rep);
  $.NSGraphicsContext.saveGraphicsState; $.NSGraphicsContext.setCurrentContext(ctx);
  str.drawAtPointWithAttributes($.NSMakePoint(1, (h - size.height) / 2), attrs);
  $.NSGraphicsContext.restoreGraphicsState;
  rep.size = $.NSMakeSize(w / scale, h / scale);
  var png = rep.representationUsingTypeProperties($.NSBitmapImageFileTypePNG, $());
  return ObjC.unwrap(png.base64EncodedStringWithOptions(0));
}'

# menubar_image TEKST KLUCZ R G B A: wypisuje base64 PNG (z cache lub świeżo narysowany), kod 1 przy błędzie.
menubar_image() {
  local text=$1 key=$2 f="$CACHE_DIR/img/$2.b64" b64=""
  [ -r "$f" ] && read -r b64 < "$f"
  # (limit powtórzeń w wyrażeniu regularnym bash na macOS to 255, więc długość sprawdzamy osobno)
  if ! { [[ $b64 =~ ^[A-Za-z0-9+/=]+$ ]] && (( ${#b64} >= 100 && ${#b64} <= 30000 )); }; then
    b64=$(osascript -l JavaScript -e "$JXA" "$text" "$3" "$4" "$5" "$6" 2>/dev/null)
    { [[ $b64 =~ ^[A-Za-z0-9+/=]+$ ]] && (( ${#b64} >= 100 && ${#b64} <= 30000 )); } || return 1
    ensure_dir "${f%/*}"; echo "$b64" > "$f" 2>/dev/null
  fi
  printf '%s' "$b64"
}

# print_menubar_title: pierwsza linia menu (tekst albo obrazek; przy błędzie rysowania wraca do tekstu).
print_menubar_title() {
  local plain kind rgba key img param
  if [ "$MENUBAR_STYLE" = image ]; then
    plain=${stale//$'\xef\xb8\x8f'/}                 # "⚠️" -> "⚠" (glif tekstowy, nie emoji: pasuje do szablonu)
    case $color in
      *red*)    kind=r; rgba="1 0.23 0.19 1"; param=image ;;
      *orange*) kind=o; rgba="1 0.58 0 1";    param=image ;;
      *gray*)   kind=g; rgba="0 0 0 0.55";    param=templateImage ;;
      *)        kind=n; rgba="0 0 0 1";       param=templateImage ;;
    esac
    key="${kind}_${trend}_${vtxt//[^0-9]/p}_${plain//[^A-Za-z0-9]/_}"
    # shellcheck disable=SC2086
    if img=$(menubar_image "$vtxt $arrow$plain" "$key" $rgba); then
      echo "| $param=$img"
      echo "---"
      echo "$vtxt $UNIT_TXT $arrow$stale"      # wartość także jako tekst (czytelność, czytniki ekranu)
      return 0
    fi
  fi
  echo "${vtxt} ${arrow}${stale}${color}"
  echo "---"
}

color=""
(( val < GLUCOSE_LOW ))  && color=" | color=red"
(( val > GLUCOSE_HIGH )) && color=" | color=orange"
[ -n "$stale" ] && [ -z "$color" ] && color=" | color=gray"

print_menubar_title
# Czas pomiaru wyświetlamy sami, z epoch (czas lokalny). Surowy tekst z API trafiłby do menu, gdzie
# "|" rozpoczyna parametry SwiftBara (wstrzyknięcie np. shell=), więc nigdy go nie wypisujemy.
echo "$T_MEASURED: $when_txt ($age_txt)"
[ -n "$delta_txt" ] && echo "$delta_txt"
if [ -n "$offline" ]; then
  echo "$T_OFFLINE_MSG | color=red"
  echo "$(reason_text) | color=red"
elif [ -n "$stale" ]; then
  echo "$T_STALE_MSG | color=red"
fi
print_stats
print_gmi
print_footer
exit 0
