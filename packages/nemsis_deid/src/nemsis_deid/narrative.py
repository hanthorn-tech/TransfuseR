"""Free-text scrubbing: a language model tags the identifiers and this module replaces them."""

import re
from collections.abc import Awaitable, Callable

TAGGING_PROMPT = """
You are a medical privacy expert.

<instructions>
Rewrite the provided EMS narrative by wrapping all Protected Health Information (PHI)
in <PHI type="..."></PHI> tags.

Do not change any clinical details, wording, spelling or punctuation.
Identify and tag the following types:
- name (any person: patient, family, crew, doctor)
- hospital (any medical facility, clinic or nursing home, including short names used as a destination)
- agency (fire departments, police departments and other EMS agencies)
- unit (any vehicle or unit identifier, e.g. 'M1', 'Unit 4', 'Engine 9', 'Ambulance 12')
- phone (phone numbers)
- address (street addresses, home locations)
- ssn (social security numbers)
- email (email addresses)
- date (specific dates of birth or events)
- id (record, account, licence or other identifying numbers)
- age (ages over 89)

Do NOT replace the text inside the tags. Only wrap it.
Example:
Input: Patient John Doe was transported to Mercy Hospital.
Output: Patient <PHI type="name">John Doe</PHI> was transported to <PHI type="hospital">Mercy Hospital</PHI>.

Return ONLY the rewritten narrative text, with no prefix and no explanation.
</instructions>
"""

# <PHI type="name">John Doe</PHI>
PHI_TAG = re.compile(r'<PHI type="([^"]+)">(.*?)</PHI>', re.DOTALL)


class ScrubError(ValueError):
    """The model's answer cannot be trusted, so the text must not be released."""


def _squash(text: str) -> str:
    return " ".join(text.split())


def replace_tags(original: str, tagged: str) -> str:
    """Swap each tagged span for its type in brackets: "Pt [NAME] taken to [HOSPITAL]"."""
    # the model may only add tags; anything else means it rewrote the narrative
    if _squash(PHI_TAG.sub(lambda m: m.group(2), tagged)) != _squash(original):
        raise ScrubError("tagged text does not match the original")
    replaced = PHI_TAG.sub(lambda m: f"[{m.group(1).strip().upper()}]", tagged)
    if "<PHI" in replaced or "</PHI>" in replaced:
        raise ScrubError("unbalanced PHI tag")
    return replaced


class LLMScrubber:
    """An async scrubber for Deidentifier.adeidentify, built on any chat model."""

    def __init__(self, complete: Callable[[str, str], Awaitable[str]]):
        # complete(system_prompt, user_text) -> the model's reply
        self.complete = complete

    async def __call__(self, text: str) -> str:
        tagged = await self.complete(TAGGING_PROMPT, text)
        return replace_tags(text, tagged.strip())
