"""Standalone independent reviewer CLI comparing ADaM results against a Stage 1 QC leaf."""

from __future__ import annotations

import argparse
import csv
import hashlib
import io
import json
import re
import sys
from collections import Counter
from decimal import Decimal
from pathlib import Path

IDENTITY_STR_FIELDS = (
    "run_id",
    "study",
    "protocol_version",
    "model_version",
    "cohort",
    "schema_version",
    "registry_version",
)
EXPECTED_PARAMS = ("OS", "PFS", "PFSSENS1", "PFSSENS2")
PARAM_FIELDS: dict[str, tuple[str, str, str | None]] = {
    "OS": ("os_day", "os_event", None),
    "PFS": ("pfs_day", "pfs_event", "pfs_reason"),
    "PFSSENS1": ("s1_day", "s1_event", "s1_reason"),
    "PFSSENS2": ("s2_day", "s2_event", "s2_reason"),
}
EXPECTED_COLS = frozenset(
    {
        "subject",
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
    }
)
ADSL_COLS = frozenset({"STUDYID", "USUBJID", "TRT01P", "ITTFL", "SAFFL", "CUTOFF"})
ADTTE_COLS = frozenset({"STUDYID", "USUBJID", "PARAMCD", "AVAL", "CNSR", "EVNTDESC"})
RESPONSE = {
    "R_PR_CONFIRMED": "response",
    "R_PR_FIRST": "first_response",
    "R_DOR_DAYS": "dor_days",
    "R_DOR_EVENT": "dor_event",
}
OUTPUT_FILES = ("adsl.csv", "adtte.csv", "ttebase.csv")

_NONNEG_NUM_RE = re.compile(r"(?:0|[1-9][0-9]*)(?:\.[0-9]+)?")
_BINARY_RE = re.compile(r"[01](?:\.0+)?")


def _sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _read_bytes(path: Path, label: str) -> bytes:
    if not path.is_file() or path.is_symlink():
        raise ValueError(f"Missing or non-regular required file: {label}")
    try:
        return path.read_bytes()
    except OSError as exc:
        raise ValueError(f"Unable to read {label}") from exc


def _strict_object_pairs(pairs: list[tuple[str, object]]) -> dict[str, object]:
    obj: dict[str, object] = {}
    for key, value in pairs:
        if key in obj:
            raise ValueError("Duplicate key in JSON object")
        obj[key] = value
    return obj


def _load_json_object(path: Path, label: str) -> dict[str, object]:
    raw = _read_bytes(path, label)
    try:
        data = json.loads(raw.decode("utf-8"), object_pairs_hook=_strict_object_pairs)
    except (UnicodeDecodeError, json.JSONDecodeError, ValueError) as exc:
        raise ValueError(f"Invalid JSON in {label}") from exc
    if not isinstance(data, dict) or not data:
        raise ValueError(f"Expected JSON object in {label}")
    return data


def _read_csv_rows(
    raw: bytes, required: frozenset[str], label: str
) -> list[dict[str, str]]:
    try:
        reader = csv.reader(io.StringIO(raw.decode("utf-8-sig"), newline=""))
        header = next(reader, None)
        if not header:
            raise ValueError(f"Empty CSV: {label}")
        if len(header) != len(set(header)):
            raise ValueError(f"Duplicate columns in {label}")
        missing = sorted(required - set(header))
        if missing:
            raise ValueError(
                f"Missing required columns in {label}: {', '.join(missing)}"
            )
        width = len(header)
        rows: list[dict[str, str]] = []
        for row in reader:
            if len(row) != width:
                raise ValueError(f"Malformed CSV row width in {label}")
            rows.append(dict(zip(header, row)))
        return rows
    except (UnicodeDecodeError, csv.Error) as exc:
        raise ValueError(f"Invalid CSV in {label}") from exc


def _parse_nonneg_number(raw: str, field: str, label: str) -> Decimal:
    if not _NONNEG_NUM_RE.fullmatch(raw):
        raise ValueError(f"Invalid non-negative numeric {field} in {label}")
    return Decimal(raw)


def _parse_binary(raw: str, field: str, label: str) -> int:
    if not _BINARY_RE.fullmatch(raw):
        raise ValueError(f"Invalid binary {field} in {label}")
    return int(raw[0])


def _parse_yn(raw: str, field: str, label: str) -> str:
    if raw not in ("Y", "N"):
        raise ValueError(f"Invalid Y/N flag {field} in {label}")
    return raw


def _verify_qc_leaf(qc: Path) -> tuple[dict[str, object], bytes]:
    if not qc.is_dir():
        raise ValueError("QC leaf path is not a directory")
    try:
        entries = list(qc.iterdir())
    except OSError as exc:
        raise ValueError("Unable to list QC leaf directory") from exc
    if not any(
        e.name == "manifest.json" and e.is_file() and not e.is_symlink()
        for e in entries
    ):
        raise ValueError("Missing QC manifest.json")
    manifest = _load_json_object(qc / "manifest.json", "QC manifest.json")

    if manifest.get("role") != "qc":
        raise ValueError("QC manifest role must be 'qc'")
    if manifest.get("synthetic") is not True:
        raise ValueError("QC manifest 'synthetic' must be true")
    if manifest.get("registry_check") != "PASS":
        raise ValueError("QC manifest registry_check must be 'PASS'")

    sha_map = manifest.get("sha256")
    if not isinstance(sha_map, dict) or "expected.csv" not in sha_map:
        raise ValueError("QC manifest sha256 must be a map containing expected.csv")

    other = [e for e in entries if e.name != "manifest.json"]
    if not other or any(e.is_dir() or e.is_symlink() or not e.is_file() for e in other):
        raise ValueError(
            "QC leaf must contain only regular files alongside manifest.json"
        )

    disk_files = {e.name: e for e in other}
    if set(disk_files) != set(sha_map):
        raise ValueError("QC leaf files do not match manifest.json sha256 entries")

    expected_bytes: bytes | None = None
    for name, expected_hash in sha_map.items():
        if not isinstance(expected_hash, str) or len(expected_hash) != 64:
            raise ValueError(f"Invalid sha256 digest for {name} in QC manifest.json")
        raw = _read_bytes(disk_files[name], f"QC {name}")
        if _sha256_bytes(raw) != expected_hash:
            raise ValueError(f"SHA-256 mismatch for QC file {name}")
        if name == "expected.csv":
            expected_bytes = raw

    assert expected_bytes is not None
    return manifest, expected_bytes


def _verify_results_audit(
    results: Path, qc_manifest: dict[str, object], *, candidate=False
) -> tuple[dict[str, object], dict[str, bytes]]:
    if not results.is_dir():
        raise ValueError("Results path is not a directory")
    try:
        disk_files = {
            e.name: e for e in results.iterdir() if e.is_file() and not e.is_symlink()
        }
    except OSError as exc:
        raise ValueError("Unable to list RESULTS directory") from exc
    if "audit.json" not in disk_files:
        raise ValueError("Missing RESULTS/audit.json")
    audit = _load_json_object(disk_files["audit.json"], "RESULTS/audit.json")

    for field in IDENTITY_STR_FIELDS:
        qc_val, res_val = qc_manifest.get(field), audit.get(field)
        if not isinstance(qc_val, str) or not qc_val.strip():
            raise ValueError(f"Invalid or missing '{field}' in QC manifest.json")
        if not isinstance(res_val, str) or not res_val.strip():
            raise ValueError(f"Invalid or missing '{field}' in RESULTS/audit.json")
        if res_val != qc_val:
            raise ValueError(f"Run/cut identity mismatch on '{field}'")

    qc_cut, res_cut = qc_manifest.get("calendar_cut"), audit.get("calendar_cut")
    if type(qc_cut) is not int or qc_cut < 0:
        raise ValueError("Invalid or missing 'calendar_cut' in QC manifest.json")
    if type(res_cut) is not int or res_cut < 0:
        raise ValueError("Invalid or missing 'calendar_cut' in RESULTS/audit.json")
    if res_cut != qc_cut:
        raise ValueError("Run/cut identity mismatch on 'calendar_cut'")

    if audit.get("synthetic") is not True:
        raise ValueError("RESULTS/audit.json 'synthetic' must be true")
    if candidate:
        if "=" not in str(audit.get("variant")):
            raise ValueError("Expected a competing interpretation")
    elif audit.get("variant") != "selected":
        raise ValueError("RESULTS/audit.json variant must be 'selected'")
    if audit.get("execution") != "succeeded" or audit.get("blocked") != []:
        raise ValueError("A complete executed project is required")
    if "source_sha256" in qc_manifest and qc_manifest["source_sha256"] != audit.get(
        "source_sha256"
    ):
        raise ValueError("Programming inputs differ from QC source hashes")

    params = audit.get("parameters")
    if not isinstance(params, list) or not all(isinstance(p, str) for p in params):
        raise ValueError(
            "RESULTS/audit.json parameters must be a list of PARAMCD strings"
        )
    if len(params) != len(set(params)):
        raise ValueError("Duplicate parameters in RESULTS/audit.json")
    if set(params) != set(EXPECTED_PARAMS):
        raise ValueError(
            "RESULTS/audit.json parameters must be exactly OS, PFS, PFSSENS1, PFSSENS2"
        )

    sha_map = audit.get("sha256")
    if not isinstance(sha_map, dict) or not sha_map:
        raise ValueError("Invalid sha256 map in RESULTS/audit.json")

    # A frozen result includes its executable specifications, inputs and intermediate outputs.
    files = {
        p.relative_to(results).as_posix(): p
        for p in results.rglob("*")
        if p.is_file() and not p.is_symlink()
    }
    if (
        files.keys() - {"audit.json"} != sha_map.keys()
        or not set(OUTPUT_FILES) <= sha_map.keys()
    ):
        raise ValueError("Unexpected or missing files in frozen project")
    verified: dict[str, bytes] = {}
    for name in sha_map:
        expected_hash = sha_map.get(name)
        if not isinstance(expected_hash, str) or len(expected_hash) != 64:
            raise ValueError(
                f"Missing or invalid sha256 entry for {name} in RESULTS/audit.json"
            )
        raw = _read_bytes(files[name], f"RESULTS/{name}")
        if _sha256_bytes(raw) != expected_hash:
            raise ValueError(f"SHA-256 mismatch for RESULTS/{name}")
        if name in OUTPUT_FILES:
            verified[name] = raw

    return audit, verified


def _index_by_subject(
    rows: list[dict[str, str]],
    key_col: str,
    label: str,
    *,
    require_nonempty: bool = False,
) -> dict[str, dict[str, str]]:
    if require_nonempty and not rows:
        raise ValueError(f"{label} has no subject rows")
    indexed: dict[str, dict[str, str]] = {}
    dup_count = 0
    for row in rows:
        subj = row[key_col]
        if not subj.strip():
            raise ValueError(f"Empty {key_col} in {label}")
        if subj in indexed:
            dup_count += 1
        else:
            indexed[subj] = row
    if dup_count:
        raise ValueError(f"Duplicate {key_col} rows in {label} ({dup_count})")
    return indexed


def _index_adtte(
    rows: list[dict[str, str]],
) -> tuple[dict[tuple[str, str], dict[str, str]], set[str]]:
    expected_set = set(EXPECTED_PARAMS)
    indexed: dict[tuple[str, str], dict[str, str]] = {}
    subjects: set[str] = set()
    dup_count = 0
    extra_param_count = 0
    for row in rows:
        subj, param = row["USUBJID"], row["PARAMCD"]
        if not subj.strip():
            raise ValueError("Empty USUBJID in RESULTS/adtte.csv")
        if param not in expected_set:
            extra_param_count += 1
            continue
        subjects.add(subj)
        key = (subj, param)
        if key in indexed:
            dup_count += 1
        else:
            indexed[key] = row
    if extra_param_count:
        raise ValueError(
            f"Unexpected PARAMCD rows in RESULTS/adtte.csv ({extra_param_count})"
        )
    if dup_count:
        raise ValueError(
            f"Duplicate (USUBJID, PARAMCD) rows in RESULTS/adtte.csv ({dup_count})"
        )
    return indexed, subjects


def compare(
    results: Path, qc: Path, candidate: Path | None = None
) -> dict[str, object]:
    """Verify RESULTS against a sealed QC leaf. Return summary counts or raise ValueError."""
    qc_manifest, expected_bytes = _verify_qc_leaf(Path(qc))
    audit, verified = _verify_results_audit(Path(results), qc_manifest)

    expected = _index_by_subject(
        _read_csv_rows(expected_bytes, EXPECTED_COLS, "QC expected.csv"),
        "subject",
        "QC expected.csv",
        require_nonempty=True,
    )
    adsl = _index_by_subject(
        _read_csv_rows(verified["adsl.csv"], ADSL_COLS, "RESULTS/adsl.csv"),
        "USUBJID",
        "RESULTS/adsl.csv",
    )
    adtte, adtte_subjects = _index_adtte(
        _read_csv_rows(verified["adtte.csv"], ADTTE_COLS, "RESULTS/adtte.csv")
    )
    base = _index_by_subject(
        _read_csv_rows(
            verified["ttebase.csv"],
            frozenset({"STUDYID", "USUBJID", *RESPONSE}),
            "RESULTS/ttebase.csv",
        ),
        "USUBJID",
        "RESULTS/ttebase.csv",
    )

    exp_subjects = set(expected)
    for label, seen in (
        ("RESULTS/adsl.csv", set(adsl)),
        ("RESULTS/adtte.csv", adtte_subjects),
        ("RESULTS/ttebase.csv", set(base)),
    ):
        if seen != exp_subjects:
            missing, extra = len(exp_subjects - seen), len(seen - exp_subjects)
            raise ValueError(
                f"Subject mismatch in {label} ({missing} missing, {extra} extra)"
            )

    missing_params = sum(
        1
        for subj in expected
        for param in EXPECTED_PARAMS
        if (subj, param) not in adtte
    )
    if missing_params:
        raise ValueError(
            f"Missing required parameter rows in RESULTS/adtte.csv ({missing_params})"
        )

    study = str(audit["study"])
    comparisons = 0
    differences = 0
    mismatch_counts: Counter[str] = Counter()

    def check_equal(category: str, actual: object, target: object) -> None:
        nonlocal comparisons, differences
        comparisons += 1
        if actual != target:
            differences += 1
            mismatch_counts[category] += 1

    for subj, exp_row in expected.items():
        if not exp_row["randomized_arm"].strip():
            raise ValueError("Empty randomized_arm in QC expected.csv")
        exp_itt = (
            "Y" if _parse_binary(exp_row["itt"], "itt", "QC expected.csv") == 1 else "N"
        )
        exp_saf = (
            "Y"
            if _parse_binary(exp_row["asat"], "asat", "QC expected.csv") == 1
            else "N"
        )
        exp_cutoff = _parse_nonneg_number(
            exp_row["cutoff"], "cutoff", "QC expected.csv"
        )

        adsl_row = adsl[subj]
        check_equal("adsl.STUDYID", adsl_row["STUDYID"], study)
        check_equal("adsl.TRT01P", adsl_row["TRT01P"], exp_row["randomized_arm"])
        check_equal(
            "adsl.ITTFL",
            _parse_yn(adsl_row["ITTFL"], "ITTFL", "RESULTS/adsl.csv"),
            exp_itt,
        )
        check_equal(
            "adsl.SAFFL",
            _parse_yn(adsl_row["SAFFL"], "SAFFL", "RESULTS/adsl.csv"),
            exp_saf,
        )
        check_equal(
            "adsl.CUTOFF",
            _parse_nonneg_number(adsl_row["CUTOFF"], "CUTOFF", "RESULTS/adsl.csv"),
            exp_cutoff,
        )

        check_equal("ttebase.STUDYID", base[subj]["STUDYID"], study)
        for col, field in RESPONSE.items():
            # Exact integers or a blank. Absence must never compare equal to day zero.
            check_equal("ttebase." + col, base[subj][col], exp_row[field])

        for param, (day_col, event_col, reason_col) in PARAM_FIELDS.items():
            exp_day = _parse_nonneg_number(exp_row[day_col], day_col, "QC expected.csv")
            exp_cnsr = 1 - _parse_binary(
                exp_row[event_col], event_col, "QC expected.csv"
            )
            adtte_row = adtte[(subj, param)]

            check_equal(f"adtte.{param}.STUDYID", adtte_row["STUDYID"], study)
            check_equal(
                f"adtte.{param}.AVAL",
                _parse_nonneg_number(adtte_row["AVAL"], "AVAL", "RESULTS/adtte.csv"),
                exp_day,
            )
            check_equal(
                f"adtte.{param}.CNSR",
                _parse_binary(adtte_row["CNSR"], "CNSR", "RESULTS/adtte.csv"),
                exp_cnsr,
            )
            if reason_col is not None:
                if not exp_row[reason_col].strip():
                    raise ValueError(f"Empty {reason_col} in QC expected.csv")
                check_equal(
                    f"adtte.{param}.EVNTDESC",
                    adtte_row["EVNTDESC"],
                    exp_row[reason_col],
                )

    if differences:
        detail = ", ".join(f"{k}={v}" for k, v in sorted(mismatch_counts.items()))
        raise ValueError(
            f"Comparison failed with {differences} difference(s) across "
            f"{comparisons} comparisons ({detail})"
        )

    summary = {
        "status": "PASS",
        "study": study,
        "run_id": audit["run_id"],
        "protocol_version": audit["protocol_version"],
        "model_version": audit["model_version"],
        "cohort": audit["cohort"],
        "calendar_cut": audit["calendar_cut"],
        "synthetic": True,
        "variant": audit["variant"],
        "inputs_bound": "source_sha256" in qc_manifest,
        "audit_sha256": _sha256_bytes((Path(results) / "audit.json").read_bytes()),
        "parameters": list(EXPECTED_PARAMS),
        "subjects": len(expected),
        "adsl_rows": len(adsl),
        "adtte_rows": len(adtte),
        "comparisons": comparisons,
        "differences": differences,
    }
    if candidate is not None:
        # Only the selected interpretation is checked against the independent oracle.
        alternative, data = _verify_results_audit(candidate, audit, candidate=True)
        if not audit.get("source_sha256") or verified["adsl.csv"] != data["adsl.csv"]:
            raise ValueError("Comparison requires identical inputs and populations")
        other, _ = _index_adtte(
            _read_csv_rows(data["adtte.csv"], ADTTE_COLS, "candidate ADTTE")
        )
        if other.keys() != adtte.keys():
            raise ValueError("Candidate uses different subject or parameter keys")
        counts = {}
        for param in EXPECTED_PARAMS:
            pairs = [(a, other[key]) for key, a in adtte.items() if key[1] == param]
            counts[param] = {
                "changed": sum(
                    any(a[k] != b[k] for k in ("AVAL", "CNSR", "EVNTDESC"))
                    for a, b in pairs
                ),
                "day_changed": sum(a["AVAL"] != b["AVAL"] for a, b in pairs),
                "censor_changed": sum(a["CNSR"] != b["CNSR"] for a, b in pairs),
                "reason_changed": sum(a["EVNTDESC"] != b["EVNTDESC"] for a, b in pairs),
            }
        summary["comparison"] = {
            "variant": alternative["variant"],
            "changes_vs_selected": counts,
        }
    return summary


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Verify independent ADaM RESULTS against a sealed Stage 1 QC leaf."
    )
    parser.add_argument(
        "results", type=Path, help="Path to independent RESULTS directory"
    )
    parser.add_argument("qc_leaf", type=Path, help="Path to sealed QC leaf directory")
    parser.add_argument(
        "--candidate",
        type=Path,
        help="Quantify changes in a separate competing specification",
    )
    parser.add_argument(
        "--report",
        type=Path,
        default=None,
        metavar="NEW.json",
        help="Write JSON summary to a new file path (fails if file already exists)",
    )
    args = parser.parse_args(argv)
    try:
        if args.report is not None and args.report.exists():
            raise ValueError("Report output path already exists")
        if args.report and any(
            args.report.resolve().is_relative_to(p.resolve())
            for p in (args.results, args.qc_leaf, args.candidate)
            if p
        ):
            raise ValueError("Write reports outside both projects and the QC leaf")
        summary = compare(args.results, args.qc_leaf, args.candidate)
        payload = json.dumps(summary, indent=2) + "\n"
        if args.report is not None:
            args.report.parent.mkdir(parents=True, exist_ok=True)
            with args.report.open("x", encoding="utf-8", newline="\n") as handle:
                handle.write(payload)
        sys.stdout.write(payload)
        return 0
    except (ValueError, OSError) as exc:
        msg = (
            str(exc)
            if isinstance(exc, ValueError)
            else f"I/O error: {type(exc).__name__}"
        )
        sys.stderr.write(f"ERROR: {msg}\n")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
