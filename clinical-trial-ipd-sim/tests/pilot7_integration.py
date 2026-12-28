"""Run all six projects with fresh isolated inputs. Optionally verify a retained run."""

import argparse
import csv
import json
import shutil
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parents[1] / "stage1/pilot7"
sys.path.insert(0, str(HERE))
from benchmark import run
from compare import compare, sha
from endpoints import derive


def rejects(label, fn, *args):
    try:
        fn(*args)
    except ValueError as exc:
        assert label.lower() in str(exc).lower(), str(exc)
    else:
        raise AssertionError("Expected rejection for " + label)


def load(path):
    return json.loads(path.read_bytes())


def read(path):
    with path.open(encoding="utf8", newline="") as stream:
        return list(csv.DictReader(stream))


def verify(root):
    report = load(root / "results.json")
    seals = load(root / "frozen.json")
    cuts = report["cuts"]
    assert len(cuts) == len(seals) == 6 and len(report["findings"]) == 17
    for cut in cuts:
        cohort = cut["cohort"]
        rel = Path(cohort) / f"calendar_{cut['day']}"
        directory = root / ("fixtures" if cohort == "boundaries" else "study") / "agents"
        project = root / "projects" / rel
        audit = load(project / "audit.json")
        assert compare(project, directory / "qc" / rel, seals[rel.as_posix()]) == cut
        assert len(cut["datasets"]) == 27 and cut["datasets"]["ZX"] == 0
        assert cut["datasets"]["ADSL"] == cut["subjects"]
        assert cut["datasets"]["ADTTE"] == 3 * cut["subjects"]
        assert cut["companion_values"] == 19 * cut["subjects"] and cut["companion_differences"] == 0
        delivery = root / "handoffs" / rel
        assert {p.name for p in delivery.iterdir()} == {"analysis.csv", "manifest.json"}
        assert load(delivery / "manifest.json")["sha256"]["analysis.csv"] == sha(
            delivery / "analysis.csv"
        )
        fields = read(delivery / "analysis.csv")[0].keys()
        assert (
            len(fields) == 20
            and not {"STRATA", "race_default", "death", "native_day", "dated_day"} & fields
        )
        assert not read(project / "data/odm/extracted/re.csv")
        assert not any(
            Path(k).name in ("expected.csv", "crosswalk.csv", "review.json")
            for k in audit["sha256"]
        )
        assert cut["unattributed_dated"] == cut["persisting"] == 0
        assert cut["therapy_before_death"] == cut["dated_discrepancies"]
        assert cut["alternative_changes"].get("DEC.THERAPY.pfs", 0) == cut["dated_discrepancies"]
        if cut["recovery"]:
            assert cut["missing_platinum"] and (project / "adsl.upstream.yaml").exists()
        if cohort == "scenarios" and cut["day"] == 840:
            assert cut["missing_platinum"] and cut["corrected_by_dated_death"] == 1
            assert cut["introduced_by_dated_death"] == 1
            r = next(
                row
                for row in read(project / "comparisons.csv")
                if row["therapy"] == "105" and row["death"] == "140"
            )
            assert (r["pfs_day"], r["pfs_event"], r["os_day"], r["os_event"]) == (
                "84",
                "0",
                "140",
                "1",
            )
            assert (r["dated_day"], r["dated_event"]) == ("140", "1")
        if cohort == "boundaries":
            assert cut["subjects"] == 2
            changes = {
                (r["variant"], r["endpoint"]): (r["day"], r["event"])
                for r in read(project / "alternatives.csv")
            }
            assert changes["DEC.TIE=therapy_first", "pfs"] == ("42", "0")
            assert changes["DEC.NE=missed_only", "s1"] == ("210", "1")
            selected = read(project / "comparisons.csv")
            assert any(r["pfs_day"] == "60" and r["pfs_event"] == "1" for r in selected)
            assert any(r["s1_day"] == "42" and r["s1_event"] == "0" for r in selected)
    if report["planned_n"] == 570:
        assert [
            (c["subjects"], c["native_discrepancies"], c["dated_discrepancies"]) for c in cuts[:3]
        ] == [(281, 26, 1), (570, 98, 2), (570, 228, 29)]
        assert cuts[2]["reference_events"] == 428 and cuts[2]["dated_events"] == 457
    assert all(v["upstream_status"] == "open" for v in report["findings"].values())
    assert set(report["findings"]["GAP-SENSITIVITY"]["decision_context"]) == {
        "DEC.NE",
        "DEC.TIE",
        "DEC.THERAPY",
    }
    result = root / "projects/scenarios/calendar_840"
    qc = root / "study/agents/qc/scenarios/calendar_840"
    pin = seals["scenarios/calendar_840"]
    rejects("Wrong QC", compare, result, qc.parent / "calendar_84", pin)
    rejects("audit changed", compare, result, qc, "0" * 64)
    with tempfile.TemporaryDirectory() as t:
        copy = shutil.copytree(result, Path(t) / "result")
        path = copy / "comparisons.csv"
        path.write_text(
            path.read_text().replace("censored_new_anticancer_tx", "incorrect"), encoding="utf8"
        )
        rejects("checksum", compare, copy, qc, pin)
        # Simulate an incorrect program frozen before comparison.
        manifest = copy / "audit.json"
        meta = load(manifest)
        meta["sha256"][path.name] = sha(path)
        manifest.write_text(json.dumps(meta), encoding="utf8")
        rejects("pfs_reason", compare, copy, qc, sha(manifest))
    print(
        "PASS independent reference comparison, locked regression cases, cross-cut identity, tampering and disagreement checks"
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    opt = parser.add_mutually_exclusive_group(required=True)
    opt.add_argument("--pilot", type=Path)
    opt.add_argument("--verify", type=Path)
    parser.add_argument("--n", type=int, default=30)
    args = parser.parse_args()
    if not __debug__:
        raise RuntimeError("Enable Python assertions")
    assert derive(0, [], None, None, None, None)["pfs_day"] == 0
    assert derive(50, [(1, "PR"), (20, "PR"), (39, "PR")], None, None, None, None)["response"] == 0
    assert derive(50, [(0, "PR"), (28, "PR")], None, None, None, None)["first_response"] == 0
    rejects("Unsupported", derive, 0, [], None, None, None, None, "unchecked")
    if args.verify:
        verify(args.verify)
    else:
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "validation"
            run(args.pilot, out, args.n)
            verify(out)
