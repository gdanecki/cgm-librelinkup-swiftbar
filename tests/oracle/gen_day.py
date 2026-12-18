#!/usr/bin/env python3
"""Writes one full day of CSV log (a reading every 5 minutes, 00:00-23:55 local time) with a constant value or a low dip.
usage: gen_day.py LOGDIR YYYY-MM-DD VALUE [dip]   (dip: the value drops to 55 from 03:00 to 03:30)"""
import sys, os, datetime as dt
logdir, day, value = sys.argv[1], sys.argv[2], int(sys.argv[3])
dip = len(sys.argv) > 4 and sys.argv[4] == "dip"
d0 = dt.datetime.strptime(day, "%Y-%m-%d")
os.makedirs(logdir, exist_ok=True)
with open(os.path.join(logdir, d0.strftime("%d-%m-%Y") + ".log"), "w") as f:
    f.write("date,time,value_mg_dl,trend,epoch\n")
    for i in range(288):
        t = d0 + dt.timedelta(minutes=5 * i)
        v = 55 if dip and t.hour == 3 and t.minute <= 30 else value
        f.write(f"{t:%Y-%m-%d},{t:%H:%M},{v},3,{int(t.timestamp())}\n")
