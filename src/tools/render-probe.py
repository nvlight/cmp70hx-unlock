#!/usr/bin/env python3
"""Build and validate the evidence-oriented render-probe-v1 JSON format.

The tool intentionally does not infer hardware support from an advertised
extension or a driver-reported count.  It combines already captured raw
measurements, computes medians for repeated workloads, and emits explicit
incomplete/fail/pass verdicts.  It performs no GPU writes.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import statistics
import sys
from pathlib import Path
from typing import Any


FORMAT = "render-probe-v1"
TARGET_VENDOR = "0X10DE"
TARGET_DEVICE = "0X248A"
MIN_RUNS = 3
MIN_EFFECT_PERCENT = 5.0
MAX_CLOCK_DELTA_PERCENT = 2.0
CAPABILITY_STAGES = (
    "declared", "contextCreated", "workloadCompleted",
    "hardwareThroughputConfirmed",
)
REQUIRED_CAPABILITIES = {
    "dxr", "vulkanRayTracing", "optix", "tensor", "nvenc", "nvdec", "nvjpg",
}
REQUIRED_RASTER_APIS = {"d3d11", "d3d12", "vulkan"}
VALID_STATES = {"pass", "fail", "not-run"}
REQUIRED_TELEMETRY = (
    "graphicsUtilPercent", "computeUtilPercent", "memoryUtilPercent",
    "smClockMHz", "memoryClockMHz", "pstate", "powerW",
    "throttleReasons",
)


def die(message: str) -> "None":
    raise SystemExit(f"ERROR: {message}")


def load_json(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8-sig"))
    except (OSError, json.JSONDecodeError) as exc:
        die(f"cannot read {path}: {exc}")


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest().upper()


def number(value: Any, where: str) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        die(f"{where} must be numeric")
    return float(value)


def median(values: list[float]) -> float:
    return float(statistics.median(values))


def normalize_capabilities(source: Any) -> tuple[dict[str, Any], list[str]]:
    if not isinstance(source, dict) or not source:
        die("capabilities must be a non-empty object")
    normalized: dict[str, Any] = {}
    incomplete: list[str] = sorted(REQUIRED_CAPABILITIES - set(source))
    for name, stages in sorted(source.items()):
        if not isinstance(stages, dict):
            die(f"capabilities.{name} must be an object")
        item: dict[str, Any] = {}
        prior_pass = True
        for stage in CAPABILITY_STAGES:
            record = stages.get(stage)
            if not isinstance(record, dict):
                die(f"capabilities.{name}.{stage} must be an object")
            state = record.get("status")
            evidence = record.get("evidence")
            if state not in VALID_STATES:
                die(f"capabilities.{name}.{stage}.status must be pass/fail/not-run")
            if not isinstance(evidence, str) or not evidence.strip():
                die(f"capabilities.{name}.{stage}.evidence must be non-empty")
            if state == "pass" and not prior_pass:
                die(f"capabilities.{name}.{stage} cannot pass after an earlier non-pass")
            prior_pass = prior_pass and state == "pass"
            item[stage] = {"status": state, "evidence": evidence}
        unlocked = all(item[stage]["status"] == "pass" for stage in CAPABILITY_STAGES)
        item["verdict"] = "pass" if unlocked else (
            "fail" if any(item[s]["status"] == "fail" for s in CAPABILITY_STAGES)
            else "incomplete")
        if item["verdict"] == "incomplete":
            incomplete.append(name)
        normalized[name] = item
    return normalized, incomplete


def normalize_workloads(source: Any) -> tuple[list[dict[str, Any]], list[str], list[str]]:
    if not isinstance(source, list) or not source:
        die("workloads must be a non-empty array")
    by_name: dict[str, dict[str, Any]] = {}
    incomplete: list[str] = []
    for index, workload in enumerate(source):
        where = f"workloads[{index}]"
        if not isinstance(workload, dict):
            die(f"{where} must be an object")
        name = workload.get("name")
        api = workload.get("api")
        settings_id = workload.get("settingsId")
        runs = workload.get("runs")
        if not all(isinstance(v, str) and v for v in (name, api, settings_id)):
            die(f"{where} requires non-empty name, api and settingsId")
        if name in by_name:
            die(f"duplicate workload name: {name}")
        if not isinstance(runs, list) or len(runs) < MIN_RUNS:
            die(f"{where}.runs requires at least {MIN_RUNS} runs")

        fps_values: list[float] = []
        frame_values: list[float] = []
        clocks: list[float] = []
        for run_index, run in enumerate(runs):
            run_where = f"{where}.runs[{run_index}]"
            if not isinstance(run, dict):
                die(f"{run_where} must be an object")
            fps_values.append(number(run.get("fps"), f"{run_where}.fps"))
            frame_values.append(number(run.get("frameTimeMs"), f"{run_where}.frameTimeMs"))
            telemetry = run.get("telemetry")
            if not isinstance(telemetry, dict):
                die(f"{run_where}.telemetry must be an object")
            missing = [key for key in REQUIRED_TELEMETRY if key not in telemetry]
            if missing:
                die(f"{run_where}.telemetry missing: {', '.join(missing)}")
            clocks.append(number(telemetry["smClockMHz"],
                                 f"{run_where}.telemetry.smClockMHz"))

        fps_med = median(fps_values)
        clock_med = median(clocks)
        fps_spread = 100.0 * (max(fps_values) - min(fps_values)) / fps_med if fps_med else 0.0
        entry = dict(workload)
        entry["summary"] = {
            "runCount": len(runs),
            "medianFps": fps_med,
            "medianFrameTimeMs": median(frame_values),
            "medianSmClockMHz": clock_med,
            "fpsRangePercentOfMedian": fps_spread,
        }
        by_name[name] = entry

    for name, entry in by_name.items():
        baseline_name = entry.get("compareTo")
        if baseline_name is None:
            entry["comparison"] = {"verdict": "control"}
            continue
        if baseline_name not in by_name:
            die(f"workload {name} compares to missing workload {baseline_name}")
        baseline = by_name[baseline_name]
        if entry["settingsId"] != baseline["settingsId"]:
            die(f"workload {name} and baseline {baseline_name} have different settingsId")
        base_fps = baseline["summary"]["medianFps"]
        effect = 100.0 * (entry["summary"]["medianFps"] / base_fps - 1.0) if base_fps else 0.0
        base_clock = baseline["summary"]["medianSmClockMHz"]
        clock_delta = 100.0 * abs(entry["summary"]["medianSmClockMHz"] / base_clock - 1.0) if base_clock else 0.0
        confirmed = abs(effect) >= MIN_EFFECT_PERCENT and clock_delta <= MAX_CLOCK_DELTA_PERCENT
        entry["comparison"] = {
            "baseline": baseline_name,
            "effectPercent": effect,
            "smClockDeltaPercent": clock_delta,
            "thresholdPercent": MIN_EFFECT_PERCENT,
            "maxClockDeltaPercent": MAX_CLOCK_DELTA_PERCENT,
            "verdict": "pass" if confirmed else "no-repeatable-effect",
        }
        if not confirmed:
            incomplete.append(name)
    raster_apis = {
        str(entry["api"]).lower() for entry in by_name.values()
        if str(entry.get("kind", "raster")).lower() == "raster"
    }
    missing_apis = sorted(REQUIRED_RASTER_APIS - raster_apis)
    return list(by_name.values()), incomplete, missing_apis


def build(source: Any, source_path: Path) -> dict[str, Any]:
    if not isinstance(source, dict):
        die("input root must be an object")
    target = source.get("target")
    if not isinstance(target, dict):
        die("target must be an object")
    if str(target.get("vendorId", "")).upper() != TARGET_VENDOR or \
            str(target.get("deviceId", "")).upper() != TARGET_DEVICE:
        die("target must be CMP 70HX 10de:248a")
    for key in ("build", "driver", "topology", "rmInfo", "classes", "apiResults",
                "acceptance"):
        if not isinstance(source.get(key), dict) or not source[key]:
            die(f"{key} must be a non-empty object")
    for key in ("commit", "compiler", "loaderMd5", "loaderSize"):
        if key not in source["build"] or source["build"][key] in (None, ""):
            die(f"build.{key} is required")
    for key in ("os", "version"):
        if key not in source["driver"] or source["driver"][key] in (None, ""):
            die(f"driver.{key} is required")

    capabilities, incomplete_caps = normalize_capabilities(source.get("capabilities"))
    workloads, incomplete_workloads, missing_apis = normalize_workloads(source.get("workloads"))
    complete = not incomplete_caps and not missing_apis
    failed_caps = sorted(
        name for name, item in capabilities.items() if item["verdict"] == "fail")
    acceptance = source["acceptance"]
    acceptance_pass = (
        number(acceptance.get("distinctSmidCount"), "acceptance.distinctSmidCount") >= 48
        and number(acceptance.get("shaderGainPercent"), "acceptance.shaderGainPercent") >= 40
        and acceptance.get("xidCount") == 0
        and acceptance.get("code43") is False
        and acceptance.get("memoryErrorCount") == 0
        and acceptance.get("uefiLogVerified") is True
    )
    fully_unlocked = complete and not failed_caps and acceptance_pass
    return {
        "format": FORMAT,
        "source": {"path": str(source_path), "sha256": sha256(source_path)},
        "target": target,
        "build": source["build"],
        "driver": source["driver"],
        "topology": source["topology"],
        "rmInfo": source["rmInfo"],
        "classes": source["classes"],
        "apiResults": source["apiResults"],
        "acceptance": acceptance,
        "capabilities": capabilities,
        "workloads": workloads,
        "verdict": {
            "complete": complete,
            "fullyUnlocked": fully_unlocked,
            "incompleteCapabilities": incomplete_caps,
            "failedCapabilities": failed_caps,
            "workloadsWithoutRepeatableEffect": incomplete_workloads,
            "missingRasterApis": missing_apis,
            "rules": {
                "minimumRuns": MIN_RUNS,
                "minimumEffectPercent": MIN_EFFECT_PERCENT,
                "maximumSmClockDeltaPercent": MAX_CLOCK_DELTA_PERCENT,
            },
        },
    }


def validate_report(report: Any) -> None:
    if not isinstance(report, dict) or report.get("format") != FORMAT:
        die(f"not a {FORMAT} report")
    if "verdict" not in report or "capabilities" not in report or "workloads" not in report:
        die("report is missing verdict, capabilities or workloads")
    target = report.get("target")
    if not isinstance(target, dict) or \
            str(target.get("vendorId", "")).upper() != TARGET_VENDOR or \
            str(target.get("deviceId", "")).upper() != TARGET_DEVICE:
        die("report target is not CMP 70HX 10de:248a")

    # Recompute every derived field so a hand-edited PASS cannot satisfy
    # --check while the underlying runs or four-stage evidence still fail.
    caps, incomplete_caps = normalize_capabilities(report["capabilities"])
    workloads, incomplete_workloads, missing_apis = normalize_workloads(report["workloads"])
    expected_complete = not incomplete_caps and not missing_apis
    failed_caps = sorted(
        name for name, item in caps.items() if item["verdict"] == "fail")
    acceptance = report.get("acceptance")
    if not isinstance(acceptance, dict) or not acceptance:
        die("acceptance must be a non-empty object")
    acceptance_pass = (
        number(acceptance.get("distinctSmidCount"), "acceptance.distinctSmidCount") >= 48
        and number(acceptance.get("shaderGainPercent"), "acceptance.shaderGainPercent") >= 40
        and acceptance.get("xidCount") == 0
        and acceptance.get("code43") is False
        and acceptance.get("memoryErrorCount") == 0
        and acceptance.get("uefiLogVerified") is True
    )
    verdict = report["verdict"]
    expected_verdict = {
        "complete": expected_complete,
        "fullyUnlocked": expected_complete and not failed_caps and acceptance_pass,
        "incompleteCapabilities": incomplete_caps,
        "failedCapabilities": failed_caps,
        "workloadsWithoutRepeatableEffect": incomplete_workloads,
        "missingRasterApis": missing_apis,
    }
    for key, value in expected_verdict.items():
        if verdict.get(key) != value:
            die(f"derived verdict field was modified or is stale: {key}")
    for name, value in caps.items():
        if report["capabilities"][name].get("verdict") != value["verdict"]:
            die(f"derived capability verdict was modified or is stale: {name}")
    original_workloads = {item.get("name"): item for item in report["workloads"]}
    for item in workloads:
        original = original_workloads[item["name"]]
        if original.get("summary") != item["summary"] or \
                original.get("comparison") != item["comparison"]:
            die(f"derived workload fields were modified or are stale: {item['name']}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, help="raw input manifest")
    parser.add_argument("--output", type=Path, help="write render-probe-v1 JSON")
    parser.add_argument("--check", type=Path, help="validate an existing report")
    args = parser.parse_args()
    if bool(args.check) == bool(args.input):
        die("specify exactly one of --input or --check")
    if args.check:
        validate_report(load_json(args.check))
        print(f"PASS {FORMAT}: {args.check}")
        return 0
    if not args.output:
        die("--output is required with --input")
    report = build(load_json(args.input), args.input.resolve())
    args.output.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n",
                           encoding="utf-8")
    print(f"wrote {args.output}")
    print("PASS" if report["verdict"]["complete"] else "INCOMPLETE")
    return 0 if report["verdict"]["complete"] else 2


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except KeyboardInterrupt:
        raise SystemExit(130)
