# --- menu bar as an image --------------------------------------------------------------------
# The image (PNG, 2x) is drawn by AppKit through JavaScript for Automation (osascript, no dependencies) and
# cached in cache/img/<key>.b64, so drawing (about 0.1 s) happens only for a new
# value/arrow/colour combination. The normal and stale states are template images (templateImage: macOS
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

# menubar_image TEXT KEY R G B A: prints a base64 PNG (from the cache or freshly drawn), returns 1 on failure.
menubar_image() {
  local text=$1 key=$2 f="$CACHE_DIR/img/$2.b64" b64=""
  [ -r "$f" ] && read -r b64 < "$f"
  # (the repetition limit of bash regexes on macOS is 255, so the length is checked separately)
  if ! { [[ $b64 =~ ^[A-Za-z0-9+/=]+$ ]] && (( ${#b64} >= 100 && ${#b64} <= 30000 )); }; then
    b64=$(osascript -l JavaScript -e "$JXA" "$text" "$3" "$4" "$5" "$6" 2>/dev/null)
    { [[ $b64 =~ ^[A-Za-z0-9+/=]+$ ]] && (( ${#b64} >= 100 && ${#b64} <= 30000 )); } || return 1
    ensure_dir "${f%/*}"; echo "$b64" > "$f" 2>/dev/null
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
      echo "$vtxt $UNIT_TXT $arrow$stale"      # the value also as text (readability, screen readers)
      return 0
    fi
  fi
  echo "${vtxt} ${arrow}${stale}${color}"
  echo "---"
}
# We format the measurement time ourselves, from the epoch (local time). Raw API text would reach the menu, where
# "|" starts SwiftBar parameters (injection of e.g. shell=), so we never print it.
# The facts about the reading (when, change, sensor) are collected for the Info submenu in the footer (print_footer).
info_row() { if [[ $1 == *" | "* ]]; then INFO_ROWS="$INFO_ROWS--$1 $NOOP"$'\n'; else INFO_ROWS="$INFO_ROWS--$1 | $NOOP"$'\n'; fi; }

