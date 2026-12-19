#!/usr/bin/env python3
"""Writes the log of the 7 days before NOW (a reading every 5 minutes) with three sensors that were started 6, 4 and 2 days before NOW at 00:00 local
time; the readings of the n-th sensor are 100 * n mg/dL (so 100, 200, 300), and the events file.   usage: gen_sensors.py LOGDIR NOW_EPOCH"""
import sys, os, datetime as dt
logdir, now = sys.argv[1], int(sys.argv[2])
os.makedirs(logdir, exist_ok=True)
today = dt.datetime.fromtimestamp(now).replace(hour=0, minute=0, second=0, microsecond=0)
starts = [today - dt.timedelta(days=6), today - dt.timedelta(days=4), today - dt.timedelta(days=2)]
for back in range(7, 0, -1):
    d0 = today - dt.timedelta(days=back)
    with open(os.path.join(logdir, d0.strftime("%d-%m-%Y") + ".log"), "w") as f:
        f.write("date,time,value_mg_dl,trend,epoch\n")
        for i in range(288):
            t = d0 + dt.timedelta(minutes=5 * i)
            n = sum(1 for s in starts if t >= s)
            if n == 0: continue
            f.write(f"{t:%Y-%m-%d},{t:%H:%M},{100 * n},3,{int(t.timestamp())}\n")
with open(os.path.join(logdir, "events.csv"), "w") as f:
    f.write("epoch,date,time,event\n")
    for s in starts:
        f.write(f"{int(s.timestamp())},{s:%Y-%m-%d},{s:%H:%M},sensor_start\n")
