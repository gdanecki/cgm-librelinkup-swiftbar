#!/usr/bin/env python3
"""Writes ~34 days of synthetic CSV logs (with gaps, duplicate rows, low episodes and a very high run) and notes.csv for the report
tests and prints nothing. The numbers the plugin must reproduce are computed independently in check_report.py."""
import sys, os, math, random, datetime as dt

logdir = sys.argv[1]
random.seed(5)
now = dt.datetime.now().replace(second=0, microsecond=0)
by = {}
for day in range(0, 34):
    d0 = (now - dt.timedelta(days=day)).replace(hour=0, minute=0)
    shift = 25 if day >= 14 else 0          # the older period is higher, so the comparison has something to show
    for minute in range(0, 1440, random.choice([1, 1, 5, 15])):
        t = d0 + dt.timedelta(minutes=minute)
        if t > now or random.random() < 0.05:
            continue
        if day == 20 and 200 < minute < 900:
            continue                          # a gap of several hours
        hr = t.hour + t.minute / 60
        v = int(120 + shift + 40 * math.sin(hr / 24 * 2 * 3.14159) + random.gauss(0, 16))
        if day in (2, 17, 18) and 100 <= minute <= 150:
            v = int(50 + random.random() * 15)   # low episodes
        if day == 5 and 800 <= minute <= 815:
            v = int(262 + random.random() * 20)  # very high
        by.setdefault(t.strftime("%d-%m-%Y"), []).append((t, max(40, min(380, v))))
os.makedirs(logdir, exist_ok=True)
for name, rows in by.items():
    rows.sort()
    age = (now - rows[0][0]).days
    legacy = age >= 21                  # the oldest files are in the old format without the epoch column (both must work)
    with open(os.path.join(logdir, name + ".log"), "w") as f:
        f.write("date,time,value_mg_dl,trend\n" if legacy else "date,time,value_mg_dl,trend,epoch\n")
        for i, (t, v) in enumerate(rows):
            row = f"{t:%Y-%m-%d},{t:%H:%M},{v},3" + ("" if legacy else f",{int(t.timestamp())}")
            f.write(row + "\n")
            if i % 97 == 0:
                f.write(row + "\n")   # duplicate rows, as an old race could leave

# notes (what --note writes): inside the 14-day window, one with markup characters, one in the previous period and one older
base = int(now.timestamp())
notes = [(base - 20 * 86400 + 20, "too old"), (base - 16 * 86400 + 20, "previous period"),
         (base - 9 * 86400 + 20, "dinner 60 g"), (base - 7 * 86400 + 20, "Lunch at work"),
         (base - 6 * 86400 + 20, "insulin 4u"), (base - 5 * 86400 + 20, "breakfast"),
         (base - 3 * 86400 + 20, "<b>run</b> & rest"), (base - 2 * 86400 + 20, "Dinner"),
         (base - 86400 + 20, "snack 15 g"), (base - 40 * 60 + 20, "just now")]
with open(os.path.join(logdir, "notes.csv"), "w") as f:
    f.write("epoch,date,time,note\n")
    for ep, text in notes:
        f.write(f"{ep},{dt.datetime.fromtimestamp(ep):%Y-%m-%d,%H:%M},{text}\n")
