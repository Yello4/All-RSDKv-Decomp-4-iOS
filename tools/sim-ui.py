#!/usr/bin/env python3
# sim-ui.py <udid> <out_dir> <step_name> [label substring to tap] [@x,y fallback point]
# Simulator smoke test helper (CI only): dumps the accessibility tree with idb, taps the first element whose label
# contains the given text (case-insensitive), or the fallback point (landscape points) when no element matches, then
# screenshots. Never fails the job: prints what happened.
# idb reports accessibility frames in the app's (landscape) points but taps in portrait points, so a landscape point
# (x, y) is tapped at (H - y, x), H being the landscape height (found by the first run: a tap at the AX centre of the
# second card hit the first one).
import json, subprocess, sys, time, os

udid, out, step = sys.argv[1], sys.argv[2], sys.argv[3]
label = sys.argv[4] if len(sys.argv) > 4 and not sys.argv[4].startswith("@") else None
fallback = next((a[1:] for a in sys.argv[4:] if a.startswith("@")), None)
os.makedirs(out, exist_ok=True)

def run(args, **kw):
    try:
        return subprocess.run(args, capture_output=True, text=True, timeout=60, **kw)
    except Exception as e:
        print(f"[{step}] {args[0]} failed: {e}")
        return None

def describe():
    r = run(["idb", "ui", "describe-all", "--udid", udid, "--json"])
    if not r or r.returncode != 0:
        print(f"[{step}] describe-all failed: {r.stderr if r else ''}")
        return []
    txt = r.stdout.strip()
    try:
        data = json.loads(txt)
    except Exception:
        data = [json.loads(l) for l in txt.splitlines() if l.strip().startswith("{")]
    if isinstance(data, dict):
        data = [data]
    return data

elems = describe()
with open(os.path.join(out, f"{step}-ax.json"), "w") as f:
    json.dump(elems, f, indent=1)
print(f"[{step}] {len(elems)} accessibility elements")
for e in elems:
    print(f"   {e.get('type')!s:14} {e.get('AXLabel')!r:50} {e.get('frame')}")

app = next((e for e in elems if e.get("type") == "Application"), None)
afr = (app or {}).get("frame") or {}
landscape = afr.get("width", 0) > afr.get("height", 0)
H = afr.get("height", 0)

def tap(x, y, what):
    px, py = (H - y, x) if landscape else (x, y)
    print(f"[{step}] tapping {what} at landscape ({x:.0f},{y:.0f}) -> idb ({px:.0f},{py:.0f})")
    r = run(["idb", "ui", "tap", "--udid", udid, str(int(px)), str(int(py))])
    print(f"[{step}] tap rc={r.returncode if r else 'n/a'} {r.stderr.strip() if r else ''}")

if label or fallback:
    hit = None
    for e in elems:
        l = (e.get("AXLabel") or "") + " " + (e.get("AXValue") or "")
        if label and label.lower() in l.lower() and e.get("type") != "Application":
            hit = e
            break
    if hit:
        fr = hit.get("frame") or {}
        tap(fr.get("x", 0) + fr.get("width", 0) / 2, fr.get("y", 0) + fr.get("height", 0) / 2, repr(hit.get("AXLabel")))
    elif fallback:
        x, y = (float(v) for v in fallback.split(","))
        print(f"[{step}] no element labelled like {label!r}, using the fallback point")
        tap(x, y, "fallback point")
    else:
        print(f"[{step}] no element labelled like {label!r}")
    time.sleep(3)

run(["xcrun", "simctl", "io", udid, "screenshot", os.path.join(out, f"{step}.png")])
print(f"[{step}] screenshot saved")
