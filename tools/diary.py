"""Summarize local Portland playtest sessions, one JSONL file per session."""
import json
import statistics
import sys
from collections import Counter, defaultdict
from pathlib import Path


def summarize(rows):
    totals = Counter()
    discoveries, sites, jobs, previews, purchases = (set() for _ in range(5))
    entered, delays, answers = {}, [], []
    checkpoints = []
    first = {}
    trip = None
    empty_runs = 0
    for row in rows:
        kind, detail, actor = row["event"], row["detail"], row["actor"]
        value, now = row["value"], row["play"]
        if kind in ("start", "restore", "stop") and "earned" in row:
            checkpoints.append(dict(play=now, shift=row["shift"], districts=row["districts"],
                                    earned=row["earned"], watts=row["watts"], chips=row["chips"],
                                    cores=row["cores"], skill_spend=totals["skill_watts/player"]))
        if kind in ("break", "fountain", "purchase", "overdrive", "board", "shutdown"):
            first.setdefault(kind, now)
        elif kind == "discovery" and detail.startswith("waterfront/0/"):
            first.setdefault(detail, now)
        if kind == "enter":
            sites.add(detail)
            entered[actor] = (detail, now)
        elif kind == "exit":
            entered.pop(actor, None)
        elif kind == "first_hit" and actor in entered:
            key, start = entered.pop(actor)
            if detail == key:
                delays.append(now - start)
        elif kind == "attempt":
            jobs.add(detail)
        elif kind == "complete":
            jobs.discard(detail)
        elif kind == "discovery":
            discoveries.add(detail)
        elif kind == "answer":
            answers.append(detail)
        elif kind == "preview":
            previews.add(detail)
        elif kind == "purchase":
            purchases.add(detail)
        elif kind == "board":
            trip = 0 if value <= .01 else None
        elif kind == "empty" and trip is not None:
            trip += value
        elif kind == "drive" or (kind == "load" and actor == "machine"):
            trip = None
        elif kind == "park":
            if trip is not None and trip >= 50 and value <= .01:
                empty_runs += 1
            trip = None
        if kind in ("work", "load", "unload", "drive", "empty", "skill_watts"):
            totals[f"{kind}/{actor}"] += value
        if kind in ("restore", "save"):
            totals[kind] += 1
    return dict(first_s=first, checkpoints=checkpoints, version=rows[0]["detail"], complete=rows[-1]["event"] == "stop",
                seconds=rows[-1]["play"], sites=len(sites), discoveries=len(discoveries),
                median_hit_s=statistics.median(delays) if delays else None,
                longest_hit_s=max(delays, default=None), empty_trips=empty_runs,
                unfinished_attempts=sorted(jobs), previews=sorted(previews),
                bought=sorted(purchases), cores_left=rows[-1]["cores"],
                travel_answers=answers, totals={k: round(v, 2) for k, v in totals.items()})


def main(paths):
    groups = defaultdict(list)
    for path in paths:
        rows = [json.loads(line) for line in Path(path).read_text().splitlines() if line]
        if not rows or rows[0]["event"] != "start":
            raise ValueError(f"Missing session start in {path}")
        session = summarize(rows)
        print(Path(path).name, json.dumps(session, sort_keys=True))
        if session["complete"]:
            groups[session["version"]].append(session)
    for version, sessions in groups.items():
        print(version, len(sessions), "complete sessions")
        for key in ("seconds", "sites", "discoveries", "empty_trips", "median_hit_s"):
            values = [s[key] for s in sessions if s[key] is not None]
            if values:
                print(key, "n", len(values), "median", statistics.median(values),
                      "min", min(values), "max", max(values))


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit("Pass one or more playtest-*.jsonl files.")
    main(sys.argv[1:])
