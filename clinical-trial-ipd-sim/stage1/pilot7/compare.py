"""Independent, aggregate-only reviewer for a frozen Pilot 7 handoff. Standard library only."""

import argparse
import csv
import hashlib
import json
import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "yamaa"))
from review import (
    EXPECTED_COLS,
    IDENTITY_STR_FIELDS,
    _index_by_subject,
    _load_json_object,
    _read_csv_rows,
    _verify_qc_leaf,
)


def require(ok, message):
    if not ok:
        raise ValueError(message)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def frozen(path, pin):
    file = path / "audit.json"
    require(not file.is_symlink() and sha(file) == pin, "Frozen audit changed")
    audit = _load_json_object(file, "audit")
    require(
        audit["role"] == "pilot7"
        and audit["synthetic"] is True
        and audit["study"] == "KEYNOTE189_SYNTHETIC",
        "Expected a synthetic Pilot 7 result",
    )
    files = {}
    for p in path.rglob("*"):
        require(not p.is_symlink(), "Unexpected link")
        if p.is_file() and p != file:
            files[p.relative_to(path).as_posix()] = sha(p)
    require(files == audit["sha256"], "Project membership or checksum mismatch")
    return audit


def compare(result, qc, pin):
    # Validate the seal before the reviewer opens any QC data.
    audit = frozen(result, pin)
    identity, answers = _verify_qc_leaf(qc)
    for k in (*IDENTITY_STR_FIELDS, "calendar_cut", "source_sha256"):
        require(k in identity and audit[k] == identity[k], "Wrong QC run, cut or source")
    gold = _index_by_subject(
        _read_csv_rows(answers, EXPECTED_COLS, "QC"), "subject", "QC", require_nonempty=True
    )
    extra = {
        "native_day",
        "native_event",
        "dated_day",
        "dated_event",
        "therapy",
        "death",
        "missed",
        "missing_platinum",
        "tps_ge1_as_low",
        "tps_ne_as_low",
        "race_default",
        "country_default",
    }
    data = _index_by_subject(
        _read_csv_rows(
            (result / "comparisons.csv").read_bytes(), EXPECTED_COLS | extra, "benchmark"
        ),
        "subject",
        "benchmark",
    )
    require(data.keys() == gold.keys(), "Subject mismatch")
    fields = EXPECTED_COLS - {"subject"}
    errors = Counter(k for s, r in data.items() for k in fields if r[k] != gold[s][k])
    require(not errors, "Companion discrepancy by field " + str(dict(errors)))
    options = _read_csv_rows(
        (result / "alternatives.csv").read_bytes(),
        {"subject", "variant", "endpoint", "day", "event", "reason"},
        "alternatives",
    )
    changes = Counter()
    seen = set()
    for r in options:
        alias = r["variant"].split("=")[0]
        key = (r["subject"], alias, r["endpoint"])
        require(
            key not in seen
            and alias in audit["decisions"]
            and r["subject"] in gold
            and r["endpoint"] in ("pfs", "s1", "s2"),
            "Invalid comparison keys",
        )
        seen.add(key)
        changes[alias + "." + r["endpoint"]] += 1
    require(
        {k[1] for k in seen} == set(audit["changed_under_alternatives"]),
        "Incomplete alternative evidence",
    )

    def pair(row, prefix):
        return int(row[prefix + "_day"]), int(row[prefix + "_event"])

    counts = Counter()
    for s, r in data.items():
        expected = pair(gold[s], "pfs")
        native = pair(r, "native")
        dated = pair(r, "dated")
        counts["native_discrepancies"] += native != expected
        counts["dated_discrepancies"] += dated != expected
        counts["native_events"] += native[1]
        counts["dated_events"] += dated[1]
        counts["reference_events"] += expected[1]
        counts["corrected_by_dated_death"] += native != expected and dated == expected
        counts["introduced_by_dated_death"] += native == expected and dated != expected
        counts["persisting"] += native != expected and dated != expected
        prior = (
            r["therapy"] != ""
            and r["death"] != ""
            and int(r["therapy"]) < int(r["death"])
            and dated == (int(r["death"]), 1)
            and expected[1] == 0
            and gold[s]["pfs_reason"].startswith("censored_new_anticancer_tx")
        )
        counts["therapy_before_death"] += prior
        counts["unattributed_dated"] += dated != expected and not prior
        counts["missed_assessments"] += int(r["missed"])
        counts["untreated"] += int(r["asat"] == "0")
        counts["responses"] += int(r["response"])
        for k in (
            "missing_platinum",
            "tps_ge1_as_low",
            "tps_ne_as_low",
            "race_default",
            "country_default",
        ):
            counts[k] += int(r[k])
    # Fixed challenges are counted only when the gold result would detect the omission.
    probes = {
        "use_inclusive_day_as_elapsed": sum(
            pair(r, "dated") == pair(gold[s], "pfs")
            and int(r["dated_day"]) + 1 != int(gold[s]["pfs_day"])
            for s, r in data.items()
        ),
        "omit_observed_death": counts["corrected_by_dated_death"],
        "ignore_prior_therapy": counts["therapy_before_death"],
        "copy_primary_to_sensitivity1": sum(
            pair(r, "pfs") != pair(gold[s], "s1") for s, r in data.items()
        ),
        "copy_primary_to_sensitivity2": sum(
            pair(r, "pfs") != pair(gold[s], "s2") for s, r in data.items()
        ),
        "assume_all_treated": counts["untreated"],
    }
    return {
        "cohort": audit["cohort"],
        "day": audit["calendar_cut"],
        "subjects": len(gold),
        "audit_sha256": pin,
        "spec_hash": audit["spec_hash"],
        "pilot_revision": audit["pilot_revision"],
        "companion_values": len(fields) * len(gold),
        "companion_differences": sum(errors.values()),
        "recovery": audit["recovery"],
        "checked_dates": audit["checked_dates"],
        "datasets": audit["datasets"],
        "lab_rows": audit["datasets"]["LB"],
        "exposure_rows": audit["datasets"]["EX"],
        "probes": probes,
        "alternative_changes": dict(changes),
        **counts,
    }


def handoff(result, report, dest):
    """Expose only fields covered by a completed comparison, without the private project."""
    audit = frozen(result, report["audit_sha256"])
    require(report["companion_differences"] == 0, "Unverified analysis")
    records = _read_csv_rows((result / "comparisons.csv").read_bytes(), EXPECTED_COLS, "benchmark")
    dest.mkdir(parents=True)
    path = dest / "analysis.csv"
    with path.open("x", encoding="utf8", newline="") as stream:
        writer = csv.DictWriter(
            stream, fieldnames=[k for k in records[0] if k in EXPECTED_COLS], extrasaction="ignore"
        )
        writer.writeheader()
        writer.writerows(records)
    manifest = {
        k: audit[k]
        for k in (*IDENTITY_STR_FIELDS, "synthetic", "calendar_cut", "decisions", "pilot_revision")
    }
    manifest.update(
        purpose="Synthetic endpoint programming only. No confirmatory use.",
        role="pilot7_development",
        timing="Elapsed days from randomization. Zero is valid.",
        excluded="Upstream demographic defaults, strata and incomplete source summaries",
        audit_sha256=report["audit_sha256"],
        sha256={"analysis.csv": sha(path)},
    )
    (dest / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf8")


def summary(cuts, audit):
    links = json.loads(Path(__file__).with_name("findings.json").read_bytes())
    require(links.keys() == audit["findings"].keys(), "Finding register changed")
    for key, link in links.items():
        link["upstream_status"] = audit["findings"][key]
        link["evidence"] = (
            {f"{c['cohort']}/{c['day']}": c[link["measure"]] for c in cuts}
            if "measure" in link
            else {}
        )
        link["decision_context"] = {
            alias: audit["decisions"][alias] for alias in link.get("decisions", [])
        }
    coverage = {}
    for cohort in sorted({c["cohort"] for c in cuts}):
        timeline = sorted([c for c in cuts if c["cohort"] == cohort], key=lambda c: c["day"])
        first = {
            key: next((c["day"] for c in timeline if c["probes"][key]), None)
            for key in timeline[0]["probes"]
        }
        coverage[cohort] = {
            "first_detected": first,
            "cumulative": {
                str(c["day"]): sum(day is not None and day <= c["day"] for day in first.values())
                for c in timeline
            },
        }
    return {
        "synthetic": True,
        "status": "development only",
        "pilot_revision": audit["pilot_revision"],
        "cuts": cuts,
        "coverage": coverage,
        "findings": links,
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("project", type=Path)
    parser.add_argument("qc", type=Path)
    parser.add_argument("audit_sha256", help="Digest recorded before QC access")
    args = parser.parse_args()
    print(json.dumps(compare(args.project, args.qc, args.audit_sha256), indent=2))
