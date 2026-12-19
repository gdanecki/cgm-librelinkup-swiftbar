# --- Report ----------------------------------------------------------------------------------------
# `script --report [DAYS]` (started from Tools -> Report) builds a self-contained HTML report from the CSV log
# and opens it in the browser: summary numbers, time in ranges, a daily profile (median and percentile bands for
# every hour of the day), a day-by-day table, the low episodes and the fastest changes. Everything is computed
# locally by one sort + one awk; the HTML is written to $BASE/report/ (mode 600) and nothing is sent anywhere.
html_esc() { local t=$1; t=${t//&/&amp;}; t=${t//</&lt;}; t=${t//>/&gt;}; printf '%s' "$t"; }

# SMOOTH_AWK: awk code shared by the report's charts, put in front of their programs.
SMOOTH_AWK='
# smoothpath(n, first): the curve through the n points (Mx[i], My[i]) as SVG path data: a monotone cubic (Fritsch-Carlson), so the line is
# smooth but never swings above a peak or below a trough of the data. first: "M" starts a new path, "L" continues one (for the band outlines).
function smoothpath(n, first,   i, d1, d2, h, s) {
  for (i = 1; i < n; i++) { dx[i] = Mx[i + 1] - Mx[i]; dy[i] = (My[i + 1] - My[i]) / (dx[i] == 0 ? 1 : dx[i]) }
  for (i = 2; i < n; i++) mk[i] = (dy[i - 1] * dy[i] <= 0) ? 0 : 2 * dy[i - 1] * dy[i] / (dy[i - 1] + dy[i])
  mk[1] = dy[1]; mk[n] = dy[n - 1]
  s = sprintf("%s%.1f,%.1f", first, Mx[1], My[1])
  for (i = 1; i < n; i++) {
    h = dx[i] / 3
    s = s sprintf(" C%.1f,%.1f %.1f,%.1f %.1f,%.1f", Mx[i] + h, My[i] + mk[i] * h, Mx[i + 1] - h, My[i + 1] - mk[i + 1] * h, Mx[i + 1], My[i + 1])
  }
  return s
}
'

# The awk program of the report. Input: log lines sorted by date and time. Output records, one per line:
#   S|n|mean|sd|cv|min|max|%<54|%low|%in|%high|%>250|gmi|coverage|mean-of-hourly-means
#   H|hour|n|p5|p25|p50|p75|p95      (per hour of the day with at least 3 readings)
#   D|date|n|mean|min|max|%in|%below (per day)       E|start|minutes|lowest   (low episode)
#   R|rise|when|fall|when            G|<svg element>  (the daily-profile chart)
#   N|part|n|mean|sd|cv|%in|%below|%above|%narrow   (part 1 = night, NIGHT_START to NIGHT_END, 2 = the rest of the day,
#                                     3 = Monday-Friday, 4 = Saturday and Sunday)
#   S and P end with |%narrow|GRI (GRI: the glycemia risk index, 0-100, with the consensus limits 54 / 70 / 180 / 250 mg/dL)
#   T|i|at|highest|lowest|minutes-to-highest|after-2h   (for the i-th note given in the environment variable CGM_NOTES,
#                                     one epoch per line: the reading nearest to it within 10 minutes, the extremes of the next
#                                     2 hours with the minutes until the highest, and the reading 2 hours after the note)
REPORT_AWK='
BEGIN { nn = split(ENVIRON["CGM_NOTES"], nep, "\n"); for (i = 1; i <= nn; i++) nep[i] += 0; ns = 1
  nsn = split(ENVIRON["CGM_SENSORS"], sen, "\n"); for (i = 1; i <= nsn; i++) sen[i] += 0; snp = 0     # sensor start epochs, ascending
  split("#a0151b #e5322d #8fd19e #4fb76a #2e9b4a #f0a020 #c76a00", hcol, " ")
  nwd = split(wdnames, wdn, "|")                                   # Mon|Tue|... (the rows of the weekday heat map)
  hr3 = (hi - lo) / 3
  hlab[1] = "<" fv(54); hlab[2] = "<" fv(lo); hlab[3] = fv(lo) "-" fv(lo + hr3); hlab[4] = fv(lo + hr3) "-" fv(lo + 2 * hr3)
  hlab[5] = fv(lo + 2 * hr3) "-" fv(hi); hlab[6] = ">" fv(hi); hlab[7] = ">" fv(250) }
function dn(y, m, d,   era, yoe, doy) {
  if (m <= 2) y--
  era = int(y / 400); yoe = y - era * 400
  doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
  return era * 146097 + yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
}
function fv(v) { return mmol ? sprintf("%.1f", v / 18.0182) : sprintf("%d", v + 0.5) }
function pct(h, p,   tot, target, cum, v) {          # nearest-rank percentile from the hour-of-day histogram
  tot = hn[h]; target = int(p * tot / 100 + 0.999999); if (target < 1) target = 1
  cum = 0
  for (v = 0; v <= 600; v++) { cum += hist[h, v]; if (cum >= target) return v }
  return 600
}
function yy(v) { if (v < 40) v = 40; if (v > 300) v = 300; return top + ph * (300 - v) / 260 }
function xx(h) { return left + pw * (h + 0.5) / 24 }
function heatcolor(v) {
  if (v < 54) return hcol[1]; if (v < lo) return hcol[2]
  r3 = (hi - lo) / 3
  if (v < lo + r3) return hcol[3]; if (v < lo + 2 * r3) return hcol[4]; if (v <= hi) return hcol[5]
  if (v <= 250) return hcol[6]
  return hcol[7]
}
function closeep() { epm[epn] = eplast - epstart + 1; inep = 0 }
$1 == "date" { next }
{ key = $1 " " $2; ep = ($5 ~ /^[0-9]+$/ && length($5) >= 9) ? $5 + 0 : 0         # epoch when the row has one
  id = (ep ? "e" ep : "k" key); if (id == lastkey) next; lastkey = id           # input is sorted: drop duplicate rows
  if (thend > 0 && (ep ? ep >= thend : key >= thrend)) next                      # after the period (a range of dates, a month)
  if (ep ? ep < thre : key < thr) {                                 # the previous period of the same length
    if (ep ? ep < thre2 : key < thr2) next
    if (pend > 0 && (ep ? ep >= pend : key >= pendkey)) next                  # the previous period may end before this one starts (two periods compared)
    v = $3 + 0; if (v <= 0) next
    split($1, D, "-"); split($2, T, ":")
    day = dn(D[1] + 0, D[2] + 0, D[3] + 0); tm = day * 1440 + T[1] * 60 + T[2]; h = day * 24 + T[1]
    pn++; psum += v; psq += v * v
    if (v < 54) pvl++; else if (v < lo) plw++; else if (v <= hi) pir++; else if (v <= 250) phg++; else pvh++
    if (v >= narlo && v <= narhi) pnar++
    if (v < 54) pg1++; else if (v < 70) pg2++; else if (v > 250) pg5++; else if (v > 180) pg4++
    phs[h] += v; phc[h]++
    if (v < lo) {
      if (pin && tm - pla > 20) { pepm += pla - pst + 1; pin = 0 }
      if (!pin) { pepn++; pst = tm; pin = 1 }
      pla = tm
    } else if (pin) { pepm += pla - pst + 1; pin = 0 }
    next
  }
  v = $3 + 0; if (v <= 0) next
  split($1, D, "-"); split($2, T, ":")
  day = dn(D[1] + 0, D[2] + 0, D[3] + 0); hh = T[1] + 0; tm = day * 1440 + hh * 60 + T[2]; h = day * 24 + hh
  n++; sum += v; sumsq += v * v; if (min == "" || v < min) min = v; if (v > max) max = v
  if (v < 54) vl++; else if (v < lo) lw++; else if (v <= hi) ir++; else if (v <= 250) hg++; else vh++
  hs[h] += v; hc[h]++
  vv = (v > 600 ? 600 : v); hist[hh, vv]++; hn[hh]++
  if (v >= narlo && v <= narhi) nar++
  if (v < 54) g1++; else if (v < 70) g2++; else if (v > 250) g5++; else if (v > 180) g4++
  dow = (day + 3) % 7                                               # 0 = Sunday
  dwn[dow]++; if (v >= lo && v <= hi) dwi[dow]++; if (!($1 in dwseen)) { dwseen[$1] = 1; dwd[dow]++ }      # time in range by day of the week
  pt = ((nstart < nend ? (hh >= nstart && hh < nend) : (hh >= nstart || hh < nend)) ? 1 : 2)
  for (q = 0; q < 2; q++) {                                         # night / day, then weekdays / weekend
    if (q == 1) pt = (dow == 0 || dow == 6 ? 4 : 3)
    xn[pt]++; xs[pt] += v; xq[pt] += v * v; if (v >= narlo && v <= narhi) xr[pt]++
    if (v < lo) xl[pt]++; else if (v <= hi) xi[pt]++; else xh[pt]++
  }
  if (gtm != "" && tm - gtm > 30) { gapn++; gst[gapn] = gw; glen[gapn] = tm - gtm; gaptot += tm - gtm }   # data quality: gaps in the readings
  gtm = tm; gw = $1 " " $2
  mqb = int(tm / 15); if (mqb != mqlast) { mql[++nmq] = mqb; mqlast = mqb }; mqs[mqb] += v; mqc[mqb]++        # 15-minute means: MAGE and MODD
  wid = day - ((dow + 6) % 7)                                        # weeks, Monday to Sunday
  if (!(wid in wkn)) { wkl[++nwk] = wid; wkfirst[wid] = $1 }
  wkn[wid]++; wksum[wid] += v; wksq[wid] += v * v
  if (v < lo) wklo[wid]++; else if (v <= hi) wkin[wid]++; else wkhi[wid]++
  if (!($1 in wkseen)) { wkseen[$1] = 1; wkd[wid]++ }
  mhk = $1 SUBSEP hh; mhs[mhk] += v; mhc[mhk]++; wks[dow, hh] += v; wkc[dow, hh]++     # heat maps: date x hour, weekday x hour
  hb[hh, (v < 54 ? 0 : (v < lo ? 1 : (v <= hi ? 2 : (v <= 250 ? 3 : 4))))]++                  # time in ranges by hour of the day
  if (!(mhk in dhseen)) { dhseen[mhk] = 1; dhrs[$1]++ }                                       # hours of the day with any reading, per date
  if (ep && nsn > 0) {                                              # sensor by sensor: the sensor that was active at this reading
    while (snp < nsn && sen[snp + 1] <= ep) snp++
    if (snp >= 1) {
      szn[snp]++; szs[snp] += v; szq[snp] += v * v; if (v >= lo && v <= hi) szi[snp]++; else if (v < lo) szl[snp]++
      if (ep < sen[snp] + 86400) { szfn[snp]++; szfs[snp] += v; fbn = int((ep - sen[snp]) / 1800); fbs[snp, fbn] += v; fbc[snp, fbn]++; fbt[snp]++ }     # its first 24 hours, in bins of 30 minutes
    }
  }
  if (ep) {                                                         # notes: the readings around each of them
    while (ns <= nn && nep[ns] + 11400 < ep) ns++
    for (i = ns; i <= nn && nep[i] - 2250 <= ep; i++) {
      for (k = 0; k <= 14; k++) {                                   # the curve around the note: every 15 minutes from -30 to +180
        e3 = ep - nep[i] - (k - 2) * 900; if (e3 < 0) e3 = -e3
        if (e3 <= 450 && (!((i, k) in nc) || e3 < ncd[i, k])) { nc[i, k] = v; ncd[i, k] = e3 }
      }
      if (ep < nep[i] - 600) continue
      d = ep - nep[i]; ad = (d < 0 ? -d : d)
      if (ad <= 600 && (!(i in nat) || ad < nad[i])) { nat[i] = v; nad[i] = ad }
      if (d >= 0 && d <= 7200) {
        if (!(i in nhi) || v > nhi[i]) { nhi[i] = v; nht[i] = int(d / 60 + 0.5) }
        if (!(i in nlo) || v < nlo[i]) nlo[i] = v
      }
      e2 = ep - nep[i] - 7200; if (e2 < 0) e2 = -e2
      if (e2 <= 600 && (!(i in n2) || e2 < n2d[i])) { n2[i] = v; n2d[i] = e2 }
    }
  }
  if (!($1 in dseen)) { dseen[$1] = 1; dord[++nd] = $1 }
  dsum[$1] += v; dcnt[$1]++; if (dmin[$1] == "" || v < dmin[$1]) dmin[$1] = v; if (v > dmax[$1]) dmax[$1] = v
  if (v < lo) dlow[$1]++; else if (v <= hi) dir[$1]++
  if (v < lo) {
    if (inep && tm - eplast > 20) closeep()
    if (!inep) {
      epn++; epstart = tm; epwhen[epn] = $1 " " $2; eplo[epn] = v; inep = 1; epse[epn] = ep; epf[epn] = ""
      for (q2 = np; q2 >= 1; q2--) if (Ptm[q2] <= tm - 30) { if (tm - Ptm[q2] <= 40) epf[epn] = Pv[q2] - v; break }   # the fall in the 30 minutes before
    }
    eplast = tm; if (v < eplo[epn]) eplo[epn] = v
  } else if (inep) closeep()
  np++; Ptm[np] = tm; Pv[np] = v; Pw[np] = $1 " " $2
  while (j + 1 < np && Ptm[j + 1] <= tm - 15) j++
  if (j >= 1 && tm - Ptm[j] <= 20 && Ptm[j] <= tm - 15) {
    d = v - Pv[j]
    if (d > rise) { rise = d; risew = Pw[np] }
    if (d < fall) { fall = d; fallw = Pw[np] }
    rt = d / (tm - Ptm[j]); rcn++                                   # rate of change over the ~15 minutes: falling fast / falling / steady / rising / rising fast
    rcb[(rt < -2 ? 0 : (rt < -1 ? 1 : (rt <= 1 ? 2 : (rt <= 2 ? 3 : 4))))]++
  }
}
END {
  if (pin) pepm += pla - pst + 1
  if (pn > 0) {                                                   # P|n|mean|sd|cv|%<54|%low|%in|%high|%>250|gmi|coverage|episodes|minutes
    pmean = psum / pn; pv = psq / pn - pmean * pmean; if (pv < 0) pv = 0; psd = sqrt(pv)
    for (k in phc) { ptot += phs[k] / phc[k]; pnh++ }
    pgm = ptot / pnh; pcov = 100 * pnh / phrs; if (pcov > 100) pcov = 100
    pgri = (3 * pg1 + 2.4 * pg2 + 1.6 * pg5 + 0.8 * pg4) * 100 / pn; if (pgri > 100) pgri = 100
    printf "P|%d|%.9f|%.9f|%d|%d|%d|%d|%d|%d|%.1f|%d|%d|%d|%d|%.1f\n", pn, pmean, psd, (pmean > 0 ? 100 * psd / pmean + 0.5 : 0), \
           pvl * 100 / pn + 0.5, plw * 100 / pn + 0.5, pir * 100 / pn + 0.5, phg * 100 / pn + 0.5, pvh * 100 / pn + 0.5, \
           3.31 + 0.02392 * pgm, pcov + 0.5, pepn + 0, pepm + 0, pnar * 100 / pn + 0.5, pgri
  }
  if (n < 1) exit
  if (inep) closeep()
  mean = sum / n; var = sumsq / n - mean * mean; if (var < 0) var = 0; sd = sqrt(var)
  for (k in hc) { tot += hs[k] / hc[k]; nh++ }
  gm = tot / nh; cov = 100 * nh / hrs; if (cov > 100) cov = 100
  gri = (3 * g1 + 2.4 * g2 + 1.6 * g5 + 0.8 * g4) * 100 / n; if (gri > 100) gri = 100
  printf "S|%d|%.9f|%.9f|%d|%d|%d|%d|%d|%d|%d|%d|%.1f|%d|%.1f|%d|%.1f\n", n, mean, sd, (mean > 0 ? 100 * sd / mean + 0.5 : 0), min, max, \
         vl * 100 / n + 0.5, lw * 100 / n + 0.5, ir * 100 / n + 0.5, hg * 100 / n + 0.5, vh * 100 / n + 0.5, \
         3.31 + 0.02392 * gm, cov + 0.5, gm, nar * 100 / n + 0.5, gri
  for (hh = 0; hh < 24; hh++) if (hn[hh] >= 3) {
    P5[hh] = pct(hh, 5); P25[hh] = pct(hh, 25); P50[hh] = pct(hh, 50); P75[hh] = pct(hh, 75); P95[hh] = pct(hh, 95)
    printf "H|%d|%d|%d|%d|%d|%d|%d\n", hh, hn[hh], P5[hh], P25[hh], P50[hh], P75[hh], P95[hh]
  }
  for (i = 1; i <= nd; i++) { k = dord[i]
    printf "D|%s|%d|%.9f|%d|%d|%d|%d|%d\n", k, dcnt[k], dsum[k] / dcnt[k], dmin[k], dmax[k], dir[k] * 100 / dcnt[k] + 0.5, dlow[k] * 100 / dcnt[k] + 0.5, dhrs[k] }
  for (i = 1; i <= epn; i++) printf "E|%s|%d|%d|%s|%s\n", epwhen[i], epm[i], eplo[i], epf[i], epse[i] + 0
  # time in ranges against the consensus targets (fixed limits 54 / 70 / 180 / 250), how fast the glucose changes, the excursions
  printf "TG|%.1f|%.1f|%.1f|%.1f|%.1f\n", 100 - (g1 + g2 + g4 + g5) * 100 / n, (g1 + g2) * 100 / n, g1 * 100 / n, (g4 + g5) * 100 / n, g5 * 100 / n
  if (rcn > 0) printf "RC|%d|%.1f|%.1f|%.1f|%.1f|%.1f\n", rcn, rcb[0] * 100 / rcn, rcb[1] * 100 / rcn, rcb[2] * 100 / rcn, rcb[3] * 100 / rcn, rcb[4] * 100 / rcn
  # MAGE: the mean of the swings (peak to nadir) that exceed the SD of the 15-minute means, found with a zigzag filter; MODD: the mean
  # absolute difference between the 15-minute means of consecutive days (the same time of day)
  qsum = 0; qsq = 0
  for (i = 1; i <= nmq; i++) { b = mql[i]; qm[i] = mqs[b] / mqc[b]; qsum += qm[i]; qsq += qm[i] * qm[i] }
  if (nmq >= 4) {
    qmean = qsum / nmq; qsd = qsq / nmq - qmean * qmean; if (qsd < 0) qsd = 0; qsd = sqrt(qsd)
    stt = 0; nex = 0; exsum = 0; prevtp = ""; hiv = loval = qm[1]
    for (i = 1; i <= nmq; i++) {
      x = qm[i]
      if (stt == 0) { if (x > hiv) hiv = x; if (x < loval) loval = x
        if (x >= loval + qsd && qsd > 0) { stt = 1; tp = loval; hiv = x }
        else if (x <= hiv - qsd && qsd > 0) { stt = -1; tp = hiv; loval = x }
        else continue
        prevtp = tp }
      else if (stt == 1) { if (x > hiv) hiv = x; else if (x <= hiv - qsd) { stt = -1; nex++; exsum += hiv - prevtp; prevtp = hiv; loval = x } }
      else { if (x < loval) loval = x; else if (x >= loval + qsd) { stt = 1; nex++; exsum += prevtp - loval; prevtp = loval; hiv = x } }
    }
    mdsum = 0; mdn = 0
    for (i = 1; i <= nmq; i++) if (mqc[mql[i] - 96] > 0) { dd = qm[i] - mqs[mql[i] - 96] / mqc[mql[i] - 96]; mdsum += (dd < 0 ? -dd : dd); mdn++ }
    printf "V|%.9f|%d|%.9f|%d\n", (nex > 0 ? exsum / nex : -1), nex, (mdn > 0 ? mdsum / mdn : -1), mdn
  }
  # --- the first 24 hours of the sensors side by side (sensors that started inside the period, with enough readings; the latest six)
  nfc = 0
  nlab = split(ENVIRON["CGM_SENSOR_LABELS"], slab, "\n")
  for (i = nsn; i >= 1 && nfc < 6; i--) if (sen[i] >= thre && fbt[i] >= 12) fsel[++nfc] = i
  printf "SCN|%d\n", nfc
  if (nfc >= 2) {
    fl = 46; ft = 8; fpw = 720 - fl - 12; fph = 190; fy0 = 40; fy1 = 300
    split("#0b6fa4 #c76a00 #2e9b4a #8e44ad #16a085 #d35400", fpal, " ")
    printf "SC|<rect x=\"%d\" y=\"%d\" width=\"%d\" height=\"%d\" fill=\"#fafafa\"/>\n", fl, ft, fpw, fph
    yl = ft + fph * (fy1 - (lo < fy0 ? fy0 : lo)) / (fy1 - fy0); yh = ft + fph * (fy1 - (hi > fy1 ? fy1 : hi)) / (fy1 - fy0)
    printf "SC|<rect x=\"%d\" y=\"%.1f\" width=\"%d\" height=\"%.1f\" fill=\"#dff3e1\"/>\n", fl, yh, fpw, yl - yh
    for (g = 0; g <= 24; g += 4) {
      gx = fl + fpw * g / 24
      printf "SC|<line x1=\"%.1f\" y1=\"%d\" x2=\"%.1f\" y2=\"%d\" stroke=\"#ddd\"/>\n", gx, ft, gx, ft + fph
      printf "SC|<text x=\"%.1f\" y=\"%d\" font-size=\"11\" text-anchor=\"middle\" fill=\"#666\">%d h</text>\n", gx, ft + fph + 15, g
    }
    for (g = 50; g <= 300; g += 50) {
      gy = ft + fph * (fy1 - g) / (fy1 - fy0)
      printf "SC|<line x1=\"%d\" y1=\"%.1f\" x2=\"%d\" y2=\"%.1f\" stroke=\"#ddd\"/>\n", fl, gy, fl + fpw, gy
      printf "SC|<text x=\"%d\" y=\"%.1f\" font-size=\"11\" text-anchor=\"end\" fill=\"#666\">%s</text>\n", fl - 5, gy + 4, fv(g)
    }
    for (k = 1; k <= nfc; k++) {
      si = fsel[k]; np = 0
      for (b = 0; b < 48; b++) if (fbc[si, b] > 0) {
        m = fbs[si, b] / fbc[si, b]; if (m < fy0) m = fy0; if (m > fy1) m = fy1
        np++; Mx[np] = fl + fpw * (b + 0.5) / 48; My[np] = ft + fph * (fy1 - m) / (fy1 - fy0)
      }
      if (np >= 2) printf "SC|<path d=\"%s\" fill=\"none\" stroke=\"%s\" stroke-width=\"2\"><title>%s</title></path>\n", smoothpath(np, "M"), fpal[k], slab[si]
      lx = fl + (k - 1) * 110
      printf "SC|<line x1=\"%d\" y1=\"%d\" x2=\"%d\" y2=\"%d\" stroke=\"%s\" stroke-width=\"2\"/>\n", lx, ft + fph + 30, lx + 18, ft + fph + 30, fpal[k]
      printf "SC|<text x=\"%d\" y=\"%d\" font-size=\"11\" fill=\"#444\">%s</text>\n", lx + 22, ft + fph + 34, slab[si]
    }
  }
  for (i = 1; i <= nsn; i++) if (szn[i] > 0) {
    sm = szs[i] / szn[i]; sv = szq[i] / szn[i] - sm * sm; if (sv < 0) sv = 0; sdd = sqrt(sv)
    printf "Z|%d|%d|%d|%.9f|%d|%d|%d|%d|%s\n", i, sen[i], szn[i], sm, (sm > 0 ? 100 * sdd / sm + 0.5 : 0), szi[i] * 100 / szn[i] + 0.5, szl[i] * 100 / szn[i] + 0.5, szfn[i] + 0, (szfn[i] > 0 ? sprintf("%.9f", szfs[i] / szfn[i]) : "")
  }
  for (i = 1; i <= nwk; i++) { w = wkl[i]; wm = wksum[w] / wkn[w]; wv = wksq[w] / wkn[w] - wm * wm; if (wv < 0) wv = 0
    printf "K|%s|%d|%d|%.9f|%d|%d|%d|%d\n", wkfirst[w], wkd[w], wkn[w], wm, wkin[w] * 100 / wkn[w] + 0.5, wklo[w] * 100 / wkn[w] + 0.5, wkhi[w] * 100 / wkn[w] + 0.5, (wm > 0 ? 100 * sqrt(wv) / wm + 0.5 : 0) }
  for (w = 0; w <= 6; w++) if (dwn[w] > 0) printf "WD|%d|%d|%d|%d\n", w, dwd[w], dwn[w], dwi[w]
  printf "YS|%d|%d\n", gapn + 0, gaptot + 0
  for (t5 = 1; t5 <= 5 && t5 <= gapn; t5++) {                              # the five longest gaps
    bi = 0; for (i = 1; i <= gapn; i++) if (!(i in gused) && (bi == 0 || glen[i] > glen[bi])) bi = i
    gused[bi] = 1; printf "Y|%s|%d\n", gst[bi], glen[bi]
  }
  for (pt = 1; pt <= 4; pt++) if (xn[pt] > 0) {
    xm = xs[pt] / xn[pt]; xv = xq[pt] / xn[pt] - xm * xm; if (xv < 0) xv = 0; xd = sqrt(xv)
    printf "N|%d|%d|%.9f|%.9f|%d|%d|%d|%d|%d\n", pt, xn[pt], xm, xd, (xm > 0 ? 100 * xd / xm + 0.5 : 0), \
           xi[pt] * 100 / xn[pt] + 0.5, xl[pt] * 100 / xn[pt] + 0.5, xh[pt] * 100 / xn[pt] + 0.5, xr[pt] * 100 / xn[pt] + 0.5
  }
  for (i = 1; i <= nn; i++) {
    printf "T|%d|%s|%s|%s|%s|%s", i, (i in nat ? nat[i] : ""), (i in nhi ? nhi[i] : ""), (i in nlo ? nlo[i] : ""), (i in nht ? nht[i] : ""), (i in n2 ? n2[i] : "")
    for (k = 0; k <= 14; k++) printf "|%s", ((i, k) in nc ? nc[i, k] : "")
    printf "\n"
  }
  # --- patterns: the hour of the day at which the hourly mean of a date was above the high limit (PH) or below the low one (PL) on most dates
  if (nd >= 5) {
    for (hh = 0; hh < 24; hh++) {
      pn = 0; pk = 0; pq = 0
      for (i = 1; i <= nd; i++) { k = dord[i] SUBSEP hh
        if (mhc[k] >= 3) { pn++; m = mhs[k] / mhc[k]; if (m > hi) pk++; if (m < lo) pq++ } }
      if (pn >= 5) {
        if (pk > phk[0] || (pk == phk[0] && pk > 0 && pk * pn > phk[0] * phn[0])) { phk[0] = pk; phn[0] = pn; phh[0] = hh }
        if (pq > plk[0] || (pq == plk[0] && pq > 0 && pq * pn > plk[0] * pln[0])) { plk[0] = pq; pln[0] = pn; plh[0] = hh }
      }
    }
    if (phk[0] > 0) printf "PH|%d|%d|%d\n", phh[0], phn[0], phk[0]
    if (plk[0] > 0) printf "PL|%d|%d|%d\n", plh[0], pln[0], plk[0]
  }
  # --- heat map (SVG): every date x hour for a period of up to 31 days, otherwise weekday x hour; time in ranges by hour
  Wd = 720; hl = 62; hcw = (Wd - hl - 8) / 24; hch = 14; htop = 16
  nrow = (days <= 31 ? nd : 7)
  printf "HM|%d\n", htop + nrow * hch + 34
  for (hh = 0; hh <= 21; hh += 3) printf "HM|<text x=\"%.1f\" y=\"11\" font-size=\"10\" fill=\"#666\">%02d</text>\n", hl + hh * hcw, hh
  # Sharp cells, drawn without gaps. The numbers of every hour are in tooltips of transparent cells drawn on top.
  for (r = 1; r <= nrow; r++) {
    if (days <= 31) rk = dord[r]; else rk = (r % 7)                    # Monday .. Sunday = weekday 1 .. 6, 0
    for (hh = 0; hh < 24; hh++) {
      if (days <= 31) { c = mhc[rk, hh]; s = mhs[rk, hh] } else { c = wkc[rk, hh]; s = wks[rk, hh] }
      printf "HM|<rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" fill=\"%s\"/>\n", hl + hh * hcw, htop + (r - 1) * hch, hcw, hch, (c > 0 ? heatcolor(s / c) : "#eee")
    }
  }
  for (r = 1; r <= nrow; r++) {
    if (days <= 31) { rk = dord[r]; lab = substr(rk, 9, 2) "-" substr(rk, 6, 2) }
    else { rk = (r % 7); lab = wdn[r] }
    printf "HM|<text x=\"%d\" y=\"%.1f\" font-size=\"10\" text-anchor=\"end\" fill=\"#666\">%s</text>\n", hl - 4, htop + (r - 1) * hch + 11, lab
    for (hh = 0; hh < 24; hh++) {
      if (days <= 31) { c = mhc[rk, hh]; s = mhs[rk, hh]; tl = rk " " sprintf("%02d", hh) ":00" }
      else { c = wkc[rk, hh]; s = wks[rk, hh]; tl = lab " " sprintf("%02d", hh) ":00" }
      if (c > 0) printf "HM|<rect x=\"%.1f\" y=\"%d\" width=\"%.1f\" height=\"%d\" fill=\"#000\" fill-opacity=\"0\"><title>%s: %s %s, %d</title></rect>\n", hl + hh * hcw, htop + (r - 1) * hch, hcw, hch, tl, fv(s / c), unit, c
    }
  }
  lx = hl; ly = htop + nrow * hch + 8
  for (b = 1; b <= 7; b++) {
    printf "HM|<rect x=\"%d\" y=\"%d\" width=\"14\" height=\"10\" fill=\"%s\"/>\n", lx, ly, hcol[b]
    printf "HM|<text x=\"%d\" y=\"%d\" font-size=\"10\" fill=\"#444\">%s</text>\n", lx + 18, ly + 9, hlab[b]
    lx += 88
  }
  qh = 130; qt = 8; ql = 40; qbw = (720 - ql - 8) / 24
  for (g = 0; g <= 100; g += 25) {
    printf "HQ|<line x1=\"%d\" y1=\"%.1f\" x2=\"%d\" y2=\"%.1f\" stroke=\"#ddd\"/>\n", ql, qt + qh * (100 - g) / 100, 712, qt + qh * (100 - g) / 100
    printf "HQ|<text x=\"%d\" y=\"%.1f\" font-size=\"10\" text-anchor=\"end\" fill=\"#666\">%d%%</text>\n", ql - 4, qt + qh * (100 - g) / 100 + 3, g
  }
  # The time in ranges by hour as a smooth stacked area: for every run of hours the five boundaries between the ranges are smooth curves through the
  # hourly shares (the ends of a run repeat its first and last hour), so the colours melt into each other along the day, and a small blur softens the
  # boundaries between the colours. The boundaries that sit at 0% or at 100% run a few pixels beyond them and are clipped, so the blur does not fade
  # the bottom and top edges (and a range with no readings in that hour stays a line of no thickness).
  split("#a0151b #e5322d #2e9b4a #f0a020 #c76a00", qcol, " ")          # bottom to top: very low, low, in range, high, very high
  printf "HQ|<defs><clipPath id=\"hqclip\"><rect x=\"%d\" y=\"%d\" width=\"%d\" height=\"%d\"/></clipPath><filter id=\"hqsoft\" x=\"-2%%\" y=\"-10%%\" width=\"104%%\" height=\"120%%\"><feGaussianBlur stdDeviation=\"1.3\"/></filter></defs>\n", ql, qt, 712 - ql, qh
  printf "HQ|<g clip-path=\"url(#hqclip)\"><g filter=\"url(#hqsoft)\">\n"
  hh = 0
  while (hh < 24) {
    if (hn[hh] <= 0) { hh++; continue }
    s0 = hh; while (hh < 24 && hn[hh] > 0) hh++
    e0 = hh - 1; nkn = 0
    for (qk = s0 - 1; qk <= e0 + 1; qk++) {
      qh2 = (qk < s0 ? s0 : (qk > e0 ? e0 : qk)); nkn++
      KX[nkn] = (qk < s0 ? ql + s0 * qbw : (qk > e0 ? ql + (e0 + 1) * qbw : ql + qk * qbw + qbw / 2))
      qcum = 0
      for (qi = 0; qi <= 5; qi++) {
        if (qi > 0) qcum += hb[qh2, qi - 1] * 100 / hn[qh2]
        KC[nkn, qi] = qcum
        KY[nkn, qi] = qt + qh * (100 - qcum) / 100 + (qcum < 0.001 ? 8 : (qcum > 99.999 ? -8 : 0))
      }
    }
    for (qi = 0; qi < 5; qi++) {                                           # one area per range, between two boundaries
      thick = 0; for (qk = 1; qk <= nkn; qk++) thick += KC[qk, qi + 1] - KC[qk, qi]
      if (thick < 0.05) continue
      for (qk = 1; qk <= nkn; qk++) { Mx[qk] = KX[qk]; My[qk] = KY[qk, qi + 1] }
      pts = smoothpath(nkn, "M")
      for (qk = 1; qk <= nkn; qk++) { Mx[qk] = KX[nkn + 1 - qk]; My[qk] = KY[nkn + 1 - qk, qi] }
      printf "HQ|<path d=\"%s %s Z\" fill=\"%s\"/>\n", pts, smoothpath(nkn, "L"), qcol[qi + 1]
    }
  }
  printf "HQ|</g></g>\n"
  for (hh = 0; hh < 24; hh++) if (hn[hh] > 0)
    printf "HQ|<rect x=\"%.1f\" y=\"%d\" width=\"%.1f\" height=\"%d\" fill=\"#000\" fill-opacity=\"0\"><title>%02d:00: %d%% %s, %d%% %s, %d%% %s (%d)</title></rect>\n", ql + hh * qbw, qt, qbw - 1, qh, hh, \
           (hb[hh, 0] + hb[hh, 1]) * 100 / hn[hh] + 0.5, tbelow, hb[hh, 2] * 100 / hn[hh] + 0.5, tin, (hb[hh, 3] + hb[hh, 4]) * 100 / hn[hh] + 0.5, tabove, hn[hh]
  for (hh = 0; hh <= 21; hh += 3) printf "HQ|<text x=\"%.1f\" y=\"%d\" font-size=\"10\" text-anchor=\"middle\" fill=\"#666\">%02d:00</text>\n", ql + hh * qbw + qbw / 2, qt + qh + 14, hh
  printf "R|%d|%s|%d|%s\n", rise, risew, fall, fallw
  # --- daily-profile chart (SVG), y axis fixed to 40-300 mg/dL
  W = 720; Hh = 300; left = 46; top = 10; pw = W - left - 12; ph = Hh - top - 30
  printf "G|<rect x=\"%d\" y=\"%d\" width=\"%d\" height=\"%d\" fill=\"#fafafa\"/>\n", left, top, pw, ph
  printf "G|<rect x=\"%d\" y=\"%.1f\" width=\"%d\" height=\"%.1f\" fill=\"#dff3e1\"/>\n", left, yy(hi), pw, yy(lo) - yy(hi)
  for (g = 50; g <= 300; g += 50) {
    printf "G|<line x1=\"%d\" y1=\"%.1f\" x2=\"%d\" y2=\"%.1f\" stroke=\"#ddd\"/>\n", left, yy(g), left + pw, yy(g)
    printf "G|<text x=\"%d\" y=\"%.1f\" font-size=\"11\" text-anchor=\"end\" fill=\"#666\">%s</text>\n", left - 5, yy(g) + 4, fv(g)
  }
  for (hh = 0; hh <= 21; hh += 3)
    printf "G|<text x=\"%.1f\" y=\"%d\" font-size=\"11\" text-anchor=\"middle\" fill=\"#666\">%02d:00</text>\n", xx(hh), Hh - 10, hh
  # The shading is a stack of 18 nested bands, from the 5-95% range in to the 47.5-52.5% one, every layer faintly transparent: where more of the
  # readings lie the layers add up, so the colour fades smoothly from the median outwards. Every band is a smooth curve through its hourly values.
  for (layer = 0; layer < 18; layer++) {
    lp = 5 + layer * 2.5
    for (hh = 0; hh < 24; hh++) if (hn[hh] >= 3) { LOW[hh] = pct(hh, lp); UP[hh] = pct(hh, 100 - lp) }
    hh = 0
    while (hh < 24) {
      if (hn[hh] < 3) { hh++; continue }
      s0 = hh; while (hh < 24 && hn[hh] >= 3) hh++
      e0 = hh - 1; if (e0 == s0) continue
      nm = 0; for (k = s0; k <= e0; k++) { nm++; Mx[nm] = xx(k); My[nm] = yy(UP[k]) }
      pts = smoothpath(nm, "M")                                              # along the upper edge, then back along the lower one
      nm = 0; for (k = e0; k >= s0; k--) { nm++; Mx[nm] = xx(k); My[nm] = yy(LOW[k]) }
      pts = pts " " smoothpath(nm, "L") " Z"
      printf "G|<path d=\"%s\" fill=\"#7fa9e6\" fill-opacity=\"0.12\"/>\n", pts
    }
  }
  # the numbers of every hour as a tooltip
  for (hh = 0; hh < 24; hh++) if (hn[hh] >= 3)
    printf "G|<rect x=\"%.1f\" y=\"%d\" width=\"%.1f\" height=\"%d\" fill=\"#000\" fill-opacity=\"0\"><title>%02d:00: %s %s, 25-75%%: %s-%s, 5-95%%: %s-%s (%d %s)</title></rect>\n", xx(hh) - pw / 48, top, pw / 24, ph, hh, tipmedian, fv(P50[hh]), fv(P25[hh]), fv(P75[hh]), fv(P5[hh]), fv(P95[hh]), hn[hh], tipreadings
  hh = 0
  while (hh < 24) {
    if (hn[hh] < 3) { hh++; continue }
    s0 = hh; while (hh < 24 && hn[hh] >= 3) hh++
    e0 = hh - 1
    nm = 0; for (k = s0; k <= e0; k++) { nm++; Mx[nm] = xx(k); My[nm] = yy(P50[k]) }
    if (e0 == s0) printf "G|<circle cx=\"%.1f\" cy=\"%.1f\" r=\"2.5\" fill=\"#1b4f9c\"/>\n", xx(s0), yy(P50[s0])
    else printf "G|<path d=\"%s\" fill=\"none\" stroke=\"#1b4f9c\" stroke-width=\"2\" stroke-linecap=\"round\"/>\n", smoothpath(nm, "M")
  }
}'

# WEEK_AWK: the weekly trend of the report (SVG elements, prefixed WK|): one stacked bar per week (Monday to Sunday) with the share of
# time below, in and above the range. Input: the K records "K|first date|days|readings|mean|%in|%below|%above|cv", -F'|'; -v mmol.
WEEK_AWK='
function fv(v) { return mmol ? sprintf("%.1f", v / 18.0182) : sprintf("%d", v + 0.5) }
BEGIN { W = 720; H = 190; left = 40; top = 8; ph = 130 }
$1 == "K" { n++; fd[n] = $2; dd[n] = $3; nn[n] = $4; mean[n] = $5; pin[n] = $6; plo[n] = $7; phi[n] = $8; cv[n] = $9 }
END {
  if (n < 1) exit
  bw = (W - left - 8) / n
  for (g = 0; g <= 100; g += 25) {
    y = top + ph * (100 - g) / 100
    printf "WK|<line x1=\"%d\" y1=\"%.1f\" x2=\"%d\" y2=\"%.1f\" stroke=\"#ddd\"/>\n", left, y, W - 8, y
    printf "WK|<text x=\"%d\" y=\"%.1f\" font-size=\"10\" text-anchor=\"end\" fill=\"#666\">%d%%</text>\n", left - 4, y + 3, g
  }
  for (i = 1; i <= n; i++) {
    x = left + (i - 1) * bw; y = top
    tot = plo[i] + pin[i] + phi[i]; if (tot <= 0) tot = 1
    hh = ph * phi[i] / tot; if (hh > 0) printf "WK|<rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" fill=\"#f0a020\"/>\n", x, y, bw - 2, hh; y += hh
    hh = ph * pin[i] / tot; if (hh > 0) printf "WK|<rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" fill=\"#2e9b4a\"/>\n", x, y, bw - 2, hh; y += hh
    hh = ph * plo[i] / tot; if (hh > 0) printf "WK|<rect x=\"%.1f\" y=\"%.1f\" width=\"%.1f\" height=\"%.1f\" fill=\"#e5322d\"/>\n", x, y, bw - 2, hh
    printf "WK|<rect x=\"%.1f\" y=\"%d\" width=\"%.1f\" height=\"%d\" fill=\"#000\" fill-opacity=\"0\"><title>%s (%d): %d%% %s, %d%% %s, %d%% %s; %s %s; CV %d%%; %d</title></rect>\n", x, top, bw - 2, ph, fd[i], dd[i], plo[i], tbelow, pin[i], tin, phi[i], tabove, fv(mean[i]), unit, cv[i], nn[i]
    printf "WK|<text x=\"%.1f\" y=\"%d\" font-size=\"10\" text-anchor=\"middle\" fill=\"#666\">%s-%s</text>\n", x + (bw - 2) / 2, top + ph + 14, substr(fd[i], 9, 2), substr(fd[i], 6, 2)
  }
}'

