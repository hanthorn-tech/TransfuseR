"""Builds the element catalog from the NEMSIS XSDs: one entry per element with its name and type."""

import json
import re
import sys
import xml.etree.ElementTree as ET
from dataclasses import asdict, dataclass
from importlib import resources
from pathlib import Path

XS = "{http://www.w3.org/2001/XMLSchema}"

# ePatient.02, dAgency.01
ELEMENT_NUMBER = re.compile(r"^[de][A-Z][A-Za-z]+\.\d+$")

# NV member type -> its code
_NOT_VALUE_CODES = {
    "NV.NotApplicable": "7701001",
    "NV.NotRecorded": "7701003",
    "NV.NotReporting": "7701005",
}

_NUMBER_TYPES = {
    "integer", "int", "long", "short", "decimal", "float", "double",
    "positiveInteger", "nonNegativeInteger", "unsignedInt",
}  # fmt: skip


@dataclass(frozen=True)
class Element:
    """One NEMSIS element as the schema describes it."""

    number: str  # "ePatient.02"
    name: str  # "Last Name"
    xsd_type: str  # "PersonLastName", or "" for an inline type
    kind: str  # enum | datetime | date | number | boolean | pattern | text
    nillable: bool
    optional: bool  # minOccurs="0"
    not_values: tuple[str, ...] = ()  # NV codes the element accepts, e.g. ("7701003",)

    @property
    def section(self) -> str:
        return self.number.split(".")[0]


def _strip(qname: str | None) -> str:
    return (qname or "").split(":")[-1]


def _value_nodes(node: ET.Element):
    """Every node under a type or element that describes its value, not its attributes."""
    for child in node:
        if child.tag in (f"{XS}attribute", f"{XS}element"):
            continue  # NV/PN attributes carry their own enums; child elements are separate entries
        yield child
        yield from _value_nodes(child)


def _own_facets(node: ET.Element) -> dict:
    """Base types plus enumeration and pattern facets of a type's or element's own value."""
    nodes = list(_value_nodes(node))
    bases = [_strip(n.get("base")) for n in nodes if n.get("base")]
    for n in nodes:
        if n.tag == f"{XS}union":
            bases += [_strip(m) for m in (n.get("memberTypes") or "").split()]
    return {
        "bases": bases,
        "enum": any(n.tag == f"{XS}enumeration" for n in nodes),
        "pattern": any(n.tag == f"{XS}pattern" for n in nodes),
    }


def _not_values(node: ET.Element) -> tuple[str, ...]:
    """The NV codes an element's own NV attribute allows."""
    for attr in node.iter(f"{XS}attribute"):
        if attr.get("name") != "NV":
            continue
        if _strip(attr.get("type")) == "NV":
            return tuple(_NOT_VALUE_CODES.values())
        members = [m for u in attr.iter(f"{XS}union") for m in (u.get("memberTypes") or "").split()]
        return tuple(_NOT_VALUE_CODES[_strip(m)] for m in members if _strip(m) in _NOT_VALUE_CODES)
    return ()


def _kind(type_name: str, inline: dict | None, types: dict[str, dict]) -> str:
    """Walk a type down to its xs: primitive and say what kind of value it holds."""
    seen: set[str] = set()
    queue = [type_name] if type_name else []
    facets = [inline] if inline else []
    primitives: set[str] = set()
    if inline:
        queue += inline["bases"]
    while queue:
        name = queue.pop()
        if name in seen:
            continue
        seen.add(name)
        if name in types:
            facets.append(types[name])
            queue += types[name]["bases"]
        else:
            primitives.add(name)  # an xs: built-in
    if any(f["enum"] for f in facets):
        return "enum"
    if "dateTime" in primitives:
        return "datetime"
    if "date" in primitives:
        return "date"
    if primitives & _NUMBER_TYPES:
        return "number"
    if "boolean" in primitives:
        return "boolean"
    if any(f["pattern"] for f in facets):
        return "pattern"
    return "text"


def build_catalog(xsd_dir: Path) -> dict[str, Element]:
    """Read every XSD in a NEMSIS schema folder and return its elements by number."""
    paths = sorted(xsd_dir.glob("*.xsd"))
    trees = [ET.parse(path).getroot() for path in paths]

    # named types from every file, since the files include each other
    types: dict[str, dict] = {}
    for root in trees:
        for tag in ("simpleType", "complexType"):
            for node in root.iter(f"{XS}{tag}"):
                if node.get("name"):
                    types[node.get("name")] = _own_facets(node)

    catalog: dict[str, Element] = {}
    for path, root in zip(paths, trees, strict=True):
        for node in root.iter(f"{XS}element"):
            number = node.get("name") or ""
            if not ELEMENT_NUMBER.match(number) or number in catalog:
                continue
            # of the agency (d*) elements, an EMS file only carries the ones in its header
            if number.startswith("d") and "DataSet" not in path.name:
                continue
            type_name = _strip(node.get("type"))
            inline = None if type_name else _own_facets(node)
            if inline and len(inline["bases"]) == 1 and not inline["enum"]:
                type_name = inline["bases"][0]  # an extension that only adds NV/PN attributes
            title = node.find(f".//{XS}documentation/nemsisTacDoc/name")
            if title is None:
                title = node.find(".//{*}nemsisTacDoc/{*}name")
            catalog[number] = Element(
                number=number,
                name=(title.text or "").strip() if title is not None else "",
                xsd_type=type_name,
                kind=_kind(type_name, inline, types),
                nillable=node.get("nillable") == "true",
                optional=node.get("minOccurs") == "0",
                not_values=_not_values(node),
            )
    return catalog


def load_catalog(version: str = "3.5.1") -> dict[str, Element]:
    """The catalog shipped with the package for one NEMSIS version."""
    text = resources.files("nemsis_deid").joinpath(f"data/catalog_{version}.json").read_text("utf-8")
    rows = json.loads(text)
    return {row["number"]: Element(**{**row, "not_values": tuple(row["not_values"])}) for row in rows}


if __name__ == "__main__":
    # python -m nemsis_deid.catalog <xsd folder> <output json>
    built = build_catalog(Path(sys.argv[1]))
    rows = [asdict(built[number]) for number in sorted(built)]
    Path(sys.argv[2]).write_text(json.dumps(rows, indent=1) + "\n", encoding="utf-8")
    print(f"{len(rows)} elements")
