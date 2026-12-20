# --- menu bar as an image --------------------------------------------------------------------
# The image (PNG, 2x) is drawn by AppKit through JavaScript for Automation (osascript, no dependencies) and
# kept in ONE file with a fixed name, cache/menubar.b64 (the key of the picture on the first line, the base64 PNG on the second), so drawing (about 0.1 s)
# happens only when the value, arrow, colour or age changes; the file is then rewritten, never a new one added. The normal and stale states are template images (templateImage: macOS
# tints them for a light/dark menu bar), red and orange are coloured images. The text goes to
# osascript only as an argument, never into the script code.
JXA='ObjC.import("AppKit");
function run(argv) {
  var text = argv[0], r = +argv[1], g = +argv[2], b = +argv[3], a = +argv[4], scale = 2;
  // optional chart in front of the text: argv[5] = 24 hourly means of the last 24 hours (0 = no data), argv[6], argv[7] = the low and the high limit
  var vals = (argv[5] || "").split(",").map(function (x) { return +x; }), lo = +argv[6], hi = +argv[7];
  var nb = vals.length >= 6 && vals.length <= 48 ? vals.length : 0, bw = 2, step = 3, pad = 4, fw = nb ? nb * step + 2 * pad - 1 : 0, gap = nb ? 6 : 0;
  var font = $.NSFont.monospacedDigitSystemFontOfSizeWeight(13 * scale, $.NSFontWeightMedium);
  var color = $.NSColor.colorWithSRGBRedGreenBlueAlpha(r, g, b, a);
  var attrs = $.NSMutableDictionary.alloc.init;
  attrs.setObjectForKey(font, $.NSFontAttributeName);
  attrs.setObjectForKey(color, $.NSForegroundColorAttributeName);
  var str = $.NSString.stringWithString(text);
  var size = str.sizeWithAttributes(attrs);
  var w = fw + gap + Math.ceil(size.width) + 2, h = 22 * scale;
  var rep = $.NSBitmapImageRep.alloc.initWithBitmapDataPlanesPixelsWidePixelsHighBitsPerSampleSamplesPerPixelHasAlphaIsPlanarColorSpaceNameBytesPerRowBitsPerPixel(null, w, h, 8, 4, true, false, $.NSDeviceRGBColorSpace, 0, 0);
  var ctx = $.NSGraphicsContext.graphicsContextWithBitmapImageRep(rep);
  $.NSGraphicsContext.saveGraphicsState; $.NSGraphicsContext.setCurrentContext(ctx);
  var pal = [[0.63, 0.08, 0.11], [0.90, 0.20, 0.18], [0.18, 0.61, 0.29], [0.94, 0.63, 0.13], [0.78, 0.42, 0.0]];   // very low, low, in range, high, very high
  if (nb) {   // a delicate frame round the chart: a thin rounded outline in a grey that shows on a light and on a dark menu bar
    var frame = $.NSBezierPath.bezierPathWithRoundedRectXRadiusYRadius($.NSMakeRect(1, 3, fw - 1, h - 6), 5, 5);
    frame.lineWidth = 1;
    $.NSColor.colorWithSRGBRedGreenBlueAlpha(0.5, 0.5, 0.5, 0.55).setStroke;
    frame.stroke;
  }
  for (var i = 0; i < nb; i++) {
    var v = vals[i], x = i * step + pad;
    if (!(v > 0)) { $.NSColor.colorWithSRGBRedGreenBlueAlpha(0.5, 0.5, 0.5, 0.45).setFill; $.NSBezierPath.fillRect($.NSMakeRect(x, h / 2 - 1, bw, 2)); continue; }
    var c = v < 54 ? pal[0] : (v < lo ? pal[1] : (v <= hi ? pal[2] : (v <= 250 ? pal[3] : pal[4])));
    var bh = 4 + Math.max(0, Math.min(260, v - 40)) / 260 * (h - 18);
    $.NSColor.colorWithSRGBRedGreenBlueAlpha(c[0], c[1], c[2], 1).setFill;
    $.NSBezierPath.fillRect($.NSMakeRect(x, 7, bw, bh));
  }
  str.drawAtPointWithAttributes($.NSMakePoint(fw + gap + 1, (h - size.height) / 2), attrs);
  $.NSGraphicsContext.restoreGraphicsState;
  rep.size = $.NSMakeSize(w / scale, h / scale);
  var png = rep.representationUsingTypeProperties($.NSBitmapImageFileTypePNG, $());
  return ObjC.unwrap(png.base64EncodedStringWithOptions(0));
}'

# menubar_series: the glucose of the last 24 hours for the little chart in front of the value: 24 hourly means, oldest first, comma separated, 0 for an
# hour without a reading. Prints nothing without a log or with fewer than 6 hours that have a reading.
menubar_series() {
  [ -n "$LOG_DIR" ] && [ -d "$LOG_DIR" ] || return 0
  local f1 f2 day1 day2
  day1=$(date -r $(( NOW - 86400 )) +%d-%m-%Y 2>/dev/null); day2=${d_file:-$(date -r "$NOW" +%d-%m-%Y)}
  f1="$LOG_DIR/$day1.log"; f2="$LOG_DIR/$day2.log"
  [ -r "$f1" ] || f1=/dev/null
  [ -r "$f2" ] && [ "$f1" != "$f2" ] || f2=/dev/null
  LC_ALL=C awk -F, -v t0="$(( NOW - 86400 ))" -v t1="$NOW" '
    $5 ~ /^[0-9]+$/ && length($5) >= 9 && $5 + 0 >= t0 && $5 + 0 <= t1 && $3 + 0 > 0 { b = int(($5 - t0) / 3600); if (b > 23) b = 23; s[b] += $3; c[b]++ }
    END { for (b = 0; b < 24; b++) { if (c[b] > 0) { out = out (b ? "," : "") int(s[b] / c[b] + 0.5); n++ } else out = out (b ? "," : "") "0" }
          if (n >= 6) print out }' "$f1" "$f2" 2>/dev/null
}

# menubar_image TEXT KEY R G B A [SERIES LOW HIGH]: prints a base64 PNG (from the cache file or freshly drawn), returns 1 on failure.
menubar_image() {
  local text=$1 key=$2 f="$CACHE_DIR/menubar.b64" fk="" b64=""
  [ -d "$CACHE_DIR/img" ] && rm -rf "$CACHE_DIR/img"                    # the per-value cache of the older versions
  [ -r "$f" ] && { IFS= read -r fk; IFS= read -r b64; } < "$f"
  # (the repetition limit of bash regexes on macOS is 255, so the length is checked separately)
  if [ "$fk" != "$key" ] || ! { [[ $b64 =~ ^[A-Za-z0-9+/=]+$ ]] && (( ${#b64} >= 100 && ${#b64} <= 30000 )); }; then
    b64=$(osascript -l JavaScript -e "$JXA" "$text" "$3" "$4" "$5" "$6" "${7:-}" "${8:-0}" "${9:-0}" 2>/dev/null)
    { [[ $b64 =~ ^[A-Za-z0-9+/=]+$ ]] && (( ${#b64} >= 100 && ${#b64} <= 30000 )); } || return 1
    ensure_dir "${f%/*}"
    if printf '%s\n%s\n' "$key" "$b64" > "$f.tmp.$$" 2>/dev/null; then mv "$f.tmp.$$" "$f" 2>/dev/null || rm -f "$f.tmp.$$"; else rm -f "$f.tmp.$$"; fi
  fi
  printf '%s' "$b64"
}

# print_menubar_title: the first menu line (text or image; falls back to text if drawing fails).
print_menubar_title() {
  local plain kind rgba key img param series=""
  if [ "$MENUBAR_STYLE" = image ]; then
    (( MENUBAR_CHART )) && series=$(menubar_series)
    plain=${stale//$'\xef\xb8\x8f'/}                 # "⚠️" -> "⚠" (text glyph, not emoji: fits the template)
    case $color in
      *red*)    kind=r; rgba="1 0.23 0.19 1"; param=image ;;
      *orange*) kind=o; rgba="1 0.58 0 1";    param=image ;;
      *gray*)   kind=g; rgba="0 0 0 0.55";    param=templateImage ;;
      *)        kind=n; rgba="0 0 0 1";       param=templateImage ;;
    esac
    key="${kind}_${trend}_${vtxt//[^0-9]/p}_${plain//[^A-Za-z0-9]/_}"
    if [ -n "$series" ]; then
      # with the chart the picture is coloured as a whole (a template image has one colour): the value takes the colour of its state, green in range
      case $kind in n) rgba="0.18 0.61 0.29 1" ;; g) rgba="0.5 0.5 0.5 0.9" ;; esac
      param=image; key="c${key}|$series|$A_LOW|$A_HIGH"
    fi
    # shellcheck disable=SC2086
    if img=$(menubar_image "$vtxt $arrow$plain" "$key" $rgba "$series" "$A_LOW" "$A_HIGH"); then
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
    if [[ $l == *" shell="* ]]; then INFO_ROWS="$INFO_ROWS----$l"$'\n'                              # already harmless (the sensor and the statistics rows)
    elif [[ $l == *" | "* ]]; then INFO_ROWS="$INFO_ROWS----$l $NOOP"$'\n'
    else INFO_ROWS="$INFO_ROWS----$l | $NOOP"$'\n'; fi
  done <<<"$1"
}

