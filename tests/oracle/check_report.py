#!/usr/bin/env python3
"""Independent check of the HTML report: recomputes everything from the CSV logs and compares it with the page.
usage: check_report.py LOGDIR REPORT.html DAYS NOW [NIGHT_START NIGHT_END]   -> prints one line per check, 'OK ...' or 'BAD ...'."""
import sys, glob, csv, re, math, datetime as dt

logdir, html, DAYS, NOW = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
# Windows are cut like the plugin does: by the UTC epoch when a row has one, otherwise by local date and time
# (compared at minute precision against the window start).
now = dt.datetime.fromtimestamp(NOW)
t0 = (now - dt.timedelta(days=DAYS)).replace(second=0, microsecond=0)
t1 = (now - dt.timedelta(days=2 * DAYS)).replace(second=0, microsecond=0)
e0, e1 = NOW - DAYS * 86400, NOW - 2 * DAYS * 86400
seen, allrows = set(), []
for f in glob.glob(logdir + "/*.log"):
    for r in csv.DictReader(open(f)):
        t = dt.datetime.strptime(r["date"] + " " + r["time"], "%Y-%m-%d %H:%M")
        ep = r.get("epoch") or ""
        ident = ("e", int(ep)) if ep.isdigit() and len(ep) >= 9 else ("k", t)
        if ident in seen:
            continue
        seen.add(ident)
        allrows.append((t, int(r["value_mg_dl"]), int(ep) if ident[0] == "e" else None))
allrows.sort(key=lambda r: (r[0], r[2] or 0))
LO, HI = 70, 180
NLO, NHI = 80, 140            # the default narrow range

def in_period(row, lo_epoch, lo_text, hi_epoch=None, hi_text=None):
    t, _, ep = row
    if ep is not None:
        return ep >= lo_epoch and (hi_epoch is None or ep < hi_epoch)
    return t >= lo_text and (hi_text is None or t < hi_text)

def stats(rows):
    rows = [(r[0], r[1]) for r in rows]
    v = [x for _, x in rows]
    n = len(v)
    mean = sum(v) / n
    sd = math.sqrt(sum(x * x for x in v) / n - mean ** 2)
    hb = {}
    for t, x in rows:
        hb.setdefault(t.replace(minute=0), []).append(x)
    gm = sum(sum(l) / len(l) for l in hb.values()) / len(hb)
    cov = min(100, 100 * len(hb) / (DAYS * 24))
    eps, cur = [], None
    tmin = lambda t: int(t.timestamp() // 60)
    for t, x in rows:
        if x < LO:
            if cur and tmin(t) - cur[1] > 20:
                eps.append(cur); cur = None
            if not cur:
                cur = [tmin(t), tmin(t), x, t]
            else:
                cur[1] = tmin(t); cur[2] = min(cur[2], x)
        elif cur:
            eps.append(cur); cur = None
    if cur:
        eps.append(cur)
    p = lambda c: round(100 * c / n)
    return dict(n=n, mean=round(mean), sd=round(sd), cv=round(100 * sd / mean), min=min(v), max=max(v),
                gmi=round(3.31 + 0.02392 * gm, 1), cov=round(cov),
                vl=p(sum(x < 54 for x in v)), lw=p(sum(54 <= x < LO for x in v)), ir=p(sum(LO <= x <= HI for x in v)),
                hg=p(sum(HI < x <= 250 for x in v)), vh=p(sum(x > 250 for x in v)),
                lows=len(eps), lowmin=sum(e[1] - e[0] + 1 for e in eps),
                episodes=[(e[3].strftime("%Y-%m-%d %H:%M"), e[1] - e[0] + 1, e[2]) for e in eps])

cur = stats([r for r in allrows if in_period(r, e0, t0)])
prev = stats([r for r in allrows if in_period(r, e1, t1, e0, t0)])
s = open(html).read()
text = re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", re.sub(r"<style>.*?</style>", "", s, flags=re.S)))
bad = 0
def check(name, ok, detail=""):
    global bad
    print(("OK  " if ok else "BAD ") + name + ("" if ok else "  " + detail))
    bad += 0 if ok else 1

def card(label):
    m = re.search(re.escape(label) + r" ([\d.]+)", text)
    return m.group(1) if m else None

check("readings (duplicates dropped)", card("Readings") == str(cur["n"]), f"{card('Readings')} vs {cur['n']}")
check("mean", card("Mean glucose") == str(cur["mean"]))
check("standard deviation", card("Standard deviation") == str(cur["sd"]))
check("coefficient of variation", card("Variability (CV)") == str(cur["cv"]))
mm = re.search(r"Lowest / highest (\d+) / (\d+)", text)
check("lowest / highest", bool(mm) and (int(mm.group(1)), int(mm.group(2))) == (cur["min"], cur["max"]))
check("coverage", re.search(r"Data coverage (\d+)%", text).group(1) == str(cur["cov"]))
gm = re.search(r"GMI \(est\. A1C\) ([\d.]+)%", text)
check("GMI (shown only with >= 70% coverage)", (gm and float(gm.group(1)) == cur["gmi"]) if cur["cov"] >= 70 else gm is None)
bar = [int(x) for x in re.findall(r"flex:(\d+);background", s)[:5]]
check("time in ranges", bar == [cur["vl"], cur["lw"], cur["ir"], cur["hg"], cur["vh"]], f"{bar} vs {[cur[k] for k in ('vl','lw','ir','hg','vh')]}")
eps = re.findall(r"<tr><td>(\d{4}-\d\d-\d\d \d\d:\d\d)</td><td>(\d+)</td><td>(\d+)</td></tr>", s)
check("low episodes (the last 25)", [(a, int(b), int(c)) for a, b, c in eps] == cur["episodes"][-25:])

def row(label):
    m = re.search(r"<tr><td>" + re.escape(label) + r"(?: \(mg/dL\))?</td><td>([^<]*)</td><td>([^<]*)</td><td>([^<]*)</td></tr>", s)
    return m.groups() if m else None
cmp_rows = {"Readings": "n", "Data coverage": "cov", "Mean glucose": "mean", "GMI (est. A1C)": "gmi", "Variability (CV)": "cv",
            "Time in range": "ir", "Time below range": None, "Time above range": None, "Low episodes": "lows", "Minutes below range": "lowmin"}
cmpbad = 0
for label, key in cmp_rows.items():
    r = row(label)
    if not r:
        cmpbad += 1; continue
    if key is None:
        e = (prev["vl"] + prev["lw"], cur["vl"] + cur["lw"]) if "below" in label else (prev["hg"] + prev["vh"], cur["hg"] + cur["vh"])
    else:
        e = (prev[key], cur[key])
    pct = "%" if key in ("cov", "gmi", "cv", "ir", None) else ""
    if (r[0], r[1]) != (f"{e[0]}{pct}", f"{e[1]}{pct}"):
        cmpbad += 1; print("   comparison row", label, "got", r[:2], "expected", e)
check("comparison with the previous period (10 rows)", cmpbad == 0)

W, Hh, left, top = 720, 300, 46, 10
pw, ph = W - left - 12, Hh - top - 30
yy = lambda v: top + ph * (300 - min(300, max(40, v))) / 260
xx = lambda h: left + pw * (h + 0.5) / 24
def nearest_rank(l, p):
    l = sorted(l); k = max(1, math.ceil(p * len(l) / 100 - 1e-9)); return l[k - 1]
hod = {}
for row in allrows:
    if in_period(row, e0, t0):
        hod.setdefault(row[0].hour, []).append(row[1])
med = sorted((xx(h), yy(nearest_rank(l, 50))) for h, l in hod.items() if len(l) >= 3)
pl = re.findall(r'<polyline points="([^"]+)" fill="none" stroke="#1b4f9c"', s)
got = sorted(tuple(map(float, p.split(","))) for seg in pl for p in seg.split())
check("median line of the daily profile", len(got) == len(med) and all(abs(a[0]-b[0]) < .06 and abs(a[1]-b[1]) < .06 for a, b in zip(got, med)))
# --- night and day (default 00:00-06:00 and the rest; the night may span midnight)
NS, NE = (int(sys.argv[5]), int(sys.argv[6])) if len(sys.argv) > 6 else (0, 6)
is_night = lambda t: (NS <= t.hour < NE) if NS < NE else (t.hour >= NS or t.hour < NE)
currows = [r for r in allrows if in_period(r, e0, t0)]
for name, label, sel in (("night", "Night \\(%02d:00-%02d:00\\)" % (NS, NE), is_night), ("day", "Day \\(%02d:00-%02d:00\\)" % (NE, NS), lambda t: not is_night(t))):
    v = [r[1] for r in currows if sel(r[0])]
    n = len(v); m = sum(v) / n; sd = math.sqrt(sum(x * x for x in v) / n - m * m)
    pc = lambda c: round(100 * c / n)
    exp = (n, round(m), round(100 * sd / m), pc(sum(LO <= x <= HI for x in v)), pc(sum(x < LO for x in v)), pc(sum(x > HI for x in v)),
           pc(sum(NLO <= x <= NHI for x in v)))
    mt = re.search(label + r" (\d+) (\d+) (\d+)% (\d+)% (\d+)% (\d+)% (\d+)%", text)
    got = tuple(int(x) for x in mt.groups()) if mt else None
    check("%s: readings, mean, CV, in range, below, above, narrow" % name, got == exp, f"{got} vs {exp}")
for name, label, sel in (("weekdays", "Weekdays \\(Mon-Fri\\)", lambda t: t.weekday() < 5), ("weekend", "Weekends \\(Sat-Sun\\)", lambda t: t.weekday() >= 5)):
    v = [r[1] for r in currows if sel(r[0])]
    if not v:
        check("%s: no readings, no row" % name, re.search(label, text) is None); continue
    n = len(v); m = sum(v) / n; sd = math.sqrt(sum(x * x for x in v) / n - m * m)
    pc = lambda c: round(100 * c / n)
    exp = (n, round(m), round(100 * sd / m), pc(sum(LO <= x <= HI for x in v)), pc(sum(x < LO for x in v)), pc(sum(x > HI for x in v)),
           pc(sum(NLO <= x <= NHI for x in v)))
    mt = re.search(label + r" (\d+) (\d+) (\d+)% (\d+)% (\d+)% (\d+)% (\d+)%", text)
    got = tuple(int(x) for x in mt.groups()) if mt else None
    check("%s: readings, mean, CV, in range, below, above, narrow" % name, got == exp, f"{got} vs {exp}")

# --- the narrow range and the glycemia risk index (GRI), for the period and the one before it
def gri_of(rows):
    v = [r[1] for r in rows]; n = len(v)
    pcts = lambda f: 100 * sum(f(x) for x in v) / n
    return min(100.0, 3.0 * pcts(lambda x: x < 54) + 2.4 * pcts(lambda x: 54 <= x < 70) + 1.6 * pcts(lambda x: x > 250) + 0.8 * pcts(lambda x: 180 < x <= 250))
def narrow_of(rows):
    v = [r[1] for r in rows]; return round(100 * sum(NLO <= x <= NHI for x in v) / len(v))
prevrows = [r for r in allrows if in_period(r, e1, t1, e0, t0)]
g_cur, g_prev = gri_of(currows), gri_of(prevrows)
mt = re.search(r"Time in narrow range \(%d-%d mg/dL\) (\d+)%%" % (NLO, NHI), text)
check("time in the narrow range", bool(mt) and int(mt.group(1)) == narrow_of(currows), f"{mt and mt.group(1)} vs {narrow_of(currows)}")
mt = re.search(r"GRI \(glycemia risk index\) ([\d.]+) \(([A-E])\)", text)
zone = "ABCDE"[min(4, int(float("%.1f" % g_cur)) // 20)]
check("GRI and its zone", bool(mt) and mt.group(1) == "%.1f" % g_cur and mt.group(2) == zone, f"{mt and mt.groups()} vs {'%.1f' % g_cur} {zone}")
rows_ = re.findall(r"<tr><td>(Time in narrow range \([^)]*\)|GRI \(glycemia risk index\))</td><td>([^<]*)</td><td>([^<]*)</td><td>([^<]*)</td></tr>", s)
want = {"narrow": (str(narrow_of(prevrows)) + "%", str(narrow_of(currows)) + "%", "%+d" % (narrow_of(currows) - narrow_of(prevrows))),
        "GRI": ("%.1f" % g_prev, "%.1f" % g_cur, "%+.1f" % (float("%.1f" % g_cur) - float("%.1f" % g_prev)))}
gotc = {("narrow" if lbl.startswith("Time") else "GRI"): tuple(rest) for lbl, *rest in rows_}
check("narrow range and GRI in the comparison", gotc == want, f"{gotc} vs {want}")

# --- notes: only those of the current period, each with the reading near it and the extremes of the next 2 hours
exp_notes = []
for r in csv.DictReader(open(logdir + "/notes.csv")):
    ep = int(r["epoch"])
    if not (e0 <= ep <= NOW):
        continue
    near = sorted((abs(x[2] - ep), x[2], x[1]) for x in allrows if x[2] is not None and abs(x[2] - ep) <= 600)
    nxt = [x[1] for x in allrows if x[2] is not None and 0 <= x[2] - ep <= 7200]
    exp_notes.append((r["date"] + " " + r["time"], r["note"], str(near[0][2]) if near else "&ndash;",
                      str(max(nxt)) if nxt else "&ndash;", str(min(nxt)) if nxt else "&ndash;"))
got_notes = re.findall(r'<tr><td>(\d{4}-\d\d-\d\d \d\d:\d\d)</td><td style="text-align:left">([^<]*)</td><td>([^<]*)</td><td>([^<]*)</td><td>([^<]*)</td></tr>', s)
exp_notes = [(a, b.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;"), c, d, e) for a, b, c, d, e in exp_notes]
# --- the "After meals" section: notes holding a meal word, their readings around them averaged
MEAL_WORDS = ["meal", "lunch", "dinner", "breakfast", "supper", "snack"]
rowsep = sorted((x for x in allrows if x[2] is not None), key=lambda x: (x[0], x[2]))
meals = []
for r in csv.DictReader(open(logdir + "/notes.csv")):
    ep = int(r["epoch"])
    if not (e0 <= ep <= NOW) or not any(w in r["note"].lower() for w in MEAL_WORDS):
        continue
    near = sorted((abs(x[2] - ep), x[2], x[1]) for x in rowsep if abs(x[2] - ep) <= 600)
    nxt = [(x[2] - ep, x[1]) for x in rowsep if 0 <= x[2] - ep <= 7200]
    if not near or not nxt:
        continue
    hi = max(v for _, v in nxt); hit = int(next(d for d, v in nxt if v == hi) / 60 + 0.5)
    c2 = [(abs(x[2] - ep - 7200), i, x[1]) for i, x in enumerate(rowsep) if abs(x[2] - ep - 7200) <= 600]
    meals.append((near[0][2], hi, hit, min(c2)[2] if c2 else None))
sec = re.search(r"After meals Average \((\d+) meals\)(.*?)(?:Notes containing|$)", text)
if len(meals) >= 3:
    n = len(meals); f0 = lambda x: "%.0f" % x
    v2 = [m[3] for m in meals if m[3] is not None]
    exp = [str(n), f0(sum(m[0] for m in meals) / n), f0(sum(m[1] for m in meals) / n), f0(sum(m[1] - m[0] for m in meals) / n),
           f0(sum(m[2] for m in meals) / n), f0(sum(v2) / len(v2)) if v2 else None]
    got = None
    if sec:
        vals = re.findall(r"\(mg/dL\) (\+?-?\d+)|Minutes to the highest (\d+)", sec.group(2))
        flat = [a or b for a, b in vals]
        got = [sec.group(1)] + [x.lstrip("+") for x in flat]
    check("after meals: the average of %d meals" % n, got == [e for e in exp if e is not None], f"{got} vs {exp}")
else:
    check("after meals: fewer than three meals, no section", sec is None)
check("notes of the period with the glucose around them (%d)" % len(exp_notes), len(exp_notes) >= 3 and got_notes == exp_notes, f"{got_notes} vs {exp_notes}")
# --- the heat map (every date x hour), the time in ranges by hour, the best and the hardest day
cells = {}
for r in currows:
    cells.setdefault((r[0].strftime("%Y-%m-%d"), r[0].hour), []).append(r[1])
exp_cells = {(d, h): (int(sum(v) / len(v) + 0.5), len(v)) for (d, h), v in cells.items()}
got_cells = {(a, int(b)): (int(c), int(n)) for a, b, c, n in re.findall(r"<title>(\d{4}-\d\d-\d\d) (\d\d):00: (\d+) mg/dL, (\d+)</title>", s)}
check("heat map: the mean and the number of readings of every hour of every date (%d cells)" % len(exp_cells), got_cells == exp_cells,
      f"{len(got_cells)} cells, e.g. missing {list(set(exp_cells) - set(got_cells))[:3]}, different {[k for k in exp_cells if k in got_cells and got_cells[k] != exp_cells[k]][:3]}")
byhour = {}
for r in currows:
    byhour.setdefault(r[0].hour, []).append(r[1])
exp_h = {h: (int(100 * sum(x < LO for x in v) / len(v) + 0.5), int(100 * sum(LO <= x <= HI for x in v) / len(v) + 0.5),
             int(100 * sum(x > HI for x in v) / len(v) + 0.5), len(v)) for h, v in byhour.items()}
got_h = {int(h): tuple(map(int, rest)) for h, *rest in re.findall(r"<title>(\d\d):00: (\d+)% below, (\d+)% in range, (\d+)% above \((\d+)\)</title>", s)}
check("time in ranges by hour of the day", got_h == exp_h, f"{got_h} vs {exp_h}")
bydate = {}
for r in currows:
    bydate.setdefault(r[0].strftime("%Y-%m-%d"), []).append(r)
days_ = []
for d in sorted(bydate):
    v = [x[1] for x in bydate[d]]; n = len(v)
    days_.append((d, int(100 * sum(LO <= x <= HI for x in v) / n + 0.5), int(100 * sum(x < LO for x in v) / n + 0.5), len({x[0].hour for x in bydate[d]})))
cand = [x for x in days_ if x[3] >= 12]
best = worst = None
for d, tin, below, hrs in cand:
    if best is None or tin > best[1] or (tin == best[1] and below < best[2]): best = (d, tin, below)
    if worst is None or tin < worst[1] or (tin == worst[1] and below >= worst[2]): worst = (d, tin, below)
mb = re.search(r"Best day: (\d{4}-\d\d-\d\d) (?:&middot;|·) in range (\d+)%, below (\d+)%", text)
check("best day (the most time in range, days with 12+ hours of readings)", bool(mb) and (mb.group(1), int(mb.group(2)), int(mb.group(3))) == best, f"{mb and mb.groups()} vs {best}")
mw = re.search(r"Hardest day: (\d{4}-\d\d-\d\d) (?:&middot;|·) in range (\d+)%, below (\d+)%", text)
if worst and worst[0] != best[0]:
    check("hardest day (the least time in range)", bool(mw) and (mw.group(1), int(mw.group(2)), int(mw.group(3))) == worst, f"{mw and mw.groups()} vs {worst}")
else:
    check("hardest day: none when it is the best day", mw is None)
def marks_on(date):
    n = 0
    for r in csv.DictReader(open(logdir + "/notes.csv")):
        if r["date"] == date and e0 <= int(r["epoch"]) <= NOW: n += 1
    return n
svgs = re.findall(r"<h3>(Best|Hardest) day: (\d{4}-\d\d-\d\d).*?(<svg.*?</svg>)", s, flags=re.S)
okm = all(sv.count('r="7"') == marks_on(d) and "<polyline" in sv for _, d, sv in svgs)
check("day charts: a line and one marker per note of that day", bool(svgs) and okm, str([(k, d, sv.count('r="7"'), marks_on(d)) for k, d, sv in svgs]))

# --- the change after a meal: mean change from the glucose at the meal, every 15 minutes from -30 to +180
curves = {}
for r in csv.DictReader(open(logdir + "/notes.csv")):
    ep = int(r["epoch"]); txt = r["note"].lower()
    if not (e0 <= ep <= NOW): continue
    word = next((w for w in MEAL_WORDS if w in txt), None)
    if word is None: continue
    near = sorted((abs(x[2] - ep), x[2], x[1]) for x in rowsep if abs(x[2] - ep) <= 600)
    if not near or not [x for x in rowsep if 0 <= x[2] - ep <= 7200]: continue
    at = near[0][2]
    ser = []
    for k in range(15):
        c = [(abs(x[2] - ep - (k - 2) * 900), i, x[1]) for i, x in enumerate(rowsep) if abs(x[2] - ep - (k - 2) * 900) <= 450]
        ser.append(min(c)[2] - at if c else None)
    curves[(word, ep)] = ser
def fdv(v): t = int(v + 0.5) if v >= 0 else int(v - 0.5); return "0" if t == 0 else "%+d" % t
def curve_of(sers):
    out = []
    for k in range(15):
        vals = [x[k] for x in sers if x[k] is not None]
        if len(vals) >= 2: out.append(fdv(sum(vals) / len(vals)))
    return ", ".join(out)
exp_curves = {}
words_seen = {}
for (w, ep), ser in curves.items(): words_seen.setdefault(w, []).append(ser)
for w, sers in words_seen.items():
    if len(sers) >= 2: exp_curves["%s (%d)" % (w, len(sers))] = curve_of(sers)
if len(curves) >= 3: exp_curves["All meals (%d)" % len(curves)] = curve_of(list(curves.values()))
got_curves = {a: b for a, b in re.findall(r"<title>([A-Za-z ]+ \(\d+\)): ([^<]*)</title></polyline>", s)}
check("change after a meal: the mean curve of every meal word and of all meals", got_curves == exp_curves, f"{got_curves} vs {exp_curves}")
check("print stylesheet", "@media print" in s)
sys.exit(1 if bad else 0)
