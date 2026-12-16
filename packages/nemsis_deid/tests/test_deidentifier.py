"""Tests for the XML de-identifier, on a made-up record."""

import xml.etree.ElementTree as ET

import pytest

from nemsis_deid import (
    DEFAULT_POLICY,
    SURROGATE_NAMES_POLICY,
    Action,
    Deidentifier,
    LLMScrubber,
    load_catalog,
)
from nemsis_deid.narrative import ScrubError, replace_tags

KEY = b"test-key-0123456789abcdef"
NS = {"n": "http://www.nemsis.org"}

# every value here is invented
RECORD = b"""<?xml version="1.0" encoding="UTF-8"?>
<EMSDataSet xmlns="http://www.nemsis.org" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <!-- exported for Jane Roe -->
  <Header>
    <DemographicGroup>
      <dAgency.01>STATE123</dAgency.01>
      <dAgency.02>AG-77</dAgency.02>
      <dAgency.04>13</dAgency.04>
    </DemographicGroup>
    <PatientCareReport UUID="11111111-2222-4333-8444-555555555555">
      <eRecord>
        <eRecord.01>PCR-0001</eRecord.01>
      </eRecord>
      <eResponse>
        <eResponse.01>AG-77</eResponse.01>
        <eResponse.05>2205001</eResponse.05>
      </eResponse>
      <eCrew>
        <eCrew.CrewGroup>
          <eCrew.01>MEDIC-9</eCrew.01>
        </eCrew.CrewGroup>
      </eCrew>
      <eTimes>
        <eTimes.03>2025-03-10T14:00:00-05:00</eTimes.03>
        <eTimes.06>2025-03-10T14:09:30-05:00</eTimes.06>
      </eTimes>
      <ePatient>
        <ePatient.PatientNameGroup>
          <ePatient.02>Roe</ePatient.02>
          <ePatient.03>Jane</ePatient.03>
        </ePatient.PatientNameGroup>
        <ePatient.05 StreetAddress2="Apt 4">12 Example Lane</ePatient.05>
        <ePatient.08>13</ePatient.08>
        <ePatient.09>30303</ePatient.09>
        <ePatient.12>123-45-6789</ePatient.12>
        <ePatient.13>9906001</ePatient.13>
        <ePatient.AgeGroup>
          <ePatient.15>94</ePatient.15>
          <ePatient.16>2516009</ePatient.16>
        </ePatient.AgeGroup>
        <ePatient.17>1931-01-02</ePatient.17>
        <ePatient.99>surprise</ePatient.99>
      </ePatient>
      <eMedications>
        <eMedications.MedicationGroup>
          <eMedications.01>2025-03-10T14:15:00-05:00</eMedications.01>
          <eMedications.09>MEDIC-9</eMedications.09>
        </eMedications.MedicationGroup>
      </eMedications>
      <eNarrative>
        <eNarrative.01>Jane Roe taken to Mercy General.</eNarrative.01>
      </eNarrative>
      <vendor:Extra xmlns:vendor="http://example.com/vendor">Jane Roe</vendor:Extra>
    </PatientCareReport>
  </Header>
</EMSDataSet>
"""


def _text(xml: bytes, number: str) -> str | None:
    node = ET.fromstring(xml).find(f".//n:{number}", NS)
    return None if node is None else node.text


def test_default_policy_decides_every_element():
    assert DEFAULT_POLICY.problems(load_catalog()) == []


def test_identifiers_are_gone_and_clinical_values_stay():
    result = Deidentifier(KEY).deidentify(RECORD)

    for secret in (b"Roe", b"Jane", b"Example Lane", b"Apt 4", b"123-45-6789", b"30303", b"1931"):
        assert secret not in result.xml
    for original_id in (b"PCR-0001", b"AG-77", b"MEDIC-9", b"STATE123", b"11111111-2222"):
        assert original_id not in result.xml
    assert _text(result.xml, "ePatient.13") == "9906001"
    assert _text(result.xml, "ePatient.08") == "13"
    assert _text(result.xml, "eResponse.05") == "2205001"


def test_unknown_and_foreign_elements_are_dropped_and_reported():
    result = Deidentifier(KEY).deidentify(RECORD)

    assert b"surprise" not in result.xml
    assert result.dropped["ePatient.99"] == 1
    assert result.dropped["Extra"] == 1
    assert "Roe" not in str(result.actions) + str(result.dropped)


def test_a_required_element_is_left_empty_as_not_recorded():
    # the catalog says ePatient.15 (Age) must be present, so a blank keeps the element
    policy = DEFAULT_POLICY.override({"ePatient.15": Action.BLANK})
    xml = Deidentifier(KEY, policy).deidentify(RECORD).xml

    age = ET.fromstring(xml).find(".//n:ePatient.15", NS)
    assert age.text is None
    assert age.get("{http://www.w3.org/2001/XMLSchema-instance}nil") == "true"
    assert age.get("NV") == "7701003"


def test_age_over_89_is_capped():
    assert _text(Deidentifier(KEY).deidentify(RECORD).xml, "ePatient.15") == "90"


def test_dates_move_by_whole_days_and_keep_intervals():
    xml = Deidentifier(KEY, max_shift_days=30).deidentify(RECORD).xml

    assert _text(xml, "eTimes.03") != "2025-03-10T14:00:00-05:00"
    assert _text(xml, "eTimes.03").endswith("T14:00:00-05:00")
    assert _text(xml, "eTimes.06").endswith("T14:09:30-05:00")
    assert _text(xml, "eTimes.03")[:10] == _text(xml, "eMedications.01")[:10]


def test_same_key_same_output_and_other_key_differs():
    first = Deidentifier(KEY).deidentify(RECORD).xml

    assert Deidentifier(KEY).deidentify(RECORD).xml == first
    assert Deidentifier(b"another-key-0123456789").deidentify(RECORD).xml != first


def test_one_id_hashes_the_same_wherever_it_appears():
    xml = Deidentifier(KEY).deidentify(RECORD).xml

    assert _text(xml, "eCrew.01") == _text(xml, "eMedications.09")
    assert _text(xml, "dAgency.02") == _text(xml, "eResponse.01")


def test_surrogate_policy_gives_fake_names():
    xml = Deidentifier(KEY, SURROGATE_NAMES_POLICY).deidentify(RECORD).xml

    assert _text(xml, "ePatient.02") not in (None, "Roe")
    assert _text(xml, "ePatient.03") not in (None, "Jane")


def test_narrative_is_removed_without_a_scrubber():
    assert _text(Deidentifier(KEY).deidentify(RECORD).xml, "eNarrative.01") is None


def test_narrative_goes_through_the_scrubber():
    result = Deidentifier(KEY).deidentify(RECORD, scrubber=lambda text: "[NAME] taken to [HOSPITAL].")

    assert _text(result.xml, "eNarrative.01") == "[NAME] taken to [HOSPITAL]."


def test_narrative_is_removed_when_the_scrubber_fails():
    def broken(text: str) -> str:
        raise RuntimeError("model down")

    result = Deidentifier(KEY).deidentify(RECORD, scrubber=broken)

    assert _text(result.xml, "eNarrative.01") is None
    assert result.actions["eNarrative.01"]["scrub_failed"] == 1


async def test_llm_scrubber_replaces_tagged_spans():
    async def model(system: str, user: str) -> str:
        return '<PHI type="name">Jane Roe</PHI> taken to <PHI type="hospital">Mercy General</PHI>.'

    result = await Deidentifier(KEY).adeidentify(RECORD, scrubber=LLMScrubber(model))

    assert _text(result.xml, "eNarrative.01") == "[NAME] taken to [HOSPITAL]."


def test_a_model_that_rewrites_the_text_is_rejected():
    with pytest.raises(ScrubError):
        replace_tags("Jane Roe taken to Mercy.", '<PHI type="name">Jane</PHI> went to Mercy.')


def test_doctype_is_refused():
    with pytest.raises(ValueError):
        Deidentifier(KEY).deidentify(b'<!DOCTYPE x [<!ENTITY a "b">]>' + RECORD)


def test_short_key_is_refused():
    with pytest.raises(ValueError):
        Deidentifier(b"short")
