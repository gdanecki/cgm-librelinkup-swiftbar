#!/usr/bin/env python3
"""Turns the plugin's SwiftBar output (stdin) into an HTML illustration of the menu bar item and its dropdown, with the
"Last 24 h" submenu opened. Used by tools/make-docs-images.sh to make docs/images/menu.png from synthetic data.
usage: render_menu.py OUT.html [FLYOUT_PREFIX]"""
import sys, html

out_path = sys.argv[1]
flyout_prefix = sys.argv[2] if len(sys.argv) > 2 else "Last 24 h"
lines = sys.stdin.read().split("\n")

def split(line):
    text, _, params = line.partition(" | ")
    return text, params

def style(params):
    if "color=red" in params: return "color:#d70015"
    if "color=orange" in params: return "color:#c93400"
    return ""

bar_text, bar_params = split(lines[0])
items = []          # (kind, text, params, children)
for line in lines[1:]:
    if line == "---": items.append(("sep", "", "", [])); continue
    if line.startswith("--"):
        if items and items[-1][0] == "item":
            depth = (len(line) - len(line.lstrip("-"))) // 2          # "--" is the first level, "----" the second (shown indented)
            t, p = split(line.lstrip("-")); items[-1][3].append((("   " * (depth - 1)) + t, p))
        continue
    if line.strip() == "": continue
    t, p = split(line); items.append(("item", t, p, []))
while items and items[0][0] == "sep": items.pop(0)

def row(text, params, chevron=False, bold=False, hl=False):
    cls = "row" + (" hl" if hl else "")
    chev = '<span class="chev">›</span>' if chevron else ""
    return f'<div class="{cls}" style="{style(params)}">{html.escape(text)}{chev}</div>'

main = []
for kind, text, params, kids in items:
    if kind == "sep":
        main.append('<div class="sep"></div>'); continue
    is_fly = bool(kids) and text.startswith(flyout_prefix)
    inner = html.escape(text) + ('<span class="chev">›</span>' if kids else "")
    if is_fly:   # the opened submenu hangs off the highlighted row, to its right
        inner += '<div class="fly">' + "".join(row(t, p) for t, p in kids) + "</div>"
    main.append(f'<div class="row{" hl" if is_fly else ""}" style="{style(params)}">{inner}</div>')

doc = f"""<!DOCTYPE html><html><head><meta charset="utf-8"><style>
html,body{{margin:0;background:#cfd6e4;font:13px -apple-system,'SF Pro Text',system-ui,sans-serif;color:#1d1d1f}}
.wrap{{position:relative;width:900px;height:320px}}
.bar{{height:26px;background:rgba(245,245,247,.92);border-bottom:1px solid #b9bec9;display:flex;align-items:center;padding-left:60px;font-size:13px}}
.bar b{{font-weight:600;padding:2px 8px;border-radius:5px;background:rgba(0,0,0,.12);{style(bar_params)}}}
.menu{{position:absolute;top:30px;left:20px;background:rgba(246,246,248,.97);border:1px solid #c4c7d0;border-radius:8px;box-shadow:0 8px 24px rgba(0,0,0,.25);padding:5px 0;min-width:320px}}
.fly{{position:absolute;left:100%;top:-6px;margin-left:2px;background:rgba(246,246,248,.97);border:1px solid #c4c7d0;border-radius:8px;box-shadow:0 8px 24px rgba(0,0,0,.25);padding:5px 0;min-width:330px;color:#1d1d1f}}
.row{{height:24px;line-height:24px;padding:0 26px 0 14px;white-space:nowrap;position:relative}}
.row .chev{{position:absolute;right:10px;color:#6e6e73}}
.row.hl{{background:#0a64d8;color:#fff!important;border-radius:5px;margin:0 5px;padding:0 21px 0 9px}}
.row.hl .chev{{color:#fff;right:7px}}
.fly .row{{color:#1d1d1f}}
.sep{{height:1px;background:#d6d6da;margin:4px 0}}
</style></head><body><div class="wrap">
<div class="bar"><b>{html.escape(bar_text)}</b></div>
<div class="menu">{''.join(main)}</div>
</div></body></html>"""
open(out_path, "w").write(doc)
