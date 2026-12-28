"""Exercise the optional adapter against fresh R handoffs and actual yamaa."""

import argparse
import csv
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = ROOT / "examples/keynote189"
sys.path.insert(0, str(ROOT / "stage1/yamaa"))
from export import dump, export
from review import compare


def read(path):
    return json.loads(path.read_bytes())


def rows(path):
    with path.open(encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f))


def write(path, records):
    with path.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=records[0])
        writer.writeheader()
        writer.writerows(records)


def reseal(folder, filename="manifest.json"):
    # Mutate only isolated test copies, to exercise validation beyond checksums.
    doc = read(folder / filename)
    doc["sha256"] = {
        k: hashlib.sha256((folder / k).read_bytes()).hexdigest() for k in doc["sha256"]
    }
    dump(folder / filename, doc)


def rejects(message, fn, *args, **kwargs):
    try:
        fn(*args, **kwargs)
    except ValueError as e:
        assert message.lower() in str(e).lower(), str(e)
    else:
        raise AssertionError("Expected rejection for " + message)


def adtte(folder):
    return {
        (r["USUBJID"], r["PARAMCD"]): (int(r["AVAL"]), int(r["CNSR"]), r["EVNTDESC"])
        for r in rows(folder / "adtte.csv")
    }


def check_project(leaf, out):
    audit = export(leaf, out)
    assert audit["execution"] == "succeeded" and audit["blocked"] == []
    assert set(audit["provisional"]) == {"DEC.TIE", "DEC.NE"}
    trace = read(out / "traceability.json")
    assert len(trace["rules"]) == 30 and len(trace["concepts"]) == 29
    assert trace["keys"]["repeat_key"] == ["subject", "concept", "day", "occurrence"]
    assert {v["translation"] for v in trace["rules"].values()} == {
        "direct",
        "decomposed",
    }
    assert trace["parameters"]["PFS"]["status"] == "provisional"
    assert trace["parameters"]["OS"]["status"] == "resolved"
    assert len(trace["datasets"]) == 12
    headers = {}
    for name, dataset in trace["datasets"].items():
        with (out / dataset["path"]).open(encoding="utf-8") as f:
            headers[name] = next(csv.reader(f))
    for concept in trace["concepts"].values():
        m = concept["mapping"]
        assert m["status"] == "provisional"
        for ref in m["targets"]:
            name, field = ref.split(".")
            assert field in headers[name], ref
    total = 0
    for table, name in trace["source_tables"].items():
        records = rows(leaf / (table + ".csv"))
        staged = rows(out / trace["datasets"][name]["path"])
        assert len(staged) == len(records)
        assert {
            (r["event_id"], r["subject"], r["value"], r["unit"], r["day"])
            for r in records
        } == {
            (r["EVENTID"], r["USUBJID"], r["VALUE"], r["UNIT"], r["DAY"])
            for r in staged
        }
        total += len(records)
    assert not {"crosswalk.csv", "expected.csv", "decision_links.json"} & {
        p.name for p in out.rglob("*")
    }
    assert all(
        r["EXDOSU"] == ("" if r["EXTRT"] == "SALINE" else "mg")
        for r in rows(out / "ex.csv")
    )
    assert all(
        r["LBTESTCD"] == trace["concepts"][r["CONCEPT"]]["mapping"]["test_code"]
        for r in rows(out / "lb.csv")
    )
    return total


def decisions(leaf, selected, qc, work):
    actual = adtte(selected)
    other = work / "death"
    export(leaf, other, variant="DEC.THERAPY=death_overrides")
    candidate = adtte(other)
    sid = next(
        r["subject"]
        for r in rows(qc / "crosswalk.csv")
        if r["original_subject"] == "NEW_THEN_DEATH"
    )
    assert actual[sid, "PFS"] == (84, 1, "censored_new_anticancer_tx")
    assert candidate[sid, "PFS"] == (140, 0, "death")
    assert actual[sid, "OS"] == candidate[sid, "OS"] == (140, 0, "death")
    assert all(v == candidate[k] for k, v in actual.items() if k[1] == "OS")
    assert (other / "adsl.csv").read_bytes() == (selected / "adsl.csv").read_bytes()
    rejects("variant", compare, other, qc)
    changes = compare(selected, qc, other)["comparison"]["changes_vs_selected"]
    assert changes["PFS"]["censor_changed"] == 1 and changes["OS"]["changed"] == 0
    for key, params in [("DEC.NE", ["OS", "PFS", "PFSSENS2"]), ("DEC.THERAPY", ["OS"])]:
        dest = work / key
        audit = export(leaf, dest, defer=[key])
        assert (
            audit["parameters"] == params and "CSR.PFS" in audit["blocked_deliverables"]
        )
        assert "CSR.OS" not in audit["blocked_deliverables"]
        assert adtte(dest) == {k: v for k, v in actual.items() if k[1] in params}
        rejects("complete", compare, dest, qc)

    # The protocol review has two boundary fixtures that cannot arise in the simulator.
    extra = shutil.copytree(leaf, work / "boundary")
    subjects = sorted({r["subject"] for r in rows(extra / "baseline.csv")})[:2]
    tie, ne = subjects
    fixtures = [
        item["fixture"]
        for item in read(EXAMPLE / "review.json")["items"]
        if "fixture" in item
    ]
    for table, lookup in [
        ("scans", {"bicr": "TUMOR.BICR", "scan0": "TUMOR.BASELINE"}),
        ("followup", {"new_tx": "THERAPY.NEW", "outcome": "SURVIVAL.STATUS"}),
    ]:
        path = extra / (table + ".csv")
        records = [r for r in rows(path) if r["subject"] not in subjects]
        for sub, fixture in zip(subjects, fixtures, strict=True):
            for node, value in fixture.items():
                code, day = node.split("@")
                if code in lookup:
                    records.append(
                        {
                            "subject": sub,
                            "event_id": hashlib.sha256(
                                (sub + node).encode()
                            ).hexdigest()[:24],
                            "day": day,
                            "concept": lookup[code],
                            "value": value,
                            "unit": "",
                            "calendar_day": day,
                        }
                    )
        write(path, records)
    reseal(extra)
    for option in ("selected", "DEC.TIE=therapy_first", "DEC.NE=missed_only"):
        export(extra, work / option, variant=option)
        t = adtte(work / option)
        assert t[tie, "PFS"][:2] == (
            (42, 1) if option.startswith("DEC.TIE") else (60, 0)
        )
        assert t[ne, "PFSSENS1"][:2] == (
            (210, 0) if option.startswith("DEC.NE") else (42, 1)
        )
        assert t[ne, "PFS"][:2] == (210, 0)
    return {
        p: sum(v != candidate[k] for k, v in actual.items() if k[1] == p)
        for p in ("OS", "PFS", "PFSSENS1", "PFSSENS2")
    }


def guards(leaf, selected, qc, work):
    bad = work / "reject"
    rejects("programming leaf", export, qc, bad)
    rejects("fresh", export, leaf, selected)
    rejects("identity", compare, selected, qc.parent / "calendar_84")
    assert export(leaf, work / "spec", spec_only=True)["execution"] == "spec_only"
    assert not (work / "spec/adtte.csv").exists()
    zero = shutil.copytree(leaf, work / "day0")
    sid = next(
        r["subject"]
        for r in rows(qc / "crosswalk.csv")
        if r["original_subject"] == "UNTREATED"
    )
    for tab in zero.glob("*.csv"):
        observed = [r for r in rows(tab) if r["subject"] == sid and r["day"] == "0"]
        if observed:
            write(tab, observed)
        else:
            tab.write_bytes(tab.read_bytes().splitlines()[0] + b"\n")
    manifest = read(zero / "manifest.json")
    manifest["calendar_cut"] = 0
    dump(zero / "manifest.json", manifest)
    reseal(zero)
    export(zero, work / "untreated")
    assert rows(work / "untreated/adsl.csv")[0]["SAFFL"] == "N"
    endpoints = adtte(work / "untreated")
    assert len(endpoints) == 4 and all(val[:2] == (0, 1) for val in endpoints.values())
    altered = shutil.copytree(leaf, work / "altered")
    source = altered / "safety.csv"
    records = [dict(r, occurrence="1") for r in rows(source)]
    repeat = next(r for r in records if r["concept"] == "RENAL.CLEARANCE")
    records.append(dict(repeat, event_id="f" * 24, occurrence="2"))
    write(source, records)
    rejects("checksum", export, altered, bad)
    reseal(altered)
    export(altered, work / "repeat")
    labs = rows(work / "repeat/lb.csv")
    assert len(labs) == len(rows(selected / "lb.csv")) + 1
    assert any(r["EVENTID"] == "f" * 24 and r["OCCURRENCE"] == "2" for r in labs)
    rejects("source hashes", compare, work / "repeat", qc)
    records[-1]["occurrence"] = "1"
    write(source, records)
    reseal(altered)
    rejects("occurrence", export, altered, bad)
    assert not bad.exists()
    shutil.copyfile(leaf / "safety.csv", source)
    path = altered / "derivation_rules.json"
    registry = read(path)
    registry["decisions"]["DEC.NE"]["status"] = "open"
    dump(path, registry)
    reseal(altered)
    assert export(altered, work / "open")["parameters"] == ["OS", "PFS", "PFSSENS2"]
    registry = read(leaf / "derivation_rules.json")
    next(r for r in registry["rules"] if r["id"] == "S1.GAP")["expr"] = [
        "unknown",
        "$PFS.EVENT",
    ]
    dump(path, registry)
    reseal(altered)
    audit = export(altered, work / "unsupported")
    assert (
        audit["parameters"] == ["OS", "PFS", "PFSSENS2"]
        and "S1.GAP" in audit["blocked"]
    )
    assert (
        "Unsupported"
        in read(work / "unsupported/traceability.json")["rules"]["S1.GAP"]["reason"]
    )
    tampered = shutil.copytree(selected, work / "tampered")
    path = tampered / "adtte.csv"
    records = rows(path)
    records[0]["CNSR"] = str(1 - int(records[0]["CNSR"]))
    write(path, records)
    rejects("SHA-256", compare, tampered, qc)
    reseal(tampered, "audit.json")
    rejects("difference", compare, tampered, qc)
    write(path, records + [records[0]])
    reseal(tampered, "audit.json")
    rejects("duplicate", compare, tampered, qc)


def run(root, n):
    study = root / "study"
    subprocess.run(
        ["Rscript", "--vanilla", str(EXAMPLE / "run.R"), str(study), "189", str(n)],
        check=True,
    )
    agents = study / "agents"
    programming = agents / "programming"
    projects = agents / "yamaa"
    cuts = sorted(
        p.relative_to(programming) for p in programming.glob("*/*") if p.is_dir()
    )
    assert len(cuts) == 5
    # Freeze every selected project before opening the first QC leaf.
    totals = {cut: check_project(programming / cut, projects / cut) for cut in cuts}
    summaries = []
    for cut in cuts:
        report = compare(projects / cut, agents / "qc" / cut)
        assert (
            report["inputs_bound"] and report["comparisons"] == 25 * report["subjects"]
        )
        summaries.append(dict(report, staged_rows=totals[cut]))
    scenario = Path("scenarios/calendar_840")
    args = (
        programming / scenario,
        projects / scenario,
        agents / "qc" / scenario,
        root / "checks",
    )
    changed = decisions(*args)
    guards(*args)
    fields = ("subjects", "staged_rows", "adtte_rows", "comparisons", "differences")
    total = {k: sum(r[k] for r in summaries) for k in fields}
    dump(
        root / "checks.json",
        {
            "synthetic": True,
            "cuts": summaries,
            "totals": total,
            "scenario_changes_death_overrides": changed,
            "guard_checks": "PASS",
        },
    )
    print("PASS", total, "scenario changes", changed)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--n", type=int, default=30)
    parser.add_argument(
        "--out", type=Path, help="Keep the private test run in a new folder"
    )
    args = parser.parse_args()
    if not __debug__:
        raise RuntimeError("Run tests with Python assertions enabled")
    if args.out:
        args.out.mkdir(parents=True)
        run(args.out.resolve(), args.n)
    else:
        with tempfile.TemporaryDirectory() as d:
            run(Path(d), args.n)
