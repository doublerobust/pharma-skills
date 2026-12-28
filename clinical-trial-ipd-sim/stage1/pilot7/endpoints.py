"""Independent KEYNOTE-189 first-course efficacy endpoint derivation (Pilot 7)."""

from __future__ import annotations

from collections.abc import Sequence
from itertools import pairwise

VALID_VARIANTS = frozenset(
    {
        "selected",
        "DEC.THERAPY=therapy_first",
        "DEC.THERAPY=death_overrides",
        "DEC.NE=inadequate",
        "DEC.NE=missed_only",
        "DEC.TIE=event_first",
        "DEC.TIE=therapy_first",
    }
)


def _first(*values: int | None) -> int | None:
    present = [v for v in values if v is not None]
    return min(present) if present else None


def _last_through(days: Sequence[int], bound: int, fallback: int = 0) -> int:
    eligible = [d for d in days if d <= bound]
    return max(eligible) if eligible else fallback


def _count_between(days: Sequence[int], start: int, end: int) -> int:
    return sum(1 for d in days if start < d < end)


def _is_confirmed_pr(pr_days: Sequence[int], min_gap: int = 28) -> bool:
    # The registry checks consecutive PR observations, even on unscheduled visits.
    return any(b - a >= min_gap for a, b in pairwise(sorted(pr_days)))


def derive(
    cutoff: int,
    scans: Sequence[tuple[int, str]],
    death: int | None,
    lost: int | None,
    therapy: int | None,
    ae_stop: int | None,
    variant: str = "selected",
) -> dict[str, int | str | None]:
    """Derive OS, PFS, S1, S2, confirmed PR, and DOR endpoints for one subject."""
    if not isinstance(variant, str) or variant not in VALID_VARIANTS:
        raise ValueError(f"Unsupported variant: {variant!r}")

    death_overrides_tx = variant == "DEC.THERAPY=death_overrides"
    ne_missed_only = variant == "DEC.NE=missed_only"
    tie_therapy_first = variant == "DEC.TIE=therapy_first"

    # OS (pp89-92)
    os_day = _first(cutoff, death, lost)
    assert os_day is not None
    os_event = int(death is not None)

    # First-course BICR scan partitions
    pd_days = [day for day, value in scans if value == "PD"]
    adequate_days = [day for day, value in scans if value in ("SD", "PR")]
    pr_days = [day for day, value in scans if value == "PR"]
    gap_values = ("MISSED",) if ne_missed_only else ("NE", "MISSED")
    gap_days = [day for day, value in scans if value in gap_values]

    # Failure day and failure type (p91, Table 11)
    pd_day = _first(*pd_days)
    fail_day = _first(pd_day, death)
    if fail_day is None:
        fail_type: str | None = None
    elif pd_day is not None and death is not None and pd_day == death:
        fail_type = "pd_and_death"
    elif pd_day is not None and fail_day == pd_day:
        fail_type = "pd"
    else:
        fail_type = "death"

    # Primary PFS (Table 11 rows 2-4)
    pfs_tie = therapy is not None and death is not None and therapy == death == fail_day
    tx_before_fail = therapy is not None and (fail_day is None or therapy < fail_day)
    if death_overrides_tx and death is not None and death == fail_day:
        tx_before_fail = False
    pfs_new_tx = tx_before_fail or (tie_therapy_first and pfs_tie)

    if pfs_tie and not tie_therapy_first:
        pfs_event = 1
    elif pfs_new_tx:
        pfs_event = 0
    else:
        pfs_event = int(fail_day is not None)

    pfs_bound = _first(therapy, fail_day, cutoff)
    assert pfs_bound is not None
    pfs_last = _last_through(adequate_days, pfs_bound, fallback=0)
    pfs_day = fail_day if pfs_event else pfs_last
    assert pfs_day is not None

    if pfs_event:
        assert fail_type is not None
        pfs_reason = fail_type
    elif pfs_new_tx:
        pfs_reason = (
            "censored_new_anticancer_tx_baseline_only"
            if pfs_last == 0
            else "censored_new_anticancer_tx"
        )
    else:
        pfs_reason = "censored_baseline_only" if pfs_last == 0 else "censored_last_assessment"

    # Sensitivity 1: >=2 missed/inadequate assessments before PFS event (Table 11 row 4)
    s1_gap = bool(pfs_event) and _count_between(gap_days, pfs_last, pfs_day) >= 2
    s1_day = pfs_last if s1_gap else pfs_day
    s1_event = 0 if s1_gap else pfs_event
    s1_reason = f"censored_missed_assessments_before_{fail_type}" if s1_gap else pfs_reason

    # Sensitivity 2: new anticancer therapy and AE stop as events (Table 11 rows 1-2)
    s2_stop = therapy if pfs_new_tx else ae_stop
    s2_event = int(bool(pfs_event) or s2_stop is not None)
    if pfs_event:
        assert fail_type is not None
        s2_day, s2_reason = pfs_day, fail_type
    elif pfs_new_tx:
        assert s2_stop is not None
        s2_day, s2_reason = s2_stop, "new_anticancer_tx"
    elif ae_stop is not None:
        s2_day, s2_reason = ae_stop, "treatment_discontinuation"
    else:
        s2_day, s2_reason = pfs_last, pfs_reason

    # Confirmed PR and Duration of Response (pp64, 89-93)
    response = int(_is_confirmed_pr(pr_days, min_gap=28))
    first_response = min(pr_days) if response else None
    dor_end = fail_day if fail_day is not None else _last_through(adequate_days, cutoff, fallback=0)
    dor_days = (dor_end - first_response) if first_response is not None else None
    dor_event = int(fail_day is not None) if response else None

    return {
        "os_day": os_day,
        "os_event": os_event,
        "pfs_day": pfs_day,
        "pfs_event": pfs_event,
        "pfs_reason": pfs_reason,
        "s1_day": s1_day,
        "s1_event": s1_event,
        "s1_reason": s1_reason,
        "s2_day": s2_day,
        "s2_event": s2_event,
        "s2_reason": s2_reason,
        "response": response,
        "first_response": first_response,
        "dor_days": dor_days,
        "dor_event": dor_event,
    }
