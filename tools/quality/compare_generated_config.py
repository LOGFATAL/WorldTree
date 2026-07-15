"""比较 Luban 临时生成物与正式生成物，不修改任何输入或输出文件。"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any


def load_json(path: Path) -> Any:
    with path.open("r", encoding="utf-8-sig") as handle:
        return json.load(handle)


def normalize_text(path: Path) -> str:
    return path.read_text(encoding="utf-8-sig").replace("\r\n", "\n").replace("\r", "\n")


def compare_json_dirs(generated_dir: Path, expected_dir: Path) -> dict[str, list[str]]:
    generated = {path.name: path for path in generated_dir.glob("*.json")}
    expected = {path.name: path for path in expected_dir.glob("*.json")}

    missing = sorted(expected.keys() - generated.keys())
    extra = sorted(generated.keys() - expected.keys())
    changed: list[str] = []
    for name in sorted(generated.keys() & expected.keys()):
        if load_json(generated[name]) != load_json(expected[name]):
            changed.append(name)

    return {
        "missing": missing,
        "extra": extra,
        "changed": changed,
    }


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--generated-code", type=Path, required=True)
    parser.add_argument("--expected-code", type=Path, required=True)
    parser.add_argument("--generated-json-dir", type=Path, required=True)
    parser.add_argument("--expected-json-dir", type=Path, required=True)
    parser.add_argument("--report", type=Path, required=True)
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    required_paths = [
        args.generated_code,
        args.expected_code,
        args.generated_json_dir,
        args.expected_json_dir,
    ]
    missing_inputs = [str(path) for path in required_paths if not path.exists()]
    if missing_inputs:
        print("[ERROR] Missing comparison input: " + ", ".join(missing_inputs))
        return 2

    try:
        json_diff = compare_json_dirs(args.generated_json_dir, args.expected_json_dir)
        code_changed = normalize_text(args.generated_code) != normalize_text(args.expected_code)
        matched = not code_changed and not any(json_diff.values())
        report = {
            "schemaVersion": 1,
            "matched": matched,
            "codeChanged": code_changed,
            "json": json_diff,
        }
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(
            json.dumps(report, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
    except (OSError, UnicodeError, json.JSONDecodeError) as exc:
        print(f"[ERROR] Generated config comparison failed: {exc}")
        return 2

    if matched:
        print("[PASS] Luban generated config matches runtime files")
        return 0

    details: list[str] = []
    if code_changed:
        details.append("config.gd")
    for category in ("missing", "extra", "changed"):
        if json_diff[category]:
            details.append(f"{category}=" + ",".join(json_diff[category]))
    print("[FAIL] Luban generated config differs: " + "; ".join(details))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
