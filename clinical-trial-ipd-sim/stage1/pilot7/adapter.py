"""Map one sealed synthetic programming cut to Pilot 7's extracted KN189 groups."""

import argparse
import csv
import json
import re
import sys
import tarfile
import xml.etree.ElementTree as ET
from collections import Counter, defaultdict
from datetime import date, timedelta
from pathlib import Path

# Share the same source checks and numeric normalization as the Stage 1 exporter.
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "yamaa"))
from export import check, digest, prepare, read_leaf

REV = "2f0ae474bb5774146386451091044de8e92abb1f"
SPEC_HASH = "e8b70e7ef6275ab6b07a1cc9a3503a68099712e24731794963598a5e8a2d39f3"
COMPACT_HASH = "6ab21e3cf093d49ac7326cac4be5abd02c5cfede3f9a1f44bb643ebafcc0bc92"
ODM_HASH = "117ea37baebfd640aa9a436528bb66336946e6db3213404769898f9b47955ec8"
RULE_HASH = "9714f6396931a5749ef38965d7a3587e4b71ca585f469f03ddc3f1dc9cfeee57"
ORIGIN = date(2000, 1, 1)
STUDY = "NCT02578680"
PREFIX = [
    "STUDYID",
    "USUBJID",
    "SRCSEQ",
    "EVENTOID",
    "EVENTREP",
    "GROUPOID",
    "GROUPREP",
    "VISIT",
    "VISITNUM",
]
BICR = "CT/MRI (RECIST 1.1, BICR)"
OPTIONS = {
    "DEC.THERAPY": ("therapy_first", "death_overrides"),
    "DEC.TIE": ("event_first", "therapy_first"),
    "DEC.NE": ("inadequate", "missed_only"),
}


def pin(pilot, dest):
    """Read only the pinned metadata. Do not run scripts from another checkout."""
    root = pilot / "kn189"
    specs = root / "spec/yamaa/resolved"
    items = [specs / "project.yaml", *sorted(specs.glob("*/*.yaml"))]
    contents = {
        f.relative_to(root).as_posix(): f.read_bytes().replace(b"\r\n", b"\n") for f in items
    }
    offline = root / "stage1-headers.json"
    if offline.exists():
        metadata = json.loads(offline.read_bytes())
    else:
        findings = (root / "spec/review/findings.json").read_bytes().replace(b"\r\n", b"\n")
        check(
            digest(b"".join(contents.values()) + findings) == SPEC_HASH,
            "Unexpected Pilot 7 specs or findings",
        )
        metadata = {
            "groups": group_headers(root / "data/odm/kn189_odm.tar.gz"),
            "findings": [
                {name: f[name] for name in ("id", "status")}
                for f in json.loads(findings)["findings"]
            ],
        }
    contents["LICENSE"] = (root / "LICENSE").read_bytes().replace(b"\r\n", b"\n")
    hashes = {name: digest(data) for name, data in contents.items()}
    check(
        digest(json.dumps([hashes, metadata], sort_keys=True).encode()) == COMPACT_HASH,
        "Pilot 7 files differ from the pinned specification and metadata subset",
    )
    for name, content in contents.items():
        target = dest / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(content)
    return metadata["groups"], metadata["findings"]


def group_headers(archive):
    check(digest(archive.read_bytes()) == ODM_HASH, "Unexpected KN189 ODM archive")
    groups = {}
    with tarfile.open(archive, "r:gz") as tar:
        member = next(m for m in tar if Path(m.name).name == "odm.xml")
        with tar.extractfile(member) as stream:
            for _, element in ET.iterparse(stream):
                if element.tag.endswith("ItemGroupDef") and element.get("OID", "").startswith(
                    "IG."
                ):
                    group = element.get("OID").split(".")[-1]
                    groups[group] = PREFIX + [
                        child.get("ItemOID").split(".")[-1]
                        for child in element
                        if child.tag.endswith("ItemRef")
                    ]
                if element.tag.endswith("MetaDataVersion"):
                    break
    check(len(groups) == 22, "Unexpected group inventory")
    return groups


def snapshot(pilot, out):
    """Prepare only the pinned executable YAML, license, header fields and issue IDs/status."""
    check(
        not out.exists() and not out.resolve().is_relative_to(pilot.resolve()),
        "Use a fresh snapshot folder outside Pilot 7",
    )
    dest = out / "kn189"
    groups, findings = pin(pilot, dest)
    (dest / "stage1-headers.json").write_text(
        json.dumps({"groups": groups, "findings": findings}, indent=2) + "\n", encoding="utf8"
    )


def read_csv(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


def write_csv(path, fields, records):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="") as stream:
        w = csv.DictWriter(stream, fieldnames=fields)
        w.writeheader()
        w.writerows(records)


def load_cut(leaf, work):
    m, sem, reg, files = read_leaf(leaf)
    check(
        m["protocol_version"] == "189-12_2022-05-31"
        and digest(json.dumps(reg["rules"], sort_keys=True).encode()) == RULE_HASH,
        "Review changed protocol or analysis rules",
    )
    check(reg["decisions"].keys() == OPTIONS.keys(), "Unknown review scope")
    for alias, (selected, _) in OPTIONS.items():
        decision = reg["decisions"][alias]
        check(
            decision["selected"] == selected and decision["status"] in ("resolved", "provisional"),
            "Full benchmark requires a reviewed working selection",
        )
    prepare(work, sem, files, m["calendar_cut"])
    grouped = defaultdict(list)
    for f in sorted(work.glob("*.csv")):
        for r in read_csv(f):
            check(
                re.fullmatch("[a-f0-9]{24}", r["subject"])
                and re.fullmatch("[a-f0-9]{24}", r["event_id"]),
                "Use only opaque synthetic event and subject identifiers",
            )
            grouped[r["subject"]].append(r)
    return m, reg, grouped


def project(grouped, groups, base):
    """The RE endpoint group stays empty. Missing evidence stays missing."""
    rows = defaultdict(list)
    lineage = []
    skipped = Counter()
    missed = []
    suffixes = set()
    for sid, events in sorted(grouped.items()):
        # DM requires a numeric SUBJID of at most 12 digits. Retain the full opaque key.
        suffix = f"{int(sid, 16) % 10**12:012d}"
        check(suffix not in suffixes, "Numeric SUBJID collision")
        suffixes.add(suffix)
        subject = f"{sid}-{suffix}"
        baseline = {
            e["concept"]: e
            for e in events
            if e["concept"]
            in {
                "RANDOMIZATION.DAY",
                "DEMOGRAPHICS.AGE",
                "DEMOGRAPHICS.SEX",
                "RANDOMIZATION.ARM",
                "HISTORY.SMOKING",
                "BIOMARKER.PDL1TPS",
                "PERFORMANCE.ECOG",
                "THERAPY.PLATINUM",
            }
        }
        check(
            len(baseline) == 8 and all(e["day"] == "0" for e in baseline.values()),
            "Missing or late baseline inputs",
        )
        values = {k: e["value"] for k, e in baseline.items()}
        seq = Counter()

        def add(group, *sources, seq=seq, subject=subject, sid=sid, **items):
            seq[group] += 1
            day = int(sources[0]["day"])
            row = dict(
                zip(
                    PREFIX,
                    [
                        STUDY,
                        subject,
                        seq[group],
                        f"SE.{STUDY}.D{day}",
                        1,
                        f"IG.{STUDY}.{group}",
                        seq[group],
                        f"Day {day}",
                        day + 1,
                    ],
                    strict=True,
                )
            )
            row.update(items)
            rows[group].append(row)
            for e in sources:
                lineage.append([sid, e["event_id"], subject, group, seq[group], e["concept"]])

        rand = baseline["RANDOMIZATION.DAY"]
        entry = int(rand["value"])
        start = ORIGIN + timedelta(days=entry)
        arm = values["RANDOMIZATION.ARM"]
        add(
            "DM",
            rand,
            baseline["RANDOMIZATION.ARM"],
            baseline["DEMOGRAPHICS.AGE"],
            baseline["DEMOGRAPHICS.SEX"],
            AGE=values["DEMOGRAPHICS.AGE"],
            AGEU="YEARS",
            SEX=values["DEMOGRAPHICS.SEX"],
            ARM=arm,
            ARMCD="PEMBRO" if arm == "experimental" else "PLACEBO",
            DMDTC=start,
        )
        add(
            "DS",
            rand,
            DSDECOD="RANDOMIZED",
            DSCAT="PROTOCOL MILESTONE",
            DSTERM="RANDOMIZED",
            DSSTDTC=start,
            DSDTC=start,
            DSDY=1,
        )
        add(
            "DC",
            baseline["HISTORY.SMOKING"],
            baseline["BIOMARKER.PDL1TPS"],
            DCDTC=start,
            SMOKING=values["HISTORY.SMOKING"],
            PDL1_TPS=values["BIOMARKER.PDL1TPS"],
        )
        add(
            "PS",
            baseline["PERFORMANCE.ECOG"],
            PSDTC=start,
            PSDY=1,
            ECOG_PS=values["PERFORMANCE.ECOG"],
        )
        for e in sorted(events, key=lambda r: (int(r["day"]), r["concept"], int(r["occurrence"]))):
            c, v, day = e["concept"], e["value"], int(e["day"])
            dt = start + timedelta(days=day)
            if c in baseline:
                continue
            if c.startswith("EXPOSURE."):
                drug = {
                    "EXPOSURE.STUDY": "Saline placebo" if v == "SALINE" else "Pembrolizumab",
                    "EXPOSURE.PEMETREXED": "Pemetrexed",
                    "EXPOSURE.PLATINUM.DOSE": {"CIS": "Cisplatin", "CARBO": "Carboplatin"}[
                        values["THERAPY.PLATINUM"]
                    ],
                    "EXPOSURE.CROSSOVER": "Pembrolizumab",
                    "EXPOSURE.CROSS.DOSE": "Pembrolizumab",
                }[c]
                dose = {"SALINE": "", "PEMBRO_200MG": "200"}.get(v, v)
                add(
                    "EX",
                    e,
                    EXTRT=drug,
                    EXDOSE=dose,
                    EXDOSU="mg" if dose else "",
                    EXDTC=dt,
                    EXDY=day + 1,
                )
            elif c == "TUMOR.BICR":
                if v == "MISSED":
                    missed.append({"USUBJID": subject, "scheduled": dt, "event_id": e["event_id"]})
                else:
                    add("RS", e, RSDTC=dt, RSDY=day + 1, RSMETHOD=BICR, OVRLRESP=v)
            elif c == "THERAPY.NEW":
                check(v == "TRUE", "Unexpected new therapy code")
                add("TT", e, TTSTDTC=dt, TTCAT="POSTSTUDY ANTICANCER")
            elif c in ("THERAPY.STOP", "SURVIVAL.STATUS"):
                code = {
                    "AE": "ADVERSE EVENT",
                    "PD": "PROGRESSIVE DISEASE",
                    "NEVER_TREATED": "NEVER TREATED",
                    "LOST": "LOST TO FOLLOW-UP",
                    "DEATH": "DEATH",
                }[v]
                add(
                    "DS",
                    e,
                    DSDECOD=code,
                    DSTERM=code,
                    DSCAT="DISPOSITION EVENT" if c == "SURVIVAL.STATUS" else "TREATMENT STOP",
                    DSDTC=dt,
                    DSSTDTC=dt,
                    DSDY=day + 1,
                )
            elif c == "RENAL.CLEARANCE":
                add("LB_CHEM", e, LBDTC=dt, LBDY=day + 1, CRCL=v)
            elif c in ("LAB.ANC.NADIR", "LAB.ANC.BASELINE"):
                add("LB_HEM", e, LBDTC=dt, LBDY=day + 1, ANC=v)
            elif c == "ADVERSE.INTOLERANCE":
                add("AE", e, AETERM=v, AEDTC=dt, AEDY=day + 1, AESTDTC=dt, AESEQ=seq["AE"] + 1)
            else:
                skipped[c] += 1
    target = base / "data/odm/extracted"
    for group, fields in groups.items():
        write_csv(target / (group.lower() + ".csv"), fields, rows[group])
    write_csv(base / "missed.csv", ["USUBJID", "scheduled", "event_id"], missed)
    fields = ["subject", "event_id", "USUBJID", "group", "SRCSEQ", "concept"]
    write_csv(base / "lineage.csv", fields, (dict(zip(fields, v, strict=True)) for v in lineage))
    return {
        "groups": {k: len(v) for k, v in rows.items()},
        "missed": len(missed),
        "outside_mapping": dict(skipped),
    }


if __name__ == "__main__":
    parser = argparse.ArgumentParser(
        description="Extract the Pilot 7 benchmark dependency without any subject data"
    )
    parser.add_argument("pilot", type=Path)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    snapshot(args.pilot, args.out)
