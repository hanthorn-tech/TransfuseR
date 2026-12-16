# nemsis-deid

De-identifies NEMSIS v3 EMS patient care reports (EMSDataSet XML). What happens to each element
is decided from the NEMSIS schema itself, so the output is still a valid NEMSIS file.

No dependencies beyond the Python standard library.

```python
from nemsis_deid import Deidentifier

deid = Deidentifier(key=b"a secret of at least 16 bytes")
result = deid.deidentify(xml_bytes)

result.xml      # the de-identified file
result.actions  # {"ePatient.02": {"blank": 1}, ...} counts only, never values
result.dropped  # elements and attributes the schema does not know
```

The same key always gives the same output, so hashed ids still link records to each other.
Keep the key secret: anyone holding it can test guesses against the hashes.

## How a decision is made

1. `catalog.py` reads the NEMSIS XSDs into a catalog: every element's number, name, schema type,
   and whether it may be left out or left empty. The 3.5.1 catalog ships with the package.
2. `policy.py` maps each schema type to an action. `PersonLastName` is blanked wherever it
   appears, `DateTimeType` is shifted, coded values are kept.
3. `engine.py` walks the file and applies the action to each element.

Anything without a decision is removed: an element or attribute the schema does not list, an
element from another namespace, comments. A test fails if any catalog element has no decision,
so a new NEMSIS version cannot add a field that slips through unnoticed.

| Action | What it does | Default for |
|---|---|---|
| keep | leaves the value | coded values, numbers, state, clinical codes |
| blank | removes the element, or leaves it empty as Not Recorded when it is required | names, date of birth, SSN, phone, email, addresses, city, county, ZIP, GPS, signatures, attachments, policy numbers, custom element results |
| hash | keyed hash, 12 hex characters | PCR, incident, patient, agency, unit, crew, facility and device ids |
| shift | moves the date back a fixed number of days per record | every date-time |
| age_cap | ages over 89 years become 90 | ePatient.15 |
| scrub | sends free text to a scrubber, blanks it when there is none | narrative, complaint, transfer justification |
| surrogate | a made-up name | nothing by default (`SURROGATE_NAMES_POLICY`) |

Change any of it per element:

```python
from nemsis_deid import DEFAULT_POLICY, Action, Deidentifier

policy = DEFAULT_POLICY.override({"eDisposition.01": Action.KEEP})
deid = Deidentifier(key, policy)
```

## Free text

Narratives need a model to find names and places. Supply any chat model as an async function:

```python
from nemsis_deid import LLMScrubber

async def complete(system_prompt: str, text: str) -> str:
    ...  # call your model

result = await deid.adeidentify(xml_bytes, scrubber=LLMScrubber(complete))
```

The model only tags identifiers; the replacement happens here. If the model changes any other
part of the text, or the call fails, the narrative is removed instead of released. Sending a
narrative to a model sends PHI to it, so use one you are allowed to send PHI to.

## Examples and tests

`examples/example_record.xml` is one full chart with a name, address, date of birth, phone
numbers and a narrative. Every value in it is invented. `example_record.deidentified.xml` is
what the default policy makes of it, and `examples/samples/` holds ten more synthetic charts
(STEMI, stroke, cardiac arrest, trauma, airway, pediatric and others) with no patient details.

```
python examples/deidentify_example.py
pytest
```

The tests run every example through the de-identifier and fail if any removed value is still
in the output. To also check the output against the NEMSIS schema, install `lxml` and point
`NEMSIS_XSD_DIR` at a folder holding `EMSDataSet_v3.xsd` (download the XSDs from nemsis.org);
without it those tests are skipped.

Never add a real patient record to this folder, even a de-identified one.

## Another NEMSIS version

```
python -m nemsis_deid.catalog <folder of XSDs> src/nemsis_deid/data/catalog_<version>.json
```

Then run the tests. New schema types show up as "no decision" until they are added to
`TYPE_ACTIONS`.

## Limits

- This is not a certified HIPAA de-identification. Date shifting and hashed ids are not part of
  the Safe Harbor method; whether the output is de-identified for your purpose is a question
  for a privacy officer or an expert determination.
- Output is checked against the XSD, not against the NEMSIS Schematron rules.
- Kept free-text fields (lab results, ECG interpretation, custom element definitions) are
  assumed not to name anyone. Set them to `SCRUB` or `BLANK` if your data says otherwise.
- Only EMSDataSet files. DEMDataSet (agency demographics) is not covered.
