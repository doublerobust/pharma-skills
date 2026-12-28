"""Lower the closed Stage 1 expression registry to ordinary yamaa columns."""

import re
from dataclasses import dataclass


class ReviewNeeded(ValueError):
    """No verified translation for this node. Dependents must stay blocked."""


def literal(value):
    # Stage 1 uses controlled tokens, not yamaa expression source.
    if not isinstance(value, str) or not re.fullmatch(r"[A-Za-z0-9_. -]+", value):
        raise ReviewNeeded("Review literal or code outside the supported vocabulary")
    return "'" + value + "'"


def column(name, kind, derivation, label=None):
    return {
        "name": name,
        "type": kind,
        "label": label or name,
        "derivation": derivation,
    }


def choose(condition, yes, no):
    return {"case": [{"when": condition, "then": yes}, {"otherwise": no}]}


@dataclass(frozen=True)
class Days:
    dataset: str
    predicate: str
    single_code: bool = False


@dataclass(frozen=True)
class Scalar:
    name: str
    kind: str


def inputs_of(expr):
    if isinstance(expr, list):
        if len(expr) > 1 and expr[0] == "days" and isinstance(expr[1], str):
            return {expr[1]}
        return set().union(*(inputs_of(child) for child in expr[1:]))
    return {expr[1:]} if isinstance(expr, str) and expr.startswith("$") else set()


class Compiler:
    def __init__(self, concepts, aliases, initial=None):
        self.concepts = concepts
        self.aliases = aliases
        self.bindings = dict(initial or {})
        self.columns = []
        self.sequence = 0
        self.decomposed = False

    def bind(self, value, kind="int"):
        self.sequence += 1
        name = f"V{self.sequence:03}"
        self.columns.append(column(name, kind, value))
        return Scalar(name, kind)

    def reduce(self, selector, op, bound=None, inclusive=True):
        if not isinstance(selector, Days):
            raise ReviewNeeded("Expected a set of event days")
        a = {"filter": selector.predicate, "expr": f"{op}({selector.dataset}.DAY)"}
        if bound is not None:
            a["between"] = {
                "value": bound.name,
                "lower": "DAY",
                "closed": "both" if inclusive else "neither",
            }
        value = self.bind({"aggregate": a})
        if op == "COUNT":
            # The empty donor set can yield missing. Stage 1 defines its count as zero.
            return self.bind(choose(f"{value.name} IS NULL", 0, value.name))
        return value

    def compile(self, expr):
        if isinstance(expr, str):
            if expr.startswith("$"):
                if expr[1:] not in self.bindings:
                    raise ReviewNeeded("Missing or forward dependency " + expr)
                return self.bindings[expr[1:]]
            return self.bind(literal(expr), "str")
        if type(expr) is int:
            return self.bind(expr)
        if expr == []:
            return Scalar(None, "int")
        if not isinstance(expr, list) or not expr:
            raise ReviewNeeded("Unrecognized expression")
        op, *args = expr
        if not isinstance(op, str):
            raise ReviewNeeded("Expected operator name")
        if op == "days":
            if not args or not all(isinstance(a, str) for a in args):
                raise ReviewNeeded("Expected concept and optional codes")
            concept, *codes = args
            if concept not in self.concepts:
                raise ReviewNeeded("Unknown clinical concept")
            metadata = self.concepts[concept]
            ds = self.aliases.get(metadata["table"])
            if not ds or not set(codes) <= set(metadata.get("codes", [])):
                raise ReviewNeeded("Unmapped selector or code")
            predicate = f"{ds}.CONCEPT = {literal(concept)}"
            if codes:
                predicate += (
                    " AND ("
                    + " OR ".join(f"{ds}.VALUE = {literal(c)}" for c in codes)
                    + ")"
                )
            return Days(ds, predicate, len(codes) == 1)
        arity = {
            "present": 1,
            "last_through": 3,
            "count_between": 3,
            "confirmed": 2,
            "minus": 2,
            "lt": 2,
            "ge": 2,
            "eq": 2,
            "both": 2,
            "either": 2,
            "choose": 3,
            "join": 2,
        }
        if not args or (op != "first" and arity.get(op) != len(args)):
            raise ReviewNeeded(f"Unsupported operator or arity {op}")
        if op == "join":
            if not isinstance(args[0], str) or args[0].startswith("$"):
                raise ReviewNeeded("Only literal-prefix concatenation is supported")
            prefix = literal(args[0])[1:-1]
            text = self.compile(args[1])
            if not isinstance(text, Scalar) or text.kind != "str":
                raise ReviewNeeded("Expected a string suffix")
            self.decomposed = True
            return self.bind({"str_template": prefix + "{" + text.name + "}"}, "str")
        if op == "confirmed":
            selector = self.compile(args[0])
            if (
                not isinstance(selector, Days)
                or selector.dataset != "RS"
                or type(args[1]) is not int
                or not selector.single_code
            ):
                raise ReviewNeeded(
                    "Confirmation requires one response code and interval"
                )
            self.decomposed = True
            matches = self.reduce(
                Days("RS", selector.predicate + f" AND RS.INTERVAL >= {args[1]}"),
                "COUNT",
            )
            return self.bind(choose(f"{matches.name} > 0", 1, 0))
        terms = [self.compile(a) for a in args]
        if op in ("first", "present"):
            # MIN preserves day zero and returns absent for an empty selector.
            terms = [self.reduce(v, "MIN") if isinstance(v, Days) else v for v in terms]
            if op == "present":
                return self.bind(choose(f"{terms[0].name} IS NOT NULL", 1, 0))
            if len(terms) == 1:
                return terms[0]
            self.decomposed = True
            return self.bind({"least": {"sources": [v.name for v in terms]}})
        if op in ("last_through", "count_between") and any(
            not isinstance(v, Scalar) for v in terms[1:]
        ):
            raise ReviewNeeded("Bound must be scalar")
        if op == "last_through":
            self.decomposed = True
            if args[2] != 0:
                raise ReviewNeeded("Only the day-zero fallback is verified")
            last = self.reduce(terms[0], "MAX", terms[1])
            return self.bind(choose(f"{last.name} IS NULL", 0, last.name))
        if op == "count_between":
            self.decomposed = True
            before = self.reduce(terms[0], "COUNT", terms[2], False)
            through = self.reduce(terms[0], "COUNT", terms[1])
            return self.bind(
                choose(
                    f"{before.name} > {through.name}",
                    f"{before.name} - {through.name}",
                    0,
                )
            )
        if any(isinstance(t, Days) for t in terms):
            raise ReviewNeeded("Vector in scalar expression")
        a, b = terms[0].name, terms[1].name
        if op == "choose":
            return self.bind(choose(f"{a} = 1", b, terms[2].name), terms[1].kind)
        if op == "minus":
            return self.bind(f"{a} - {b}")
        if op in ("both", "either"):
            pred = f"{a} = 1 {'AND' if op == 'both' else 'OR'} {b} = 1"
        else:
            sign = {"lt": "<", "ge": ">=", "eq": "="}[op]
            pred = f"{a} IS NOT NULL AND {b} IS NOT NULL AND {a} {sign} {b}"
        return self.bind(choose(pred, 1, 0))

    def translate(self, rule):
        key = rule["id"]
        self.decomposed = False
        start = len(self.columns)
        try:
            value = self.compile(rule["expr"])
            if isinstance(value, Scalar):
                name = "R_" + key.replace(".", "_")
                if not re.fullmatch(r"R_[A-Z0-9_]+", name):
                    raise ReviewNeeded("Rule identifier cannot be used in column name")
                self.columns.append(column(name, value.kind, value.name, key))
                value = Scalar(name, value.kind)
            self.bindings[key] = value
        except ReviewNeeded:
            del self.columns[start:]
            raise
        return {
            "translation": "decomposed" if self.decomposed else "direct",
            "columns": [c["name"] for c in self.columns[start:]],
        }
