"""Optional KEYNOTE-189 adapter. Read exactly one programming leaf, never its siblings."""

import argparse
import csv
import hashlib
import io
import json
import math
import tempfile
from pathlib import Path

from project import STAGES, Project

VERSION = "1.0.0"
HEADER = (
    "study",
    "protocol_version",
    "model_version",
    "schema_version",
    "registry_version",
    "synthetic",
)
FIELDS = ["subject", "event_id", "day", "concept", "value", "unit", "calendar_day"]


def check(ok, message):
    if not ok:
        raise ValueError(message)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def dump(path, doc):
    path.write_text(json.dumps(doc, indent=2) + "\n", encoding="utf-8")


def read_leaf(leaf):
    def read(name):
        f = leaf / name
        check(f.is_file() and not f.is_symlink(), "Expected regular source file")
        return f.read_bytes()

    manifest = json.loads(read("manifest.json"))
    check(
        manifest["role"] == "programming"
        and manifest["synthetic"] is True
        and manifest["study"] == "KEYNOTE189_SYNTHETIC"
        and manifest["schema_version"] == "1.0",
        "Expected a synthetic KEYNOTE-189 programming leaf",
    )
    check(
        type(manifest["calendar_cut"]) is int and manifest["calendar_cut"] >= 0,
        "Expected an inclusive nonnegative calendar cut",
    )
    expected = {k + ".csv" for k in STAGES} | {
        "study_semantics.json",
        "derivation_rules.json",
    }
    check(
        set(manifest["sha256"]) == expected
        and {f.name for f in leaf.iterdir()} == expected | {"manifest.json"},
        "Unexpected role membership",
    )
    files = {k: read(k) for k in expected}
    check(
        all(digest(data) == manifest["sha256"][k] for k, data in files.items()),
        "Checksum mismatch",
    )
    sem = json.loads(files["study_semantics.json"])
    reg = json.loads(files["derivation_rules.json"])
    check(
        all(sem[k] == reg[k] == manifest[k] for k in HEADER)
        and manifest["registry_version"] == "1.0"
        and reg["language"] == "stage1-expressions-1"
        and sem["timing"]["entry_concept"] == "RANDOMIZATION.DAY",
        "Inconsistent contract or unsupported language",
    )
    doses = {k for k, m in sem["concepts"].items() if m["table"] == "dosing"}
    check(
        doses
        == {
            "EXPOSURE.STUDY",
            "EXPOSURE.PEMETREXED",
            "EXPOSURE.PLATINUM.DOSE",
            "EXPOSURE.CROSSOVER",
            "EXPOSURE.CROSS.DOSE",
        }
        and set(sem["concepts"]["EXPOSURE.STUDY"]["codes"])
        == {"PEMBRO_200MG", "SALINE"}
        and all(sem["concepts"][k]["unit"] == "mg" for k in doses - {"EXPOSURE.STUDY"}),
        "Review exposure mapping before adding treatments",
    )
    return manifest, sem, reg, files


def prepare(folder, sem, files, cut):
    # Add typed slots to copies. Keep the original event identity and text value.
    folder.mkdir()
    events = set()
    grain = set()
    entries = {}
    offsets = set()
    concepts = sem["concepts"]
    for table in STAGES:
        name = table + ".csv"
        rows = csv.DictReader(io.StringIO(files[name].decode("utf-8-sig"), newline=""))
        check(
            rows.fieldnames in (FIELDS, FIELDS + ["occurrence"]),
            "Unexpected source columns",
        )
        with (folder / name).open("w", encoding="utf-8", newline="") as stream:
            writer = csv.DictWriter(
                stream, fieldnames=FIELDS + ["occurrence", "ival", "nval"]
            )
            writer.writeheader()
            for row in rows:
                check(
                    None not in row and None not in row.values(),
                    "Malformed clinical row",
                )
                sid, eid, cid = row["subject"], row["event_id"], row["concept"]
                check(
                    sid and eid and eid not in events,
                    "Blank subject or duplicate event ID",
                )
                events.add(eid)
                meta = concepts.get(cid)
                check(
                    meta and meta["table"] == table and meta["unit"] == row["unit"],
                    "Unknown concept, table or unit",
                )
                day = int(row["day"])
                calendar = int(row["calendar_day"])
                check(0 <= day <= calendar <= cut, "Day outside cut")
                offsets.add((sid, calendar - day))
                raw = row.setdefault("occurrence", "1")
                check(
                    raw.isascii() and raw.isdigit() and not raw.startswith("0"),
                    "Expected a positive occurrence",
                )
                occurrence = int(raw)
                check(
                    occurrence == 1
                    or (
                        occurrence > 1
                        and meta.get("mapping", {}).get("repeatable") is True
                    ),
                    "Invalid repeat outside declared grain",
                )
                key = (sid, cid, day, occurrence)
                check(
                    key not in grain,
                    "Repeated concept requires unique stable occurrence",
                )
                grain.add(key)
                value = row["value"]
                if meta["type"] == "code":
                    check(value in meta["codes"], "Unknown controlled value")
                else:
                    num = float(value)
                    check(
                        meta["type"] in ("integer", "number") and math.isfinite(num),
                        "Invalid number",
                    )
                    if meta["type"] == "integer":
                        check(num.is_integer(), "Expected integer")
                        row["ival"] = int(num)
                    row["nval"] = num
                if cid == "RANDOMIZATION.DAY":
                    check(
                        sid not in entries and day == 0 and row["ival"] == calendar,
                        "Invalid randomization",
                    )
                    entries[sid] = calendar
                writer.writerow(row)
    check(
        entries and offsets == set(entries.items()),
        "Missing or inconsistent subject origin",
    )


def execute(folder):
    import yamaa

    check(yamaa.__version__ == VERSION, "Use yamaa " + VERSION)
    project = yamaa.project(str(folder / "project.yaml"))
    for step in (project.check, project.run):
        result = step()
        if result.status != "succeeded":
            issues = result.issues.to_pylist()
            messages = [
                f"{Path(x.get('file') or 'project').name} {x.get('line')} {x['message']}"
                for x in issues[:6]
            ]
            raise ValueError("\n".join(messages) or "yamaa execution failed")
    result.save()


def export(leaf, dest, variant="selected", defer=(), spec_only=False):
    leaf, dest = Path(leaf).resolve(), Path(dest).resolve()
    check(
        not dest.exists() and not dest.is_relative_to(leaf),
        "Use a fresh folder outside the sealed leaf",
    )
    manifest, sem, reg, files = read_leaf(leaf)
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=dest.parent) as temp:
        folder = Path(temp) / "build"
        folder.mkdir()
        prepare(folder / "input", sem, files, manifest["calendar_cut"])
        project = Project(folder, manifest["study"], manifest["calendar_cut"])
        project.staging()
        project.tabulations(sem["concepts"])
        trace = project.analysis(sem, reg, variant, defer)
        project.finish(sem["concepts"])
        trace["concepts"] = sem["concepts"]
        trace["datasets"] = {
            name: {k: v.removeprefix("../") for k, v in member.items()}
            for name, member in project.members.items()
        }
        trace["source_tables"] = STAGES
        trace["timing"] = sem["timing"]
        trace["keys"] = {
            k: sem[k]
            for k in ("key", "record_key", "repeat_key", "grain", "absence")
            if k in sem
        }
        trace["cutoff"] = {
            "column": "ADSL.CUTOFF",
            "calendar_cut": manifest["calendar_cut"],
            "entry": sem["timing"]["entry_concept"],
        }
        trace["variant"] = variant
        dump(folder / "traceability.json", trace)
        if not spec_only:
            execute(folder)
        audit = {k: manifest[k] for k in HEADER + ("run_id", "calendar_cut", "cohort")}
        audit.update(
            variant=variant,
            source_sha256=manifest["sha256"],
            yamaa=VERSION,
            purpose="Synthetic development only",
            execution="spec_only" if spec_only else "succeeded",
            parameters=[
                k for k, d in trace["parameters"].items() if d["status"] != "blocked"
            ],
            provisional=[
                k for k, d in trace["decisions"].items() if d["status"] == "provisional"
            ],
            blocked=[
                k for k, d in trace["rules"].items() if d["translation"] == "review"
            ],
            blocked_deliverables=[
                k for k, d in trace["deliverables"].items() if d["status"] == "blocked"
            ],
        )
        audit["sha256"] = {
            p.relative_to(folder).as_posix(): digest(p.read_bytes())
            for p in sorted(folder.rglob("*"))
            if p.is_file()
        }
        dump(folder / "audit.json", audit)
        folder.rename(dest)
    return audit


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("leaf", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument(
        "--variant", default="selected", help="One DEC.ALIAS=option comparison"
    )
    parser.add_argument(
        "--defer", action="append", default=[], help="Mark a decision alias open"
    )
    parser.add_argument(
        "--spec-only",
        action="store_true",
        help="Generate without executing the project",
    )
    args = parser.parse_args()
    result = export(args.leaf, args.out, args.variant, args.defer, args.spec_only)
    print(
        result["execution"],
        result["cohort"],
        result["calendar_cut"],
        result["parameters"],
    )
