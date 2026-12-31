#!/usr/bin/env python3
"""Turn the runs of tools/bench-steam-machine into one result file and a table for a pull request.

Usage: bench_table.py <folder with cold.json, warm1.json ...> <result.json> [older result.json]
The table shows the worst of the warm runs, or the cold run if it is the only one."""
import json
import pathlib
import sys

LIMITS = {"stream_p99_ms": 2.0, "stream_max_ms": 4.0, "late": 0, "travel_s": 3.0, "p99_ms": 16.67, "worst_ms": 25.0, "gpu_p99_ms": 14.0, "main_p99_ms": 12.0, "rss_max_kib": 4 * 2**20, "video_max_kib": 5.5 * 2**20}
SHOW = [("p50_ms", "Median", 1), ("p99_ms", "99 %", 1), ("p999_ms", "99.9 %", 1), ("worst_ms", "Longest", 1), ("over_budget", "Over 16.67 ms", 1),
        ("gpu_p99_ms", "GPU 99 %", 1), ("main_p99_ms", "Main 99 %", 1), ("stream_p99_ms", "Streaming 99 %", 1), ("late", "Late chunks", 1), ("draw_max", "Draws", 1), ("rss_max_kib", "Memory GB", 2**20),
        ("video_max_kib", "Video GB", 2**20)]


def worst(runs):
    """The largest value of each number in all runs, for each part of the route."""
    return {part: {k: max(r["parts"][part][k] for r in runs) for k, v in runs[0]["parts"][part].items() if not isinstance(v, dict)} for part in runs[0]["parts"]}


def missed(parts):
    return [f"{part}: {k} {v[k]:g} is over {limit:g}" for part, v in parts.items() for k, limit in LIMITS.items() if v.get(k, 0) > limit]


def table(parts, before=None):
    shown = [c for c in SHOW if all(c[0] in v for v in parts.values())]
    rows = ["| Part | " + " | ".join(t for _, t, _ in shown) + " |", "|---" * (len(shown) + 1) + "|"]
    for part, v in parts.items():
        cells = []
        for k, _, unit in shown:
            text = f"{v[k] / unit:.4g}"
            if before and part in before:
                text += f" ({before[part][k] / unit:.4g})"
            cells.append(f"**{text}**" if v[k] > LIMITS.get(k, float("inf")) else text)
        rows.append(f"| {part} | " + " | ".join(cells) + " |")
    return "\n".join(rows)


def main():
    src, dst = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
    warm = [json.loads(p.read_text()) for p in sorted(src.glob("warm*.json")) or [src / "cold.json"]]
    cold = json.loads((src / "cold.json").read_text())
    parts = worst(warm)
    machine = dict(line.split("=", 1) for line in (src / "machine.txt").read_text().splitlines())
    vram = max(int(p.read_text()) for p in src.glob("*.vram"))
    result = {k: warm[0][k] for k in ("city", "version", "gpu", "driver", "size", "items", "start_s") if k in warm[0]}
    result |= {"machine": machine, "vram_used_bytes_whole_machine": vram, "warm_worst": parts, "cold": cold["parts"]}
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(json.dumps(result, indent=1, sort_keys=True) + "\n")
    before = json.loads(pathlib.Path(sys.argv[3]).read_text())["warm_worst"] if len(sys.argv) > 3 else None
    print(table(parts, before))
    late = missed(parts)
    print("\nAll limits met." if not late else "\nOver the limits:\n" + "\n".join("- " + m for m in late))


if __name__ == "__main__":
    main()
