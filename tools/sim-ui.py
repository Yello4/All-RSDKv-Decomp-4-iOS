#!/usr/bin/env python3
# sim-ui.py <udid> <out_dir> <step_name> [label substring to tap]
# Simulator smoke test helper (CI only): dumps the accessibility tree with idb, taps the first element whose label
# contains the given text (case-insensitive), then screenshots. Never fails the job: prints what happened.
import json, subprocess, sys, time, os

udid, out, step = sys.argv[1], sys.argv[2], sys.argv[3]
label = sys.argv[4] if len(sys.argv) > 4 else None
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

if label:
    hit = None
    for e in elems:
        l = (e.get("AXLabel") or "") + " " + (e.get("AXValue") or "")
        if label.lower() in l.lower():
            hit = e
            break
    if not hit:
        print(f"[{step}] no element labelled like {label!r}")
    else:
        fr = hit.get("frame") or {}
        x = fr.get("x", 0) + fr.get("width", 0) / 2
        y = fr.get("y", 0) + fr.get("height", 0) / 2
        print(f"[{step}] tapping {hit.get('AXLabel')!r} at ({x:.0f},{y:.0f}) frame={fr}")
        r = run(["idb", "ui", "tap", "--udid", udid, str(int(x)), str(int(y))])
        print(f"[{step}] tap rc={r.returncode if r else 'n/a'} {r.stderr.strip() if r else ''}")
    time.sleep(3)

run(["xcrun", "simctl", "io", udid, "screenshot", os.path.join(out, f"{step}.png")])
print(f"[{step}] screenshot saved")
