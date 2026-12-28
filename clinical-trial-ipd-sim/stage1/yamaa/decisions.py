"""KEYNOTE-189 review decisions and rule-level data lineage."""

from copy import deepcopy

from translate import ReviewNeeded, inputs_of

# A competing reading is opt-in only. The actual review register stays immutable.
OPTIONS = {
    "DEC.THERAPY": ("therapy_first", "death_overrides"),
    "DEC.TIE": ("event_first", "therapy_first"),
    "DEC.NE": ("inadequate", "missed_only"),
}
REQUIRES = {"PFS.NEW_TX": "DEC.THERAPY", "PFS.TIE": "DEC.TIE", "S1.GAP": "DEC.NE"}


def resolve(registry, variant, defer):
    rules = deepcopy(registry["rules"])
    by_id = {r["id"]: r for r in rules}
    if len(by_id) != len(rules):
        raise ValueError("Duplicate rule ID")
    review = deepcopy(registry["decisions"])
    if set(defer) - OPTIONS.keys() or review.keys() - OPTIONS.keys():
        raise ValueError("Review unknown decision alias")
    for name, allowed in OPTIONS.items():
        decision = review.setdefault(name, {})
        if name in defer or decision.get("status") not in ("provisional", "resolved"):
            decision["status"] = "open"
        elif decision.get("selected") != allowed[0]:
            raise ValueError(
                "Registry selection changed. Review the study adapter before translation"
            )
    if variant != "selected":
        name, sep, option = variant.partition("=")
        if not sep or name not in OPTIONS or option != OPTIONS[name][1] or defer:
            raise ValueError(
                "Use one supported competing interpretation without deferrals"
            )
        if review[name]["status"] == "open":
            raise ValueError("Cannot execute an open decision")
        review[name]["comparison"] = option
        if name == "DEC.NE":
            gap = by_id["S1.GAP"]["expr"]
            if gap[2][1][1] != ["days", "TUMOR.BICR", "NE", "MISSED"]:
                raise ValueError("Review gap rule before comparison")
            gap[2][1][1] = ["days", "TUMOR.BICR", "MISSED"]
        elif name == "DEC.TIE":
            # Let a dated death and earlier or concurrent therapy favor therapy.
            by_id["PFS.NEW_TX"]["expr"] = [
                "either",
                by_id["PFS.NEW_TX"]["expr"],
                ["both", ["eq", "$TX.DAY", "$DEATH"], ["eq", "$TX.DAY", "$FAIL.DAY"]],
            ]
            by_id["PFS.EVENT"]["expr"] = [
                "choose",
                "$PFS.TIE",
                0,
                by_id["PFS.EVENT"]["expr"],
            ]
        else:
            # Only change precedence when the first failure is a death.
            by_id["PFS.NEW_TX"]["expr"] = [
                "both",
                by_id["PFS.NEW_TX"]["expr"],
                ["eq", ["eq", "$DEATH", "$FAIL.DAY"], 0],
            ]
    for rule in rules:
        if rule["id"] in REQUIRES and rule.get("decision") != REQUIRES[rule["id"]]:
            raise ValueError("Required decision link missing or stale")
    return rules, review


def compile_rules(rules, review, population, endpoints):
    report = {}
    for r in rules:
        key = r["id"]
        deps = inputs_of(r["expr"])
        decisions = {r["decision"]} if "decision" in r else set()
        blocked = []
        for dep in deps:
            if dep in report:
                decisions.update(report[dep]["decisions"])
                if report[dep]["translation"] == "review":
                    blocked.append(dep)
        if decisions - review.keys():
            raise ValueError("Unknown decision link")
        blocked.extend(name for name in decisions if review[name]["status"] == "open")
        pop = key in ("POP.ITT", "POP.ASAT")
        item = {
            "source": r["source"],
            "expr": r["expr"],
            "inputs": sorted(deps),
            "decisions": sorted(decisions),
            "dataset": "ADSL" if pop else "TTEBASE",
        }
        if "field" in r:
            item["field"] = r["field"]
        if blocked:
            item.update(translation="review", blocked_by=sorted(blocked))
        else:
            try:
                item.update((population if pop else endpoints).translate(r))
            except ReviewNeeded as e:
                item.update(translation="review", reason=str(e))
        report[key] = item
    return report


def impact(deliverables, rules, concepts, decisions):
    """Propagate rule readiness through analysis, table and planned report links."""
    nodes = {k: {"decisions": [], "blocked": False} for k in concepts}
    nodes.update(
        {
            k: {"decisions": v["decisions"], "blocked": v["translation"] == "review"}
            for k, v in rules.items()
        }
    )
    result = {}
    for item in deliverables:
        key = item["id"]
        parents = item["uses"]
        if key in nodes or not parents or set(parents) - nodes.keys():
            raise ValueError("Unknown, duplicate or forward deliverable link")
        aliases = sorted({d for p in parents for d in nodes[p]["decisions"]})
        blocked = [p for p in parents if nodes[p]["blocked"]]
        status = "resolved"
        if any(decisions[d]["status"] == "provisional" for d in aliases):
            status = "provisional"
        if any("comparison" in decisions[d] for d in aliases):
            status = "comparison"
        nodes[key] = {"decisions": aliases, "blocked": bool(blocked)}
        result[key] = {
            "kind": item["kind"],
            "inputs": parents,
            "decisions": aliases,
            "status": "blocked" if blocked else status,
            "blocked_by": blocked,
        }
    return result
