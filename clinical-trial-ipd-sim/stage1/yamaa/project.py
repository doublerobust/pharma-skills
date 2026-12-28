"""Build a self-contained yamaa 1.0 project for one synthetic KEYNOTE-189 cut."""

import yaml
from decisions import compile_rules, impact, resolve
from translate import Compiler, Scalar, choose, column, literal

STAGES = {
    "baseline": "STGBL",
    "dosing": "STGEX",
    "safety": "STGLB",
    "scans": "STGRS",
    "followup": "STGFU",
}
TYPES = {
    "day": "int",
    "calendar_day": "int",
    "occurrence": "int",
    "ival": "int",
    "nval": "float",
}
SUBJECT = ["STUDYID", "USUBJID"]
EVENT = SUBJECT + ["EVENTID"]
PARAMS = {"OS": "OS", "PFS": "PFS", "PFSSENS1": "S1", "PFSSENS2": "S2"}
LABELS = {
    "OS": "Overall survival",
    "PFS": "Progression-free survival",
    "PFSSENS1": "PFS sensitivity 1",
    "PFSSENS2": "PFS sensitivity 2",
}


class PlainYaml(yaml.SafeDumper):
    def ignore_aliases(self, data):
        return True  # yamaa intentionally forbids YAML anchors


def write_yaml(path, document):
    path.parent.mkdir(exist_ok=True)
    path.write_text(
        yaml.dump(
            document, Dumper=PlainYaml, sort_keys=False, width=110, allow_unicode=True
        ),
        encoding="utf-8",
    )


def transfer(alias, keys):
    return [column(name, "str", f"{alias}.{name}") for name in keys]


def subject_value(alias, concept, field="VALUE"):
    return {
        "source": {
            "variable": f"{alias}.{field}",
            "filter": f"{alias}.CONCEPT = {literal(concept)}",
        }
    }


class Project:
    def __init__(self, root, study, cut):
        self.root = root
        self.cut = cut
        self.study = study
        self.sections = {"sdtm": [], "adam": []}
        self.members = {}

    def spec(self, folder, name, sources, keys, columns, visible=None, rows=None):
        model = "ADaM" if folder == "adam" else "SDTM"
        if folder == "staging":
            inputs = {"RAW": {"path": f"../input/{sources[0]}.csv", "types": TYPES}}
        else:
            inputs = {}
            for alias in sources:
                inputs[alias] = dict(self.members[alias])
                if alias != sources[0]:
                    inputs[alias]["key"] = SUBJECT
        path = f"{folder}/{name.lower()}.yaml"
        output = f"../{name.lower()}.csv"
        spec = {
            "yamaa": "1.0",
            "type": "spec",
            "model": model,
            "domain": name,
            "keys": keys,
            "input": inputs,
            "base": next(iter(inputs)),
            "output": {
                "path": output,
                "columns": visible or [c["name"] for c in columns],
            },
            "columns": columns,
        }
        if rows:
            spec["rows"] = rows
        write_yaml(self.root / path, spec)
        self.members[name] = {"path": output, "schema": "../" + path}
        self.sections[model.lower()].append(path)

    def staging(self):
        for table, name in STAGES.items():
            cols = [
                column("STUDYID", "str", literal(self.study)),
                column("USUBJID", "str", "RAW.subject"),
                column("EVENTID", "str", "RAW.event_id"),
            ]
            for key in (
                "day",
                "calendar_day",
                "concept",
                "value",
                "unit",
                "occurrence",
                "ival",
                "nval",
            ):
                cols.append(column(key.upper(), TYPES.get(key, "str"), "RAW." + key))
            self.spec("staging", name, [table], EVENT, cols)

    def tabulations(self, concepts):
        # Provisional projections. Keep elapsed day zero and stable record identity.
        self.spec(
            "sdtm",
            "DM",
            ["STGBL"],
            SUBJECT,
            transfer("STGBL", SUBJECT)
            + [
                column(
                    "AGE", "int", subject_value("STGBL", "DEMOGRAPHICS.AGE", "IVAL")
                ),
                column("SEX", "str", subject_value("STGBL", "DEMOGRAPHICS.SEX")),
                column("ARM", "str", subject_value("STGBL", "RANDOMIZATION.ARM")),
                column("PLATINUM", "str", subject_value("STGBL", "THERAPY.PLATINUM")),
                column(
                    "ENTRY", "int", subject_value("STGBL", "RANDOMIZATION.DAY", "IVAL")
                ),
            ],
        )
        for target, src in (("EX", "STGEX"), ("LB", "STGLB"), ("RS", "STGRS")):
            cols = transfer(src, EVENT) + [
                column("CONCEPT", "str", src + ".CONCEPT"),
                column("DAY", "int", src + ".DAY"),
                column("OCCURRENCE", "int", src + ".OCCURRENCE"),
                column("VALUE", "str", src + ".VALUE"),
            ]
            rows = None
            sources = [src]
            if target == "EX":
                sources.append("DM")
                cols += [
                    column("PLATINUM", "str", "DM.PLATINUM"),
                    column(
                        "EXTRT",
                        "str",
                        {
                            "case": [
                                {
                                    "when": "CONCEPT = 'EXPOSURE.PLATINUM.DOSE'",
                                    "then": "PLATINUM",
                                },
                                {
                                    "when": "CONCEPT = 'EXPOSURE.PEMETREXED'",
                                    "then": "'PEMETREXED'",
                                },
                                {"when": "VALUE = 'SALINE'", "then": "'SALINE'"},
                                {"otherwise": "'PEMBROLIZUMAB'"},
                            ]
                        },
                    ),
                    column("AMOUNT", "float", src + ".NVAL"),
                    column(
                        "EXDOSE",
                        "float",
                        choose("VALUE = 'PEMBRO_200MG'", 200, "AMOUNT"),
                    ),
                    column("EXDOSU", "str", choose("VALUE = 'SALINE'", None, "'mg'")),
                ]
            if target == "LB":
                # Legacy v1.0 leaves predate provisional mapping metadata.
                legacy = {
                    "RENAL.CLEARANCE": "CRCL",
                    "LAB.ANC.BASELINE": "NEUT",
                    "LAB.ANC.NADIR": "NEUT",
                }
                tests = {
                    k: v.get("mapping", {}).get("test_code", legacy.get(k))
                    for k, v in concepts.items()
                    if v["table"] == "safety"
                }
                codes = [
                    {"when": f"CONCEPT = {literal(k)}", "then": literal(v)}
                    for k, v in tests.items()
                    if v
                ]
                rows = [
                    {
                        "id": "lab",
                        "filter": " OR ".join("STGLB." + c["when"] for c in codes),
                    }
                ]
                cols += [
                    column("LBTESTCD", "str", {"case": codes + [{"otherwise": None}]}),
                    column("LBSTRESN", "float", src + ".NVAL"),
                    column("LBSTRESU", "str", src + ".UNIT"),
                ]
            if target == "RS":
                # Previous observation of the same response, not simply the previous visit.
                win = {
                    "group_by": SUBJECT + ["CONCEPT", "VALUE"],
                    "order_by": ["DAY", "OCCURRENCE"],
                }
                cols += [
                    column("RSORRES", "str", "VALUE"),
                    column(
                        "PRIOR",
                        "int",
                        {"row_value": {"source": "DAY", "offset": -1, "window": win}},
                    ),
                    column("INTERVAL", "int", "DAY - PRIOR"),
                ]
            self.spec("sdtm", target, sources, EVENT, cols, rows=rows)

    def analysis(self, sem, reg, variant, defer):
        rules, decisions = resolve(reg, variant, defer)
        pop = Compiler(sem["concepts"], {"baseline": "STGBL", "dosing": "EX"})
        endpoint = Compiler(
            sem["concepts"],
            {"scans": "RS", "followup": "STGFU"},
            {"CUTOFF": Scalar("CUTOFF", "int")},
        )
        registry = compile_rules(rules, decisions, pop, endpoint)
        if not {"POP.ITT", "POP.ASAT"} <= pop.bindings.keys():
            raise ValueError("Population rule needs review before generating ADSL")
        subject = transfer("DM", SUBJECT) + [
            column("AGE", "int", "DM.AGE"),
            column("SEX", "str", "DM.SEX"),
            column("TRT01P", "str", "DM.ARM"),
            column("ENTRY", "int", "DM.ENTRY"),
            column("CUTOFF", "int", f"{self.cut} - ENTRY"),
        ]
        flags = [
            column(name, "str", choose(f"{pop.bindings[key].name} = 1", "'Y'", "'N'"))
            for key, name in (("POP.ITT", "ITTFL"), ("POP.ASAT", "SAFFL"))
        ]
        self.spec(
            "adam",
            "ADSL",
            ["DM", "STGBL", "EX"],
            SUBJECT,
            subject + pop.columns + flags,
            [c["name"] for c in subject + flags],
        )
        base = transfer("ADSL", SUBJECT) + [column("CUTOFF", "int", "ADSL.CUTOFF")]
        visible = (
            SUBJECT
            + ["CUTOFF"]
            + [
                v.name
                for k, v in endpoint.bindings.items()
                if k in registry and "field" in registry[k] and isinstance(v, Scalar)
            ]
        )
        self.spec(
            "adam",
            "TTEBASE",
            ["ADSL", "RS", "STGFU"],
            SUBJECT,
            base + endpoint.columns,
            visible,
        )

        rows = []
        parameters = {}
        for code, prefix in PARAMS.items():
            refs = [prefix + ".DAY", prefix + ".EVENT"]
            if code != "OS":
                refs.append(prefix + ".REASON")
            missing = [r for r in refs if r not in endpoint.bindings]
            aliases = sorted(
                {a for r in refs for a in registry.get(r, {}).get("decisions", [])}
            )
            status = "blocked" if missing else "resolved"
            if not missing and any(
                decisions[a]["status"] == "provisional" for a in aliases
            ):
                status = "provisional"
            if not missing and any("comparison" in decisions[a] for a in aliases):
                status = "comparison"
            parameters[code] = {
                "status": status,
                "inputs": refs,
                "decisions": aliases,
                "blocked_by": missing,
            }
            if missing:
                continue
            values = ["TTEBASE." + endpoint.bindings[r].name for r in refs]
            event = values[1]
            derivations = {
                "PARAMCD": literal(code),
                "PARAM": literal(LABELS[code]),
                "AVAL": values[0],
                "EVENT": event,
                "EVNTDESC": values[2]
                if code != "OS"
                else choose("EVENT = 1", "'death'", "'censored'"),
            }
            rows.append({"id": code.lower(), "derivations": derivations})
        if not rows:
            raise ValueError("No executable time-to-event parameters")
        cols = transfer("TTEBASE", SUBJECT) + [
            {"name": name, "type": kind, "label": name}
            for name, kind in (
                ("PARAMCD", "str"),
                ("PARAM", "str"),
                ("AVAL", "int"),
                ("EVENT", "int"),
                ("EVNTDESC", "str"),
            )
        ]
        cols += [column("CNSR", "int", "1 - EVENT", "Censor indicator")]
        self.spec(
            "adam",
            "ADTTE",
            ["TTEBASE"],
            SUBJECT + ["PARAMCD"],
            cols,
            SUBJECT + ["PARAMCD", "PARAM", "AVAL", "CNSR", "EVNTDESC"],
            rows,
        )
        # Expose variable-level impact, retaining upstream decisions and planning links.
        for key, name in (("POP.ITT", "ITTFL"), ("POP.ASAT", "SAFFL")):
            registry[key]["target"] = "ADSL." + name
        for code, item in parameters.items():
            item["targets"] = dict(zip(("AVAL", "CNSR", "EVNTDESC"), item["inputs"]))
            if code == "OS":
                item["targets"]["EVNTDESC"] = "OS.EVENT"
            item["conversion"] = (
                "CNSR = 1 - event. AVAL uses elapsed days from randomization."
            )
        return {
            "scope": reg["scope"],
            "decisions": decisions,
            "rules": registry,
            "parameters": parameters,
            "deliverables": impact(
                reg.get("deliverables", []), registry, sem["concepts"], decisions
            ),
        }

    def finish(self, concepts):
        lists = [
            {
                "id": key.replace(".", "_"),
                "name": desc["definition"],
                "items": [{"value": value} for value in desc["codes"]],
            }
            for key, desc in concepts.items()
            if desc["type"] == "code"
        ]
        write_yaml(
            self.root / "codelists.yaml",
            {"yamaa": "1.0", "type": "codelists", "codelists": lists},
        )
        doc = {"yamaa": "1.0", "type": "project", "codelists": ["codelists.yaml"]}
        for section, paths in self.sections.items():
            doc[section] = {"specs": paths}
        write_yaml(self.root / "project.yaml", doc)
