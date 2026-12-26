# --- Core ---
# Core: the language of the menu and the texts (the English ones are built in, see 025; the others come from i18n/*.lang).

# SwiftBar treats every file in its plugin folder as a plugin, so translations must NOT live there.
# The i18n directory is looked up in this order: next to the script (after resolving symlinks, i.e. in the clone
# of the repository), then in the working directory ($BASE/i18n).
# find_i18n_dir: sets SCRIPT_DIR (where the script really is, symlinks resolved) and I18N_DIR (empty when there is none).
find_i18n_dir() {
  local src t d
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
}

# choose_language: sets LANG_CODE (the configured language, else the macOS one, else English) to a language that has a file.
choose_language() {
  local LANG_USER LANG_CACHE out lang_re want_lang
  LANG_USER=$LANG_CODE   # value given by the user (for a warning when there is no language file)
  LANG_SETTING=$LANG_CODE   # ... and for the menu: empty = automatic (LANG_CODE is the language that is used from here on)
  if [ -z "$LANG_CODE" ]; then
    # First preferred macOS language, e.g. "pl-PL" => "pl". The result is cached and recomputed
    # only after the global macOS preferences change (file newer than the cache), because `defaults` is slow.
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
  # The code ends up in a file path: letters only, and the matching file must exist; otherwise English.
  want_lang=$LANG_CODE
  [[ $LANG_CODE =~ ^[a-z]{2,3}$ && -n "$I18N_DIR" && -f "$I18N_DIR/$LANG_CODE.lang" ]] \
    || { [ -n "$LANG_USER" ] && [ -n "$I18N_DIR" ] && cfg_warn invalid LANG_CODE "$LANG_USER" en; LANG_CODE="en"; }
  # No i18n folder at all (a copied script, a broken install): English is built in, but someone who wants another
  # language should be told why they do not get it.
  [ -z "$I18N_DIR" ] && [ "$want_lang" != en ] && [[ $want_lang =~ ^[a-z]{2,3}$ ]] && cfg_warn i18n "$want_lang"
}

# lang_name FILE: the name of the language in its own language (the T_LANG_NAME line of a translation file, read without running anything); fails when
# the file has none. Used for the list of languages in Settings -> Language.
lang_name() {
  local l
  while IFS= read -r l || [ -n "$l" ]; do
    if [[ $l == T_LANG_NAME=* ]]; then
      l=${l#T_LANG_NAME=}; l=${l%$'\r'}
      case $l in \"*\"|\'*\') l=${l:1:${#l}-2} ;; esac
      l=${l//|/}; printf '%s' "${l//[[:cntrl:]]/}"
      return 0
    fi
  done < "$1"
  return 1
}

# installed_languages: the codes of the translation files that are installed (two or three letters), one per line, in the order of the file names.
installed_languages() {
  local f c
  [ -n "$I18N_DIR" ] || return 0
  for f in "$I18N_DIR"/*.lang; do
    c=${f##*/}; c=${c%.lang}
    [[ $c =~ ^[a-z]{2,3}$ ]] && echo "$c"
  done
  return 0
}

# load_lang_text TEXT: reads T_KEY="value" lines. The text is PARSED, never executed (no source/eval),
# so a third-party translation file cannot run code; $(...) and `...` in values stay plain text.
# The "|" character is removed because in a menu line SwiftBar would treat it as the start of parameters (e.g. shell=).
load_lang_text() {
  local line k v re='^(T_[A-Z0-9_]+)=(.*)$'
  while IFS= read -r line || [ -n "$line" ]; do
    line=${line%$'\r'}
    [[ $line =~ $re ]] || continue
    k=${BASH_REMATCH[1]}; v=${BASH_REMATCH[2]}
    case $v in \"*\"|\'*\') v=${v:1:${#v}-2} ;; esac
    printf -v "$k" %s "${v//|/}"
  done <<<"$1"
}

# load_lang FILE: the same for a translation file (missing file = nothing to load).
load_lang() {
  local txt=""
  [ -r "$1" ] || return 0
  IFS= read -r -d '' txt < "$1"
  load_lang_text "$txt"
}

# load_texts: the built-in English texts first (a default for every key), then the chosen language over them.
load_texts() {
  load_lang_text "$EN_LANG"
  [ "$LANG_CODE" = "en" ] || load_lang "$I18N_DIR/$LANG_CODE.lang"
}

# tr TEXT KEY=VALUE...  - substitutes {key} placeholders with values (no eval).
tr_() {
  local out=$1 kv; shift
  for kv in "$@"; do out=${out//"{${kv%%=*}}"/${kv#*=}}; done
  printf '%s' "$out"
}
