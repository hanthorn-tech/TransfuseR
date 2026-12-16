"""De-identifies a NEMSIS EMSDataSet XML file by walking it and applying the policy to each element."""

import hashlib
import hmac
import uuid
import xml.etree.ElementTree as ET
from collections import Counter
from collections.abc import Awaitable, Callable
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta

from nemsis_deid.catalog import ELEMENT_NUMBER, Element, load_catalog
from nemsis_deid.names import FIRST_NAMES, LAST_NAMES
from nemsis_deid.policy import DEFAULT_POLICY, Action, AttributeAction, Policy

NEMSIS_NS = "http://www.nemsis.org"
XSI_NS = "http://www.w3.org/2001/XMLSchema-instance"
NIL = f"{{{XSI_NS}}}nil"
NOT_RECORDED = "7701003"
AGE_UNITS_YEARS = "2516009"
OLDEST_AGE_KEPT = 89

# keep the output's namespaces as NEMSIS files write them
ET.register_namespace("", NEMSIS_NS)
ET.register_namespace("xsi", XSI_NS)

Scrubber = Callable[[str], str]
AsyncScrubber = Callable[[str], Awaitable[str]]


@dataclass
class Result:
    """The de-identified file and a count of what was done. Holds no original values."""

    xml: bytes
    actions: dict[str, Counter] = field(default_factory=dict)  # {"ePatient.02": {"blank": 1}}
    dropped: Counter = field(default_factory=Counter)  # unknown elements and attributes, by name


@dataclass
class _Run:
    """State for one file: the report, the current record's day offset, free text still to scrub."""

    result: Result
    shift_days: int = 0
    pending: list[tuple[ET.Element, ET.Element, Element]] = field(default_factory=list)

    def count(self, number: str, what: str) -> None:
        self.result.actions.setdefault(number, Counter())[what] += 1


def _local(tag: str) -> tuple[str, str]:
    """Split "{namespace}name" into its two parts."""
    if tag.startswith("{"):
        namespace, _, name = tag[1:].partition("}")
        return namespace, name
    return "", tag


class Deidentifier:
    """Applies one policy with one secret key. The same key gives the same output every run."""

    def __init__(
        self,
        key: bytes,
        policy: Policy = DEFAULT_POLICY,
        catalog: dict[str, Element] | None = None,
        max_shift_days: int = 365,
    ):
        if len(key) < 16:
            raise ValueError("key must be at least 16 bytes")
        self.key = key
        self.policy = policy
        self.catalog = catalog or load_catalog()
        self.max_shift_days = max_shift_days

    def deidentify(self, xml: bytes, scrubber: Scrubber | None = None) -> Result:
        """De-identify one file. Free text goes through `scrubber`, or is blanked without one."""
        root, run = self._apply(xml)
        for parent, node, element in run.pending:
            try:
                node.text = scrubber(node.text or "") if scrubber else None
            except Exception:
                node.text = None
                run.count(element.number, "scrub_failed")
            self._blank_if_empty(parent, node, element)
        return self._finish(root, run)

    async def adeidentify(self, xml: bytes, scrubber: AsyncScrubber | None = None) -> Result:
        """The same as deidentify, for a scrubber that is awaited (an LLM call)."""
        root, run = self._apply(xml)
        for parent, node, element in run.pending:
            try:
                node.text = await scrubber(node.text or "") if scrubber else None
            except Exception:
                node.text = None
                run.count(element.number, "scrub_failed")
            self._blank_if_empty(parent, node, element)
        return self._finish(root, run)

    # --- walking the file ---

    def _apply(self, xml: bytes) -> tuple[ET.Element, _Run]:
        if b"<!DOCTYPE" in xml[:4096] or b"<!ENTITY" in xml[:4096]:
            raise ValueError("XML with a DOCTYPE is not accepted")  # NEMSIS files have none
        root = ET.fromstring(xml)  # comments and processing instructions are not kept
        run = _Run(result=Result(xml=b""))
        if _local(root.tag)[0] != NEMSIS_NS:
            raise ValueError("not a NEMSIS document")
        self._attributes(root, run)
        self._walk(root, run)
        return root, run

    def _finish(self, root: ET.Element, run: _Run) -> Result:
        ET.indent(root)
        run.result.xml = ET.tostring(root, encoding="utf-8", xml_declaration=True)
        return run.result

    def _walk(self, parent: ET.Element, run: _Run) -> None:
        for child in list(parent):
            child.tail = None
            namespace, name = _local(child.tag)
            if namespace != NEMSIS_NS:
                parent.remove(child)  # not NEMSIS, so nothing says what it holds
                run.result.dropped[name] += 1
                continue
            self._attributes(child, run)
            if ELEMENT_NUMBER.match(name):
                self._leaf(parent, child, name, run)
                continue
            # a group: it holds elements, never a value of its own
            if (child.text or "").strip():
                child.text = None
                run.result.dropped[f"{name} (text)"] += 1
            if name == "PatientCareReport":
                run.shift_days = self._shift_days(child)
            self._walk(child, run)

    def _attributes(self, node: ET.Element, run: _Run) -> None:
        for name, value in list(node.attrib.items()):
            namespace, local = _local(name)
            if namespace == XSI_NS:
                continue  # nil and schemaLocation
            action = AttributeAction.DROP if namespace else self.policy.attributes.get(local)
            if action is AttributeAction.KEEP:
                continue
            if action is AttributeAction.HASH_UUID:
                node.set(name, str(uuid.UUID(bytes=self._digest("uuid", value)[:16], version=4)))
                continue
            del node.attrib[name]
            if action is None:
                run.result.dropped[f"@{local}"] += 1

    def _leaf(self, parent: ET.Element, node: ET.Element, number: str, run: _Run) -> None:
        element = self.catalog.get(number)
        if element is None or len(node):
            parent.remove(node)  # not in this NEMSIS version, so no decision exists for it
            run.result.dropped[number] += 1
            return
        value = (node.text or "").strip()
        if not value:
            return
        action = self.policy.action_for(element)
        if action is None:
            action = Action.BLANK
            run.count(number, "undecided")
        run.count(number, action.value)

        if action is Action.KEEP:
            return
        if action is Action.SCRUB:
            run.pending.append((parent, node, element))
        elif action is Action.HASH:
            node.text = self._hash(element, value)
        elif action is Action.SURROGATE:
            node.text = self._surrogate(element, value)
        elif action is Action.SHIFT:
            shifted = self._shift(value, run.shift_days)
            if shifted is None:
                self._blank(parent, node, element)  # not a date we can read
            else:
                node.text = shifted
        elif action is Action.AGE_CAP:
            self._cap_age(parent, node, value)
        else:
            self._blank(parent, node, element)

    # --- transforms ---

    def _digest(self, purpose: str, value: str) -> bytes:
        return hmac.new(self.key, f"{purpose}:{value}".encode(), hashlib.sha256).digest()

    def _hash(self, element: Element, value: str) -> str:
        """12 hex characters. Keyed by type, so one crew id hashes the same in every element."""
        return self._digest(element.xsd_type or element.number, value).hex()[:12]

    def _surrogate(self, element: Element, value: str) -> str:
        if element.xsd_type == "PersonLastName":
            names = LAST_NAMES
        elif element.xsd_type in ("PersonFirstName", "PersonMiddleName"):
            names = FIRST_NAMES
        else:
            return self._hash(element, value)
        pick = int.from_bytes(self._digest(element.xsd_type, value.lower())[:4], "big")
        return names[pick % len(names)]

    def _shift_days(self, record: ET.Element) -> int:
        """Whole days to move this record back: 1 to max_shift_days, fixed by its PCR number."""
        number = record.find(f".//{{{NEMSIS_NS}}}eRecord.01")
        seed = (number.text or "") if number is not None else ""
        if not seed.strip():
            seed = hashlib.sha256(ET.tostring(record)).hexdigest()
        return 1 + int.from_bytes(self._digest("shift", seed.strip())[:4], "big") % self.max_shift_days

    @staticmethod
    def _shift(value: str, days: int) -> str | None:
        """Move a date or date-time back by whole days, so times of day and intervals stay."""
        try:
            if "T" in value:
                return (datetime.fromisoformat(value) - timedelta(days=days)).isoformat()
            return (date.fromisoformat(value) - timedelta(days=days)).isoformat()
        except ValueError:
            return None

    @staticmethod
    def _cap_age(parent: ET.Element, node: ET.Element, value: str) -> None:
        units = parent.find(f"{{{NEMSIS_NS}}}ePatient.16")
        in_years = units is None or (units.text or "").strip() in ("", AGE_UNITS_YEARS)
        try:
            if in_years and int(value) > OLDEST_AGE_KEPT:
                node.text = str(OLDEST_AGE_KEPT + 1)
        except ValueError:
            node.text = str(OLDEST_AGE_KEPT + 1)

    def _blank(self, parent: ET.Element, node: ET.Element, element: Element) -> None:
        """Take the value out in the way the schema allows for this element."""
        if element.optional:
            parent.remove(node)
            return
        if not element.nillable:
            node.text = self._hash(element, node.text or "")  # required: a hash is all that fits
            return
        correlation = node.get("CorrelationID")
        node.attrib.clear()
        node.text = None
        node.set(NIL, "true")
        if element.not_values:
            codes = element.not_values
            node.set("NV", NOT_RECORDED if NOT_RECORDED in codes else codes[0])
        if correlation:
            node.set("CorrelationID", correlation)

    def _blank_if_empty(self, parent: ET.Element, node: ET.Element, element: Element) -> None:
        if not (node.text or "").strip():
            self._blank(parent, node, element)
