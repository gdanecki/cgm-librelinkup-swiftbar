#!/usr/bin/env python3
"""Writes the log of the 28 days before NOW (a reading every 5 minutes, local time): 120 mg/dL every day except Saturdays, which are 250.
usage: gen_weekdays.py LOGDIR NOW_EPOCH"""
import sys, os, datetime as dt
logdir, now = sys.argv[1], int(sys.argv[2])
os.makedirs(logdir, exist_ok=True)
today = dt.datetime.fromtimestamp(now).replace(hour=0, minute=0, second=0, microsecond=0)
for back in range(28, 0, -1):
    d0 = today - dt.timedelta(days=back)
    v = 250 if d0.weekday() == 5 else 120
    with open(os.path.join(logdir, d0.strftime("%d-%m-%Y") + ".log"), "w") as f:
        f.write("date,time,value_mg_dl,trend,epoch\n")
        for i in range(288):
            t = d0 + dt.timedelta(minutes=5 * i)
            f.write(f"{t:%Y-%m-%d},{t:%H:%M},{v},3,{int(t.timestamp())}\n")
