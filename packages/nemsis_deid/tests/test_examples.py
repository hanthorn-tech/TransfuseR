"""Runs the shipped example files through the de-identifier and checks nothing identifying is left."""

import os
import xml.etree.ElementTree as ET
from pathlib import Path

import pytest

from nemsis_deid import DEFAULT_POLICY, Action, Deidentifier, load_catalog

KEY = b"test-key-0123456789abcdef"
NS = "{http://www.nemsis.org}"
EXAMPLES = Path(__file__).parent.parent / "examples"
RECORD = EXAMPLES / "example_record.xml"
FILES = [RECORD, *sorted((EXAMPLES / "samples").glob("*.xml"))]

# actions that are meant to leave the value readable
KEPT = {Action.KEEP, Action.SHIFT, Action.AGE_CAP}

# identifiers written into example_record.xml, all invented
PLANTED = [
    "Okonkwo-Hale",
    "Marguerite",
    "Tindall",
    "Ilse Varga",
    "Anselm Petrov",
    "2218 Larkspur Hollow Road",
    "Unit 12B",
    "Larkspur Senior Living",
    "Quarry Bend",
    "Riverbend Regional",
    "05602",
    "900123456",
    "1934-02-17",
    "02/17/1934",
    "802-555-0142",
    "802-555-0177",
    "m.okonkwohale@example.org",
    "44.263905",
    "-72.571482",
    "EX-2026-004417",
    "INC-26-0083351",
    "PT-0092813",
    "P-20417",
    "MEDIC-14",
    "7C1D0A52-93B4-4E6F-A1C8-5D2E9F3B6A70",
]


def _removed_values(xml: bytes) -> set[str]:
    """Every value in the file that the default policy does not keep."""
    catalog = load_catalog()
    values = set()
    for node in ET.fromstring(xml).iter():
        element = catalog.get(node.tag.removeprefix(NS))
        text = (node.text or "").strip()
        if element is None or not text:
            continue
        if DEFAULT_POLICY.action_for(element) not in KEPT:
            values.add(text)
    return values


def _output_strings(xml: bytes) -> list[str]:
    """Every element text and attribute value in the output."""
    strings = []
    for node in ET.fromstring(xml).iter():
        strings.append(node.text or "")
        strings.extend(node.attrib.values())
    return strings


def test_no_planted_identifier_is_left_in_the_example_record():
    out = Deidentifier(KEY).deidentify(RECORD.read_bytes()).xml.decode()
    assert [value for value in PLANTED if value in out] == []


def test_the_planted_identifiers_are_really_in_the_example_record():
    source = RECORD.read_text(encoding="utf-8")
    assert [value for value in PLANTED if value not in source] == []


@pytest.mark.parametrize("path", FILES, ids=lambda path: path.stem)
def test_no_removed_value_survives(path):
    source = path.read_bytes()
    result = Deidentifier(KEY).deidentify(source)
    strings = _output_strings(result.xml)
    # short values such as "13" also occur as codes, so only whole-value matches count for them
    leaked = [
        value
        for value in _removed_values(source)
        if any(value == s.strip() or (len(value) >= 6 and value in s) for s in strings)
    ]
    assert leaked == []
    assert not result.dropped


@pytest.mark.parametrize("path", FILES, ids=lambda path: path.stem)
def test_clinical_content_is_kept(path):
    source = ET.fromstring(path.read_bytes())
    out = ET.fromstring(Deidentifier(KEY).deidentify(path.read_bytes()).xml)
    for number in ("eSituation.11", "eVitals.06", "eMedications.03", "eProcedures.03"):
        before = [node.text for node in source.iter(NS + number)]
        after = [node.text for node in out.iter(NS + number)]
        assert after == before


def test_the_shipped_output_matches_the_example_script():
    expected = Deidentifier(b"example-key-not-a-secret").deidentify(RECORD.read_bytes()).xml
    shipped = (EXAMPLES / "example_record.deidentified.xml").read_bytes()
    assert shipped.replace(b"\r\n", b"\n") == expected.replace(b"\r\n", b"\n")


@pytest.mark.parametrize("path", FILES, ids=lambda path: path.stem)
def test_output_is_valid_against_the_nemsis_xsd(path):
    """Needs lxml and NEMSIS_XSD_DIR set to a folder holding EMSDataSet_v3.xsd."""
    etree = pytest.importorskip("lxml.etree")
    xsd_dir = os.environ.get("NEMSIS_XSD_DIR")
    if not xsd_dir:
        pytest.skip("set NEMSIS_XSD_DIR to the NEMSIS 3.5.1 XSD folder to run this")
    schema = etree.XMLSchema(etree.parse(str(Path(xsd_dir) / "EMSDataSet_v3.xsd")))
    out = etree.fromstring(Deidentifier(KEY).deidentify(path.read_bytes()).xml)
    assert schema.validate(out), [str(error.message) for error in schema.error_log][:5]
