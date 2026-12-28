"""Trusted local orchestrator. Use build.py and compare.py separately for role isolation."""

import argparse
import csv
import json
import subprocess
import sys
import tempfile
from pathlib import Path

from compare import compare, frozen, handoff, require, sha, summary

HERE = Path(__file__).resolve().parent
RUN = HERE.parents[1] / "examples/keynote189/run.R"
PLAN = {"representative": [180, 365, 840], "scenarios": [84, 840], "boundaries": [210]}


def observations(leaf):
    rows = {}
    for file in sorted(leaf.glob("*.csv")):
        with file.open(encoding="utf-8", newline="") as stream:
            for r in csv.DictReader(stream):
                require(r["event_id"] not in rows, "Repeated event")
                rows[r["event_id"]] = (file.name, r)
    return rows


def write_summary(report, path):
    lines = [
        "# Pilot 7 KN189 replay",
        "",
        "Synthetic development test. Review remains open. Subjects recur across cuts.",
        f"Pilot 7 revision \x60{report['pilot_revision']}\x60. All counts compare records within a cut.",
        "",
        "## Primary PFS",
        "",
        "Differences count subjects with a different elapsed day or event flag against the R reference.",
        "",
        "| Cohort | Cut | N | R events | Pilot events | Dated events | Pilot differences | Corrected | Newly exposed | Dated differences | Companion differences |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for r in report["cuts"]:
        lines.append(
            "| "
            + " | ".join(
                str(r[k])
                for k in (
                    "cohort",
                    "day",
                    "subjects",
                    "reference_events",
                    "native_events",
                    "dated_events",
                    "native_discrepancies",
                    "corrected_by_dated_death",
                    "introduced_by_dated_death",
                    "dated_discrepancies",
                    "companion_differences",
                )
            )
            + " |"
        )
    lines += [
        "",
        (
            "Pilot uses PFSCAND with blank efficacy summaries. Dated reruns the same derivation with DS death dates. "
            "The independent companion uses the working rules, subsequent therapy and missed visits. "
            "Its QC covers 19 fields per subject. Neither candidate establishes primary analysis approval."
        ),
        "",
        "## First calendar cut exposing each challenge",
        "",
        "| Challenge | Representative | Scenarios | Isolated boundaries |",
        "|---|---:|---:|---:|",
    ]
    for key in report["coverage"]["representative"]["first_detected"]:
        labels = [str(report["coverage"][name]["first_detected"][key] or "unseen") for name in PLAN]
        lines.append("| " + key.replace("_", " ") + " | " + " | ".join(labels) + " |")
    lines += [
        "",
        "These six checks measure detection on the available inputs. They do not estimate schedule savings or the prevalence of programming errors.",
        "",
        "## Source and mapping review",
        "",
        "| Cohort | Cut | Missing platinum | GE1 assigned low | NE assigned low | Unknown race grouped | Unknown country grouped | ADSL fallback |",
        "|---|---:|---:|---:|---:|---:|---:|---|",
    ]
    for c in report["cuts"]:
        lines.append(
            "| "
            + " | ".join(
                str(c[k])
                for k in (
                    "cohort",
                    "day",
                    "missing_platinum",
                    "tps_ge1_as_low",
                    "tps_ne_as_low",
                    "race_default",
                    "country_default",
                )
            )
            + " | "
            + ("yes" if c["recovery"] else "no")
            + " |"
        )
    lines += [
        "",
        (
            "The fallback preserves missing STRATA if there was no platinum dose. "
            "Exclude unsupported demographic and stratification defaults from analyses. "
            "See results.json for actual dataset sizes, measurement scope and per-decision changes."
        ),
        "",
        "## Pilot 7 findings",
        "",
        "| ID | Scope | Related decisions | Remaining limitation |",
        "|---|---|---|---|",
    ]
    for name, row in report["findings"].items():
        lines.append(
            f"| {name} | {row['scope']} | {', '.join(row.get('decisions', [])) or '-'} | {row['gap']} |"
        )
    path.write_text("\n".join(lines) + "\n", encoding="utf8")


def run(pilot, out, n=30):
    pilot, out = pilot.resolve(), out.resolve()
    require(
        not out.exists() and not out.is_relative_to(pilot), "Use a fresh location outside Pilot 7"
    )
    out.mkdir(parents=True)
    subprocess.run(["Rscript", "--vanilla", RUN, out / "study", "189", str(n)], check=True)
    subprocess.run(["Rscript", "--vanilla", HERE / "boundaries.R", out / "fixtures"], check=True)
    jobs = []
    for cohort, cuts in PLAN.items():
        root = out / ("fixtures" if cohort == "boundaries" else "study") / "agents"
        previous = {}
        prior_day = -1
        for day in cuts:
            rel = Path(cohort) / f"calendar_{day}"
            leaf = root / "programming" / rel
            result = out / "projects" / rel
            # Give each program a separate copy with no adjacent QC folders.
            with tempfile.TemporaryDirectory() as tmp:
                isolated = Path(tmp)
                for f in leaf.iterdir():
                    require(f.is_file() and not f.is_symlink(), "Unexpected source member")
                    (isolated / f.name).write_bytes(f.read_bytes())
                current = observations(isolated)
                require(
                    all(current.get(key) == v for key, v in previous.items()),
                    "Earlier event changed or disappeared",
                )
                if previous:
                    require(
                        {k for k, (_, r) in current.items() if int(r["calendar_day"]) <= prior_day}
                        == set(previous),
                        "Backfilled record in an immutable simulation",
                    )
                previous = current
                prior_day = day
                subprocess.run(
                    [sys.executable, HERE / "build.py", pilot, isolated, result], check=True
                )
            jobs.append((rel, result, root / "qc" / rel, sha(result / "audit.json")))
    # No answer file is read by the benchmark before all six seals are recorded.
    seals = {rel.as_posix(): pin for rel, _, _, pin in jobs}
    (out / "frozen.json").write_text(json.dumps(seals, indent=2) + "\n", encoding="utf8")
    verified = [frozen(result, pin) for _, result, _, pin in jobs]
    for name in PLAN:
        require(
            len({v["run_id"] for v in verified if v["cohort"] == name}) == 1,
            "Inconsistent run within cohort",
        )
    for (rel, _, _, _), audit in zip(jobs, verified, strict=True):
        require(
            rel.as_posix() == f"{audit['cohort']}/calendar_{audit['calendar_cut']}",
            "Wrong cut identity",
        )
        require(
            audit["decisions"] == verified[0]["decisions"], "Decision set changed during replay"
        )
    cuts = [compare(result, qc, pin) for _, result, qc, pin in jobs]
    report = summary(cuts, verified[0])
    report.update(seed=189, planned_n=n)
    for (rel, result, _, _), cut in zip(jobs, cuts, strict=True):
        handoff(result, cut, out / "handoffs" / rel)
    (out / "results.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf8")
    write_summary(report, out / "results.md")
    print("Review", out / "results.md", flush=True)
    return report


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pilot", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("--n", type=int, default=30)
    args = parser.parse_args()
    run(args.pilot, args.out, args.n)
