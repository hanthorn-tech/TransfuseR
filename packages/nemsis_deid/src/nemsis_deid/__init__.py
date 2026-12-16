"""De-identification for NEMSIS v3 EMS data, driven by the NEMSIS schema."""

from nemsis_deid.catalog import Element, build_catalog, load_catalog
from nemsis_deid.engine import Deidentifier, Result
from nemsis_deid.narrative import LLMScrubber, ScrubError
from nemsis_deid.policy import (
    DEFAULT_POLICY,
    SURROGATE_NAMES_POLICY,
    Action,
    AttributeAction,
    Policy,
)

__all__ = [
    "DEFAULT_POLICY",
    "SURROGATE_NAMES_POLICY",
    "Action",
    "AttributeAction",
    "Deidentifier",
    "Element",
    "LLMScrubber",
    "Policy",
    "Result",
    "ScrubError",
    "build_catalog",
    "load_catalog",
]
