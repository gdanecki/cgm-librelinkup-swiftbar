#!/usr/bin/env python3
"""Writes the log of the 7 days before NOW (a reading every 5 minutes, local time) with two habits and their notes:
every day 16:00-16:55 the glucose is 200 (a note "pizza" at 15:30 comes first) and every night 03:00-03:55 it is 55 (a note "snack" at 01:30).
Everything else is 120.   usage: gen_habit.py LOGDIR NOW_EPOCH"""
import sys, os, datetime as dt
logdir, now = sys.argv[1], int(sys.argv[2])
os.makedirs(logdir, exist_ok=True)
today = dt.datetime.fromtimestamp(now).replace(hour=0, minute=0, second=0, microsecond=0)
notes = []
for back in range(7, 0, -1):
    d0 = today - dt.timedelta(days=back)
    with open(os.path.join(logdir, d0.strftime("%d-%m-%Y") + ".log"), "w") as f:
        f.write("date,time,value_mg_dl,trend,epoch\n")
        for i in range(288):
            t = d0 + dt.timedelta(minutes=5 * i)
            v = 120
            if t.hour == 16: v = 200
            if t.hour == 3: v = 55
            f.write(f"{t:%Y-%m-%d},{t:%H:%M},{v},3,{int(t.timestamp())}\n")
    for h, m, w in ((1, 30, "snack"), (15, 30, "pizza")):
        t = d0 + dt.timedelta(hours=h, minutes=m)
        notes.append(f"{int(t.timestamp())},{t:%Y-%m-%d},{t:%H:%M},{w}")
with open(os.path.join(logdir, "notes.csv"), "w") as f:
    f.write("epoch,date,time,note\n" + "\n".join(notes) + "\n")
