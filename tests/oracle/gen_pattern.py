#!/usr/bin/env python3
"""Writes a few days of CSV logs (one reading every 5 minutes, ending now) whose values follow a named pattern, for the tests of the
report's analysis section. usage: gen_pattern.py LOGDIR PATTERN [DAYS]
  flat        110 all day            noisy   alternating 60 / 260
  nightshigh  160 from 00:00 to 06:00, 100 otherwise
  lows3       120, with a dip to 55 from 03:00 to 03:30 every day"""
import sys, os, datetime as dt
logdir, pattern = sys.argv[1], sys.argv[2]
days = int(sys.argv[3]) if len(sys.argv) > 3 else 3
now = dt.datetime.now().replace(second=0, microsecond=0)
now -= dt.timedelta(minutes=now.minute % 5)
def value(t, i):
    if pattern == "flat": return 110
    if pattern == "noisy": return 60 if i % 2 else 260
    if pattern == "nightshigh": return 160 if t.hour < 6 else 100
    if pattern == "lows3": return 55 if (t.hour == 3 and t.minute <= 30) else 120
    raise SystemExit("unknown pattern " + pattern)
os.makedirs(logdir, exist_ok=True)
by = {}
for i in range(days * 288 + 1):
    t = now - dt.timedelta(minutes=5 * (days * 288 - i))
    by.setdefault(t.strftime("%d-%m-%Y"), []).append((t, value(t, i)))
for name, rows in by.items():
    with open(os.path.join(logdir, name + ".log"), "w") as f:
        f.write("date,time,value_mg_dl,trend,epoch\n")
        for t, v in rows:
            f.write(f"{t:%Y-%m-%d},{t:%H:%M},{v},3,{int(t.timestamp())}\n")
