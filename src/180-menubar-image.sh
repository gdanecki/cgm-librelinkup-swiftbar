# --- menu bar as an image --------------------------------------------------------------------
# The image (PNG, 2x) is drawn by AppKit through JavaScript for Automation (osascript, no dependencies) and
# kept in ONE file with a fixed name, cache/menubar.b64 (the key of the picture on the first line, the base64 PNG on the second), so drawing (about 0.1 s)
# happens only when the value, arrow, colour or age changes; the file is then rewritten, never a new one added. The normal and stale states are template images (templateImage: macOS
# tints them for a light/dark menu bar), red and orange are coloured images. The text goes to
# osascript only as an argument, never into the script code.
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

# menubar_image TEXT KEY R G B A: prints a base64 PNG (from the cache file or freshly drawn), returns 1 on failure.
menubar_image() {
  local text=$1 key=$2 f="$CACHE_DIR/menubar.b64" fk="" b64=""
  [ -d "$CACHE_DIR/img" ] && rm -rf "$CACHE_DIR/img"                    # the per-value cache of the older versions
  [ -r "$f" ] && { IFS= read -r fk; IFS= read -r b64; } < "$f"
  # (the repetition limit of bash regexes on macOS is 255, so the length is checked separately)
  if [ "$fk" != "$key" ] || ! { [[ $b64 =~ ^[A-Za-z0-9+/=]+$ ]] && (( ${#b64} >= 100 && ${#b64} <= 30000 )); }; then
    b64=$(osascript -l JavaScript -e "$JXA" "$text" "$3" "$4" "$5" "$6" 2>/dev/null)
    { [[ $b64 =~ ^[A-Za-z0-9+/=]+$ ]] && (( ${#b64} >= 100 && ${#b64} <= 30000 )); } || return 1
    ensure_dir "${f%/*}"
    if printf '%s\n%s\n' "$key" "$b64" > "$f.tmp.$$" 2>/dev/null; then mv "$f.tmp.$$" "$f" 2>/dev/null || rm -f "$f.tmp.$$"; else rm -f "$f.tmp.$$"; fi
  fi
  printf '%s' "$b64"
}

# print_menubar_title: the first menu line (text or image; falls back to text if drawing fails).
print_menubar_title() {
  local plain kind rgba key img param
  if [ "$MENUBAR_STYLE" = image ]; then
    plain=${stale//$'\xef\xb8\x8f'/}                 # "⚠️" -> "⚠" (text glyph, not emoji: fits the template)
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
      return 0
    fi
  fi
  echo "${vtxt} ${arrow}${stale}${color}"
  echo "---"
}
# We format the measurement time ourselves, from the epoch (local time). Raw API text would reach the menu, where
# "|" starts SwiftBar parameters (injection of e.g. shell=), so we never print it.
# The facts about the reading (when, change, sensor) are collected for the Info submenu in the footer (print_footer).
# info_row TEXT: a row of the Info submenu (in Tools, so four dashes). A multi-line TEXT (the sensor line and its own submenu) has the four dashes in front of
# every line, which puts the lines of its own submenu (they start with two dashes) one level deeper, six dashes in all.
info_row() {
  local l
  while IFS= read -r l; do
    if [[ $l == *" | "* ]]; then INFO_ROWS="$INFO_ROWS----$l $NOOP"$'\n'; else INFO_ROWS="$INFO_ROWS----$l | $NOOP"$'\n'; fi
  done <<<"$1"
}

