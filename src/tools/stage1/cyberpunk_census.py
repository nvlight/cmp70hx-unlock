#!/usr/bin/env python3
"""Read-only Cyberpunk 2077 benchmark census for the CMP 70HX 30-SM audit.

The game writes summary.json under Documents/CD Projekt Red/Cyberpunk 2077.
This script only reads those files.  It groups runs by GPU name, driver,
resolution, texture preset, RT, DLSS and frame generation so the Stage 1
report can cite exact counts and medians instead of a screen-scraped table.
"""
import json
import os
import statistics
from collections import defaultdict

ROOT = r"C:\Users\Administrator\Documents\CD Projekt Red\Cyberpunk 2077\benchmarkResults"
OUT = r"C:\Users\Administrator\Desktop\cmp70hx\exp-e0\out\stage1\cyberpunk-cmp70hx.json"

runs = []
for dirpath, _dirnames, filenames in os.walk(ROOT):
    if "summary.json" not in filenames:
        continue
    path = os.path.join(dirpath, "summary.json")
    try:
        with open(path, "r", encoding="utf-8-sig") as f:
            doc = json.load(f)
    except Exception:
        continue
    d = doc.get("Data") or {}
    gpu = str(d.get("gpuName") or "")
    if "3070 Ti" not in gpu and "CMP 70HX" not in gpu:
        continue
    folder = os.path.basename(dirpath)
    runs.append({
        "path": path,
        "folder": folder,
        "gpuName": gpu,
        "gpuMemory": d.get("gpuMemory"),
        "driver": d.get("gpuDriverVersion"),
        "gameVersion": d.get("gameVersion"),
        "width": d.get("renderWidth"),
        "height": d.get("renderHeight"),
        "presetName": d.get("presetName"),
        "textureQuality": d.get("textureQualityPresetLocalizedName"),
        "averageFps": d.get("averageFps"),
        "minFps": d.get("minFps"),
        "maxFps": d.get("maxFps"),
        "time": d.get("time"),
        "frameNumber": d.get("frameNumber"),
        "rayTracingEnabled": bool(d.get("rayTracingEnabled")),
        "rayTracedReflections": bool(d.get("rayTracedReflections")),
        "rayTracedSunShadows": bool(d.get("rayTracedSunShadows")),
        "rayTracedLocalShadows": bool(d.get("rayTracedLocalShadows")),
        "rayTracedPathTracingEnabled": bool(d.get("rayTracedPathTracingEnabled")),
        "DLSSEnabled": bool(d.get("DLSSEnabled")),
        "DLSSFrameGenEnabled": bool(d.get("DLSSFrameGenEnabled")),
        "DLSSQuality": d.get("DLSSQuality"),
        "FSR2Enabled": bool(d.get("FSR2Enabled")),
        "XeSSEnabled": bool(d.get("XeSSEnabled")),
        "DRSEnabled": bool(d.get("DRSEnabled")),
        "verticalSync": bool(d.get("verticalSync")),
    })

def key(r):
    return (
        r["gpuName"], r["driver"], r["width"], r["height"],
        r["textureQuality"], r["rayTracingEnabled"], r["DLSSEnabled"],
        r["DLSSFrameGenEnabled"], r["presetName"],
    )

groups = defaultdict(list)
for r in runs:
    groups[key(r)].append(r)

summary = []
for k, rs in groups.items():
    avgs = [float(r["averageFps"]) for r in rs if r["averageFps"] is not None]
    mins = [float(r["minFps"]) for r in rs if r["minFps"] is not None]
    maxs = [float(r["maxFps"]) for r in rs if r["maxFps"] is not None]
    summary.append({
        "gpuName": k[0], "driver": k[1], "width": k[2], "height": k[3],
        "textureQuality": k[4], "rayTracingEnabled": k[5],
        "DLSSEnabled": k[6], "DLSSFrameGenEnabled": k[7], "presetName": k[8],
        "count": len(rs),
        "avgFps_median": round(statistics.median(avgs), 3) if avgs else None,
        "avgFps_mean": round(statistics.mean(avgs), 3) if avgs else None,
        "avgFps_min": round(min(avgs), 3) if avgs else None,
        "avgFps_max": round(max(avgs), 3) if avgs else None,
        "minFps_median": round(statistics.median(mins), 3) if mins else None,
        "maxFps_median": round(statistics.median(maxs), 3) if maxs else None,
        "folders": [r["folder"] for r in rs],
    })

summary.sort(key=lambda s: (s["gpuName"], s["driver"] or "", s["width"] or 0,
                            s["height"] or 0, s["textureQuality"] or "",
                            s["rayTracingEnabled"], s["DLSSEnabled"], s["count"]),
             reverse=False)

with open(OUT, "w", encoding="utf-8") as f:
    json.dump({"root": ROOT, "run_count": len(runs), "groups": summary,
               "runs": runs}, f, indent=2, ensure_ascii=False)

print(f"total CMP/3070Ti runs={len(runs)} groups={len(summary)}")
for s in summary:
    print(f"{s['gpuName']} | {s['driver']} | {s['width']}x{s['height']} | "
          f"tex={s['textureQuality']} | RT={s['rayTracingEnabled']} | "
          f"DLSS={s['DLSSEnabled']} | FG={s['DLSSFrameGenEnabled']} | "
          f"n={s['count']} | median avg={s['avgFps_median']} | "
          f"range={s['avgFps_min']}..{s['avgFps_max']}")
print(f"WROTE {OUT}")
