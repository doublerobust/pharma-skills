"""Run the pinned KN189 project on ONE synthetic programming cut without opening QC."""

import argparse
import json
import tempfile
from collections import defaultdict
from datetime import date
from pathlib import Path

import pyarrow as pa
import pyarrow.parquet as pq
import yamaa
import yaml
from adapter import (
    OPTIONS,
    ORIGIN,
    REV,
    SPEC_HASH,
    STUDY,
    check,
    digest,
    load_cut,
    pin,
    project,
    read_csv,
    write_csv,
)
from endpoints import derive

RESOLVED = "spec/yamaa/resolved"
TEMPLATE = "        template: '{STRAT1}|{STRAT2}|{STRAT3}'"
FIELDS = (
    "cutoff",
    "randomized_arm",
    "itt",
    "asat",
    "os_day",
    "os_event",
    "pfs_day",
    "pfs_event",
    "pfs_reason",
    "s1_day",
    "s1_event",
    "s1_reason",
    "s2_day",
    "s2_event",
    "s2_reason",
    "response",
    "first_response",
    "dor_days",
    "dor_event",
)


def require(result):
    if result.status != "succeeded":
        raise ValueError(
            "yamaa failed: " + str([x["message"] for x in result.issues.to_pylist()[:3]])
        )
    return result


def table(base, domain):
    section = "adam" if domain.startswith("ad") else "sdtm"
    return pq.read_table(base / f"data/{section}/{domain}-yamaa.parquet")


def run_project(base):
    path = base / RESOLVED / "project.yaml"
    package = yamaa.project(path)
    require(package.check())
    results = {}
    recovery = None
    for section in ("sdtm", "adam"):
        (base / "data" / section).mkdir(parents=True)
        run = package.run(section)
        if section == "adam" and run.status != "succeeded":
            problems = [
                x for x in run.issues.to_pylist() if x["condition"] != "producer_not_completed"
            ]
            if (
                len(problems) != 1
                or problems[0]["condition"] != "missing_input"
                or "reads STRAT2, which is missing" not in problems[0]["message"]
            ):
                require(run)
            # Narrow recovery only for the observed failure. Retain the original spec.
            spec = path.parent / "adam/adsl.yaml"
            text = spec.read_text(encoding="utf-8")
            check(text.count(TEMPLATE) == 1, "Check ADSL template before recovery")
            (base / "adsl.upstream.yaml").write_bytes(spec.read_bytes())
            spec.write_text(
                text.replace(TEMPLATE, TEMPLATE + "\n        missing: null"), encoding="utf-8"
            )
            recovery = {
                "finding": "DEC-STRATA",
                "condition": problems[0]["condition"],
                "message": problems[0]["message"],
                "change": "ADSL.STRATA str_template.missing = null",
            }
            package = yamaa.project(path)
            require(package.check())
            run = package.run(section)
        require(run).save()
        for ref in yaml.safe_load(path.read_bytes())[section]["specs"]:
            domain = Path(ref).stem
            results[domain.upper()] = pq.ParquetFile(
                base / f"data/{section}/{domain}-yamaa.parquet"
            ).metadata.num_rows
    check(len(results) == 27 and results["ZX"] == 0, "Unexpected scope or endpoint leakage")
    return results, recovery


def candidate(rows, adsl):
    result = {}
    for r in rows:
        key = r["USUBJID"]
        check(r["APPRFL"] == "N" and r["ANL01FL"] is None, "Unexpected primary or approval flag")
        if r["PARAMCD"] != "PFSCAND":
            check(r["AVAL"] is None and r["CNSR"] is None, "Source summary populated")
            continue
        check(key not in result and key in adsl and r["CNSR"] in (0, 1), "Unexpected PFSCAND keys")
        days = r["AVAL"] - 1
        check(
            (r["ADT"] - adsl[key]["RANDDT"]).days == days and days >= 0,
            "Inconsistent inclusive duration",
        )
        result[key] = (days, 1 - r["CNSR"])
    check(result.keys() == adsl.keys(), "Incomplete PFSCAND")
    return result


def disposition_dates(base, adsl):
    dates = defaultdict(dict)
    codes = {"DEATH": "death", "LOST TO FOLLOW-UP": "lost", "ADVERSE EVENT": "ae_stop"}
    for r in table(base, "ds").to_pylist():
        key = r["USUBJID"]
        if r["DSDECOD"] in codes:
            field = codes[r["DSDECOD"]]
            check(key in adsl and field not in dates[key], "Duplicate or unknown disposition")
            dates[key][field] = date.fromisoformat(r["DSSTDTC"])
    return dates


def check_observations(base, adsl, source):
    """Check source days against actual SDTM study days, including day zero."""
    linked = {
        (r["USUBJID"], r["group"], int(r["SRCSEQ"])): r["event_id"]
        for r in read_csv(base / "lineage.csv")
        if r["group"] not in ("DC", "DM")
    }
    events = {r["event_id"]: r for records in source.values() for r in records}
    seen = set()
    for domain, seq in [
        ("EX", "EXSEQ"),
        ("DS", "DSSEQ"),
        ("LB", "LBSPID"),
        ("RS", "RSSPID"),
        ("AE", "AESEQ"),
        ("XP", "XPSEQ"),
    ]:
        for r in table(base, domain.lower()).to_pylist():
            group = {"XP": "TT", "LB": "LB_" + str(r.get("LBCAT"))}.get(domain, domain)
            key = r["USUBJID"]
            eid = linked[key, group, int(r[seq])]
            event = events[eid]
            dt = date.fromisoformat(r[domain + ("DTC" if domain in ("RS", "LB") else "STDTC")])
            day = (dt - adsl[key]["RANDDT"]).days
            check(
                eid not in seen
                and day == int(event["day"])
                and (domain == "XP" or r[domain + "DY"] == day + 1),
                "Unstable identity or study-day mapping",
            )
            if domain == "LB":
                check(float(r["LBSTRESN"]) == float(event["value"]), "Lab result mapping changed")
            if domain == "RS":
                check(
                    r["RSSTRESC"] == event["value"] and r["RSEVAL"] == "INDEPENDENT ASSESSOR",
                    "Central assessment mapping changed",
                )
            if domain == "EX":
                dose = event["value"]
                if dose == "SALINE":
                    check(
                        r["EXTRT"] == "Saline placebo" and r["EXDOSE"] is None,
                        "Unexpected placebo dose",
                    )
                else:
                    check(
                        r["EXDOSE"] == float(200 if dose == "PEMBRO_200MG" else dose),
                        "Dose mapping changed",
                    )
            seen.add(eid)
    check(seen == {v for (_, g, _), v in linked.items() if g != "PS"}, "Unaccounted source records")
    return len(seen)


def evaluate(base, cut, source):
    # Neither the case crosswalk nor the R answer file is a programming input.
    subjects = table(base, "adsl")
    adsl = {r["USUBJID"]: r for r in subjects.to_pylist()}
    check(
        len(adsl) == subjects.num_rows == len(source)
        and {key.split("-")[0] for key in adsl} == source.keys(),
        "ADSL subject mismatch",
    )
    check(
        all(
            r["STUDYID"] == STUDY and r["APPRFL"] == "N" and r["DTHDT"] is None
            for r in adsl.values()
        ),
        "Unexpected ADSL provenance or approval",
    )
    checked = check_observations(base, adsl, source)
    dates = disposition_dates(base, adsl)
    raw = candidate(table(base, "adtte").to_pylist(), adsl)
    # Hold the entire ADTTE specification constant. Substitute only the observed
    # death input in memory. Never overwrite the Pilot 7 ADSL or ADTTE files.
    actual = [dates[s].get("death") for s in subjects["USUBJID"].to_pylist()]
    observed = subjects.set_column(
        subjects.schema.get_field_index("DTHDT"), "DTHDT", pa.array(actual, type=pa.date32())
    )
    result = require(yamaa.spec(base / RESOLVED / "adam/adtte.yaml").run(inputs={"ADSL": observed}))
    with_deaths = candidate(result.output.to_pylist(), adsl)
    assessments = defaultdict(list)
    for r in table(base, "adrs").to_pylist():
        check(r["PARAMCD"] == "OVRLRESP" and r["USUBJID"] in adsl, "Unexpected ADRS observation")
        assessments[r["USUBJID"]].append((r["ADT"], r["AVALC"]))
    for r in read_csv(base / "missed.csv"):
        check(r["USUBJID"] in adsl, "Missed visit without subject")
        assessments[r["USUBJID"]].append((date.fromisoformat(r["scheduled"]), "MISSED"))
    results = []
    variants = []
    seen = set()
    for key, a in adsl.items():
        sid = key.split("-")[0]
        entry = a["RANDDT"]
        cutoff = cut - (entry - ORIGIN).days
        scans = sorted(((dt - entry).days, status) for dt, status in assessments[key])
        days = {k: (dt - entry).days for k, dt in dates[key].items()}
        therapy = (a["NXTTRDT"] - entry).days if a["NXTTRDT"] else None
        death = days.get("death")
        lost = days.get("lost")
        stop = days.get("ae_stop")
        args = (cutoff, scans, death, lost, therapy, stop)
        check(
            all(
                0 <= d <= cutoff
                for d in [*days.values(), therapy, *[x[0] for x in scans]]
                if d is not None
            ),
            "Future or negative follow-up",
        )
        check(
            len({d for d, _ in scans}) == len(scans),
            "Need adjudication for repeated central assessments",
        )
        check(raw[key][0] <= cutoff and with_deaths[key][0] <= cutoff, "Candidate after cutoff")
        check(a["ITTFL"] in ("Y", "N") and a["SAFFL"] in ("Y", "N"), "Missing population flag")
        analysis = derive(*args)
        # All fields are derived from ADaM, SDTM and the schedule supplement.
        row = {
            "subject": sid,
            "cutoff": cutoff,
            "randomized_arm": a["TRT01P"],
            "itt": int(a["ITTFL"] == "Y"),
            "asat": int(a["SAFFL"] == "Y"),
            **analysis,
        }
        check(set(row) == {"subject", *FIELDS}, "Unexpected endpoint fields")
        row.update(
            native_day=raw[key][0],
            native_event=raw[key][1],
            dated_day=with_deaths[key][0],
            dated_event=with_deaths[key][1],
            death=death,
            therapy=therapy,
            missed=sum(v == "MISSED" for _, v in scans),
            missing_platinum=int(a["PLATIN"] is None),
            tps_ge1_as_low=int(a["PDL1"] == "GE1" and a["STRAT1"] == "TPS <1%"),
            tps_ne_as_low=int(a["PDL1"] == "NE" and a["STRAT1"] == "TPS <1%"),
            country_default=int(a["COUNTRY"] is None and a["REGIONUS"] == "N"),
            race_default=int(a["RACE"] is None and a["RACEGR1"] == "NON-WHITE"),
        )
        results.append(row)
        for alias, (_, opt) in OPTIONS.items():
            variant = alias + "=" + opt
            candidate_row = derive(*args, variant=variant)
            for prefix in ("pfs", "s1", "s2"):
                cols = [prefix + "_" + field for field in ("day", "event", "reason")]
                if any(candidate_row[c] != analysis[c] for c in cols):
                    variants.append(
                        {
                            "subject": sid,
                            "variant": variant,
                            "endpoint": prefix,
                            "day": candidate_row[cols[0]],
                            "event": candidate_row[cols[1]],
                            "reason": candidate_row[cols[2]],
                        }
                    )
                    seen.add(alias)
    write_csv(base / "comparisons.csv", results[0].keys(), results)
    write_csv(
        base / "alternatives.csv",
        ["subject", "variant", "endpoint", "day", "event", "reason"],
        variants,
    )
    return sorted(seen), checked


def build(pilot, leaf, destination):
    pilot, leaf, dest = (Path(p).resolve() for p in (pilot, leaf, destination))
    check(yamaa.__version__ == "1.0.0", "Requires yamaa 1.0.0")
    check(
        not dest.exists() and not dest.is_relative_to(pilot) and not dest.is_relative_to(leaf),
        "Use a fresh directory outside the upstream checkout and programming leaf",
    )
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=dest.parent) as tmp:
        base = Path(tmp) / "kn189"
        groups, findings = pin(pilot, base)
        m, reg, source = load_cut(leaf, Path(tmp) / "typed")
        mapping = project(source, groups, base)
        counts, recovery = run_project(base)
        changed, checked = evaluate(base, m["calendar_cut"], source)
        audit = {k: v for k, v in m.items() if k not in ("role", "sha256")}
        audit.update(
            role="pilot7",
            source_sha256=m["sha256"],
            pilot_revision=REV,
            spec_hash=SPEC_HASH,
            engine=yamaa.__version__,
            mapping=mapping,
            datasets=counts,
            recovery=recovery,
            checked_dates=checked,
            decisions=reg["decisions"],
            changed_under_alternatives=changed,
            findings={f["id"]: f["status"] for f in findings},
        )
        audit["sha256"] = {
            p.relative_to(base).as_posix(): digest(p.read_bytes())
            for p in sorted(base.rglob("*"))
            if p.is_file()
        }
        (base / "audit.json").write_text(json.dumps(audit, indent=2) + "\n", encoding="utf8")
        base.rename(dest)
    return audit


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("pilot", "leaf", "destination"):
        parser.add_argument(arg, type=Path)
    args = parser.parse_args()
    a = build(args.pilot, args.leaf, args.destination)
    print(a["cohort"], a["calendar_cut"], a["datasets"], a["recovery"])
