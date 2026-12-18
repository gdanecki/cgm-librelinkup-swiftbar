#!/usr/bin/env python3
"""Writes 34 days of calm, realistic-looking SYNTHETIC glucose logs (meal bumps, a few night lows, the older period a bit
higher) and some notes for the screenshots in docs/images and the sample report in docs/examples. No personal data. usage: demo_logs.py LOGDIR"""
import sys, os, math, random, datetime as dt

logdir = sys.argv[1]
random.seed(42)
now = dt.datetime.now().replace(second=0, microsecond=0)
os.makedirs(logdir, exist_ok=True)
for day in range(0, 34):
    d0 = (now - dt.timedelta(days=day)).replace(hour=0, minute=0)
    level = 112 + (22 if day >= 14 else 0)                       # the older period runs higher
    meals = [(7.5 + random.uniform(-.5, .5), random.uniform(35, 60)), (12.8 + random.uniform(-.7, .7), random.uniform(30, 55)),
             (19.0 + random.uniform(-.8, .8), random.uniform(35, 65))]
    low = None
    if day in (2, 6, 10) or random.random() < (0.22 if day < 14 else 0.08):   # now and then a night low (always on three of the last days)
        low = (random.uniform(2.0, 4.5), random.uniform(60, 75))  # (hour, depth below baseline)
    noise, rows = 0.0, []
    for minute in range(0, 1440):
        t = d0 + dt.timedelta(minutes=minute)
        if t > now or random.random() < 0.02:
            continue
        h = minute / 60
        v = level - 8 * math.cos((h - 4) / 24 * 2 * math.pi)
        for c, a in meals:
            v += a * math.exp(-((h - c) ** 2) / (2 * 0.9 ** 2))
        if low and abs(h - low[0]) < 0.9:
            v -= low[1] * math.exp(-((h - low[0]) ** 2) / (2 * 0.35 ** 2))
        noise = 0.9 * noise + random.gauss(0, 1.4)
        rows.append((t, int(max(45, min(300, v + noise)))))
    with open(os.path.join(logdir, d0.strftime("%d-%m-%Y") + ".log"), "w") as f:
        f.write("date,time,value_mg_dl,trend,epoch\n")
        for t, v in rows:
            f.write(f"{t:%Y-%m-%d},{t:%H:%M},{v},3,{int(t.timestamp())}\n")

# a few notes (meals and a walk), as the Notes menu would write them: they feed the notes table, the "After meals" section and the charts
with open(os.path.join(logdir, "notes.csv"), "w") as f:
    f.write("epoch,date,time,note\n")
    for day in range(11, 0, -1):
        d0 = (now - dt.timedelta(days=day)).replace(hour=0, minute=0)
        for hh, mm, text in ((6, 40, "Breakfast"), (11, 55, "Lunch"), (18, 5, "Dinner")) + (((20, 10, "Walk 30 min"),) if day % 3 == 0 else ()):
            t = d0 + dt.timedelta(hours=hh, minutes=mm)
            f.write(f"{int(t.timestamp())},{t:%Y-%m-%d,%H:%M},{text}\n")
