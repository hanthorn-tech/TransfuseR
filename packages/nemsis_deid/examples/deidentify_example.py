"""De-identifies example_record.xml and every file in samples/, writing the results to output/."""

from pathlib import Path

from nemsis_deid import Deidentifier

HERE = Path(__file__).parent

# a real key is a secret; this one is only for the example
deid = Deidentifier(key=b"example-key-not-a-secret")

out = HERE / "output"
out.mkdir(exist_ok=True)
for source in [HERE / "example_record.xml", *sorted((HERE / "samples").glob("*.xml"))]:
    result = deid.deidentify(source.read_bytes())
    (out / source.name).write_bytes(result.xml)
    print(source.name, "dropped:", result.dropped or "nothing")
