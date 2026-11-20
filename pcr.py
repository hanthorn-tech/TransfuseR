"""
PCR (Patient Care Report) data models for NEMSIS data.

Purpose:
    Defines the core data structures for storing EMS charts (PCRs).
    It handles two main forms of data:
    1.  **RawPCR**: The original, untouched XML/JSON received from the source.
    2.  **ParsedPCR**: A structured, flattened version optimized for our Rule Engine.

    This file is the "dictionary" for the entire application, defining what a
    Patient, Medication, or Vital Sign looks like in our system.

Key Concepts:
    - **NEMSIS 3.5**: The specific version of the standard we target.
    - **One-to-Many**: Many sections (like Medications) are lists because a patient
      can receive multiple medications.
    - **Flattening**: The process of taking deep XML structures (e.g., `eMedications.03`)
      and mapping them to readable names (e.g., `medication_given`).
"""

from collections import defaultdict
from datetime import UTC, datetime
from enum import StrEnum
from collections.abc import Iterator
from typing import Any, Literal, TypedDict
from uuid import UUID

from lxml.etree import _Element
from pydantic import BaseModel, ConfigDict, Field, field_validator
from pydantic_extra_types.mongo_object_id import MongoObjectId
from pydantic_xml import BaseXmlModel, attr, element, wrapped

class PCRStatus(StrEnum):
    """
    Processing status for PCR records.
    Tracks the lifecycle of a chart from ingestion to completion.
    """

    PENDING = "pending"  # Received but not processed
    INGESTED = "ingested"  # XML parsed successfully
    ERROR = "error"  # Something went wrong


# ============================================================================
# Parsed PCR Sections (Focused Fields)
# ============================================================================


class NemsisModel(BaseModel):
    def get_alias_map(self):

        def get_sort_timestamp(item):
            sort_key = _GROUP_SORT_KEYS.get(item.__class__)
            ts = getattr(item, sort_key)
            dt = None
            if ts and ts.val:
                if isinstance(ts.val, datetime):
                    dt = ts.val
                else:
                    try:
                        dt = datetime.fromisoformat(ts.val)
                    except (TypeError, ValueError):
                        pass
            if dt is None:
                dt = datetime.max.replace(tzinfo=UTC)
            elif dt.tzinfo is None:
                dt = dt.replace(tzinfo=UTC)
            return dt

        alias_map = {}
        for attr_name, field in self.__class__.model_fields.items():
            attr = getattr(self, attr_name)
            if field.alias:
                # this will catch more than just NEMSIS element fields, but that just means there's some clutter in the map
                alias_map[field.alias] = attr
            elif isinstance(attr, NemsisModel):
                # sub-models are flattened into their parent. These are single xml groups. Most of the EMSDataSet models here
                # do not bother to preserve these groups and they are instead already flattened and will fall into the category above.
                alias_map |= attr.get_alias_map()
            elif isinstance(attr, list):
                nm = next((item for item in attr if isinstance(item, NemsisModel)), None)
                if nm:
                    # lists of submodels produce columns (lists) for each field. These are xml groups that can occur many times in the document
                    flattened_fields = defaultdict(list)
                    items = attr
                    if nm.__class__ in _GROUP_SORT_KEYS:
                        items = sorted(attr, key=get_sort_timestamp)
                    maps = [x.get_alias_map() for x in items]
                    for m in maps:
                        for k, v in m.items():
                            if isinstance(v, list):
                                flattened_fields[k].extend(v)
                            else:
                                flattened_fields[k].append(v)
                    alias_map |= flattened_fields
        return alias_map


class ETimes(NemsisModel):


    model_config = ConfigDict(populate_by_name=True)

    incident_datetime: NEMSISValue[datetime] | None = Field(None, alias="eTimes_01")
    dispatch_notified_datetime: NEMSISValue[datetime] | None = Field(None, alias="eTimes_02")
    unit_notified_by_dispatch_datetime: NEMSISValue[datetime] | None = Field(None, alias="eTimes_03")
    dispatch_acknowledged_datetime: NEMSISValue[datetime] | None = Field(None, alias="eTimes_04")
    unit_en_route_datetime: NEMSISValue[datetime] | None = Field(None, alias="eTimes_05")
    unit_arrived_scene_datetime: NEMSISValue[datetime] | None = Field(None, alias="eTimes_06")
    arrived_patient_datetime: NEMSISValue[datetime] | None = Field(None, alias="eTimes_07")
    transfer_ems_agency_care_datetime: NEMSISValue[datetime] | None = Field(None, alias="eTimes_08")
    unit_left_scene_datetime: NEMSISValue[datetime] | None = Field(None, alias="eTimes_09")
    arrived_destination_datetime: NEMSISValue[datetime] | None = Field(None, alias="eTimes_11")
    transfer_destination_datetime: NEMSISValue[datetime] | None = Field(None, alias="eTimes_12")
    unit_back_in_service_datetime: NEMSISValue[datetime] | None = Field(None, alias="eTimes_13")


class EPatient(NemsisModel):


    model_config = ConfigDict(populate_by_name=True)

    patient_id: NEMSISValue[str] | None = Field(None, alias="ePatient_01")
    gender: NEMSISValue[str] | None = Field(None, alias="ePatient_13")
    race: list[NEMSISValue[str]] = Field(default_factory=list, alias="ePatient_14")
    age: NEMSISValue[int] | None = Field(None, alias="ePatient_15")
    age_units: NEMSISValue[str] | None = Field(None, alias="ePatient_16")
    date_of_birth: NEMSISValue[str] | None = Field(None, alias="ePatient_17")
    sex: NEMSISValue[str] | None = Field(None, alias="ePatient_25")


class EMedication(NemsisModel):


    model_config = ConfigDict(populate_by_name=True)

    record_id: str | None = Field(None, description="Stable per-record identifier assigned at parse time")
    xml_correlation_id: str | None = Field(
        None,
        description=(
            "The CorrelationID XML attribute on this eMedications.MedicationGroup element"
        ),
    )
    custom_fields: dict[str, CustomFieldValue] = Field(
        default_factory=dict,
        description="Custom elements (it*) extending this record, keyed by custom element ID.",
    )
    medication_datetime: NEMSISValue[datetime] | None = Field(None, alias="eMedications_01")
    medication_administered_prior: NEMSISValue[str] | None = Field(None, alias="eMedications_02")
    medication_given: NEMSISValue[str] | None = Field(None, alias="eMedications_03")
    medication_dosage: NEMSISValue[float] | None = Field(None, alias="eMedications_05")
    medication_dosage_units: NEMSISValue[str] | None = Field(None, alias="eMedications_06")
    medication_route: NEMSISValue[str] | None = Field(None, alias="eMedications_04")
    medication_response: list[NEMSISValue[str]] = Field(default_factory=list, alias="eMedications_07")
    crew_member_id: NEMSISValue[str] | None = Field(None, alias="eMedications_09")
    medication_authorization: NEMSISValue[str] | None = Field(None, alias="eMedications_11")
    medication_authorizing_physician: NEMSISValue[str] | None = Field(None, alias="eMedications_12")
    provider_name: str | None = Field(default=None, description="Resolved name of the provider")


class EProcedure(NemsisModel):


    model_config = ConfigDict(populate_by_name=True)

    record_id: str | None = Field(None, description="Stable per-record identifier assigned at parse time")
    xml_correlation_id: str | None = Field(
        None,
        description=(
            "The CorrelationID XML attribute on this eProcedures.ProcedureGroup element"
        ),
    )
    custom_fields: dict[str, CustomFieldValue] = Field(
        default_factory=dict,
        description="Custom elements (it*) extending this record, keyed by custom element ID.",
    )
    procedure_datetime: NEMSISValue[datetime] | None = Field(None, alias="eProcedures_01")
    procedure_performed_prior: NEMSISValue[str] | None = Field(None, alias="eProcedures_02")
    procedure: NEMSISValue[str] | None = Field(None, alias="eProcedures_03")
    procedure_size_type: NEMSISValue[str] | None = Field(None, alias="eProcedures_04")
    procedure_attempts: NEMSISValue[int] | None = Field(None, alias="eProcedures_05")
    procedure_successful: NEMSISValue[str] | None = Field(None, alias="eProcedures_06")
    procedure_complications: list[NEMSISValue[str]] = Field(default_factory=list, alias="eProcedures_07")
    procedure_response: NEMSISValue[str] | None = Field(None, alias="eProcedures_08")
    crew_member_id: NEMSISValue[str] | None = Field(None, alias="eProcedures_09")
    provider_name: str | None = Field(default=None, description="Resolved name of the provider")

    # PCRs stored before the model changed hold _07 as one object and _08 as a
    # one-element list

    # There was an error initially with the pydantic model causing eProcedures.07
    # and eProcedures.08 to be misinterpreted when they appeared in the legacy shape.
    @field_validator("procedure_complications", mode="before")
    @classmethod
    def _complications_may_be_a_single_value(cls, value: Any) -> Any:
        if value is None:
            return []
        return [value] if isinstance(value, dict) else value

    @field_validator("procedure_response", mode="before")
    @classmethod
    def _response_may_be_a_one_element_list(cls, value: Any) -> Any:
        if isinstance(value, list):
            return value[0] if value else None
        return value


class EVitals(NemsisModel):


    model_config = ConfigDict(populate_by_name=True)

    record_id: str | None = Field(None, description="Stable per-record identifier assigned at parse time")
    xml_correlation_id: str | None = Field(
        None,
        description=(
            "The CorrelationID XML attribute on this eVitals.VitalGroup element"),
    )
    custom_fields: dict[str, CustomFieldValue] = Field(
        default_factory=dict,
        description="Custom elements (it*) extending this record, keyed by custom element ID.",
    )
    vitals_datetime: NEMSISValue[datetime] | None = Field(None, alias="eVitals_01")
    obtained_prior: NEMSISValue[str] | None = Field(None, alias="eVitals_02")

    # CardiacRhythmGroup
    cardiac_rhythm: list[NEMSISValue[str]] = Field(default_factory=list, alias="eVitals_03")
    ecg_type: NEMSISValue[str] | None = Field(None, alias="eVitals_04")
    ecg_interpretation_method: list[NEMSISValue[str]] = Field(default_factory=list, alias="eVitals_05")

    # BloodPressureGroup
    systolic_bp: NEMSISValue[int] | None = Field(None, alias="eVitals_06")
    # diastolic bp can also have "P" or "p" as values so we don't get to mark this one as int
    diastolic_bp: NEMSISValue[str] | None = Field(None, alias="eVitals_07")
    bp_method: NEMSISValue[str] | None = Field(None, alias="eVitals_08")
    mean_arterial_pressure: NEMSISValue[int] | None = Field(None, alias="eVitals_09")

    # HeartRateGroup
    heart_rate: NEMSISValue[int] | None = Field(None, alias="eVitals_10")
    heart_rate_method: NEMSISValue[str] | None = Field(None, alias="eVitals_11")

    pulse_oximetry: NEMSISValue[int] | None = Field(None, alias="eVitals_12")
    pulse_rhythm: NEMSISValue[str] | None = Field(None, alias="eVitals_13")
    respiratory_rate: NEMSISValue[int] | None = Field(None, alias="eVitals_14")
    respiratory_effort: NEMSISValue[str] | None = Field(None, alias="eVitals_15")
    end_tidal_co2: NEMSISValue[float] | None = Field(None, alias="eVitals_16")
    carbon_monoxide: NEMSISValue[float] | None = Field(None, alias="eVitals_17")
    # can be either a number or high/low
    blood_glucose: NEMSISValue[str] | None = Field(None, alias="eVitals_18")

    # GlasgowScoreGroup
    # GCS is a neurological scale to record consciousness.
    # Scores range from 3 (deep coma) to 15 (fully alert).
    gcs_eye: NEMSISValue[int] | None = Field(None, alias="eVitals_19")
    gcs_verbal: NEMSISValue[int] | None = Field(None, alias="eVitals_20")
    gcs_motor: NEMSISValue[int] | None = Field(None, alias="eVitals_21")
    gcs_qualifier: list[NEMSISValue[str]] = Field(default_factory=list, alias="eVitals_22")
    total_gcs: NEMSISValue[int] | None = Field(None, alias="eVitals_23")

    # TemperatureGroup
    temperature: NEMSISValue[float] | None = Field(None, alias="eVitals_24")
    temperature_method: NEMSISValue[str] | None = Field(None, alias="eVitals_25")

    level_of_responsiveness: NEMSISValue[str] | None = Field(None, alias="eVitals_26")

    # PainScaleGroup
    pain_scale: NEMSISValue[int] | None = Field(None, alias="eVitals_27")
    pain_scale_type: NEMSISValue[str] | None = Field(None, alias="eVitals_28")

    # StrokeScaleGroup
    stroke_scale_result: NEMSISValue[str] | None = Field(None, alias="eVitals_29")
    stroke_scale_type: NEMSISValue[str] | None = Field(None, alias="eVitals_30")
    stroke_scale_score: NEMSISValue[int] | None = Field(None, alias="eVitals_34")

    reperfusion_checklist: NEMSISValue[str] | None = Field(None, alias="eVitals_31")
    apgar_score: NEMSISValue[int] | None = Field(None, alias="eVitals_32")
    revised_trauma_score: NEMSISValue[int] | None = Field(None, alias="eVitals_33")


class PatientComplaintGroup(NemsisModel):
    xml_correlation_id: str | None = Field(
        None, description="CorrelationID XML attribute on this eSituation.PatientComplaintGroup."
    )
    custom_fields: dict[str, CustomFieldValue] = Field(
        default_factory=dict,
        description="Custom elements (it*) extending this record, keyed by custom element ID.",
    )
    complaint_type: NEMSISValue[str] | None = Field(None, alias="eSituation_03")
    complaint: NEMSISValue[str] | None = Field(None, alias="eSituation_04")
    complaint_duration: NEMSISValue[int] | None = Field(None, alias="eSituation_05")
    time_units_duration_of_complaint: NEMSISValue[str] | None = Field(None, alias="eSituation_06")


class ESituation(NemsisModel):
    """Situation/complaint information from eSituation section."""

    model_config = ConfigDict(populate_by_name=True)

    date_symptom_onset: NEMSISValue[datetime] | None = Field(None, alias="eSituation_01")
    possible_injury: NEMSISValue[str] | None = Field(None, alias="eSituation_02")
    patient_complaints: list[PatientComplaintGroup] = Field(default_factory=list)
    # Symptom timing - critical for stroke/MI window calculations
    complaint_location: NEMSISValue[str] | None = Field(None, alias="eSituation_07")
    complaint_organ_system: NEMSISValue[str] | None = Field(None, alias="eSituation_08")
    primary_symptom: NEMSISValue[str] | None = Field(None, alias="eSituation_09")
    primary_symptom_text: str | None = Field(
        None, description="Derived display text for primary symptom"
    )
    other_symptoms: list[NEMSISValue[str]] = Field(default_factory=list, alias="eSituation_10")
    other_symptoms_text: list[str] = Field(
        default_factory=list, description="Derived display text for other associated symptoms"
    )
    provider_primary_impression: NEMSISValue[str] | None = Field(None, alias="eSituation_11")
    provider_primary_impression_text: str | None = Field(
        None, description="Derived display text for primary impression"
    )
    provider_secondary_impression: list[NEMSISValue[str]] = Field(
        default_factory=list, alias="eSituation_12"
    )
    provider_secondary_impressions_text: list[str] = Field(
        default_factory=list, description="Derived display text for secondary impressions"
    )
    initial_acuity: NEMSISValue[str] | None = Field(None, alias="eSituation_13")
    patient_activity: list[NEMSISValue[str]] = Field(default_factory=list, alias="eSituation_17")
    time_last_known_well: NEMSISValue[datetime] | None = Field(None, alias="eSituation_18")
    encounter_justification: NEMSISValue[str] | None = Field(None, alias="eSituation_19")
    work_related: NEMSISValue[str] | None = Field(None, alias="eSituation_14")
    occupation_industry: NEMSISValue[str] | None = Field(None, alias="eSituation_15")
    occupation: NEMSISValue[str] | None = Field(None, alias="eSituation_16")
    reason_for_interfacility_transfer: NEMSISValue[str] | None = Field(None, alias="eSituation_20")


class HospitalTeamActivationGroup(NemsisModel):
    xml_correlation_id: str | None = Field(
        None, description="CorrelationID XML attribute on this eDisposition.HospitalTeamActivationGroup."
    )
    custom_fields: dict[str, CustomFieldValue] = Field(
        default_factory=dict,
        description="Custom elements (it*) extending this record, keyed by custom element ID.",
    )
    prealert_team: NEMSISValue[str] | None = Field(None, alias="eDisposition_24")
    prealert_time: NEMSISValue[datetime] | None = Field(None, alias="eDisposition_25")


class EDisposition(NemsisModel):

    model_config = ConfigDict(populate_by_name=True)

    destination_code: NEMSISValue[str] | None = Field(None, alias="eDisposition_02")
    destination_facility: NEMSISValue[str] | None = Field(None, alias="eDisposition_01")
    destination_address: NEMSISValue[str] | None = Field(None, alias="eDisposition_03")
    destination_city: NEMSISValue[str] | None = Field(None, alias="eDisposition_04")
    destination_state: NEMSISValue[str] | None = Field(None, alias="eDisposition_05")
    destination_county: NEMSISValue[str] | None = Field(None, alias="eDisposition_06")
    destination_zip: NEMSISValue[str] | None = Field(None, alias="eDisposition_07")
    destination_country: NEMSISValue[str] | None = Field(None, alias="eDisposition_08")
    destination_gps: NEMSISValue[str] | None = Field(None, alias="eDisposition_09")
    destination_national_grid: NEMSISValue[str] | None = Field(None, alias="eDisposition_10")
    number_transported: NEMSISValue[str] | None = Field(None, alias="eDisposition_11")
    additional_transport_mode_descriptors: list[NEMSISValue[str]] = Field(default_factory=list, alias="eDisposition_18")
    unit_disposition: NEMSISValue[str] | None = Field(None, alias="eDisposition_27")
    patient_evaluation_care: NEMSISValue[str] | None = Field(None, alias="eDisposition_28")
    crew_disposition: NEMSISValue[str] | None = Field(None, alias="eDisposition_29")
    transport_disposition: NEMSISValue[str] | None = Field(None, alias="eDisposition_30")
    transport_disposition_text: str | None = Field(
        None, description="Derived display text for transport disposition"
    )
    refusal_reason: NEMSISValue[str] | None = Field(None, alias="eDisposition_31")
    how_patient_moved_to_ambulance: NEMSISValue[str] | None = Field(None, alias="eDisposition_13")
    position_of_patient_transport: NEMSISValue[str] | None = Field(None, alias="eDisposition_14")
    how_patient_moved_from_ambulance: NEMSISValue[str] | None = Field(None, alias="eDisposition_15")
    transport_method: NEMSISValue[str] | None = Field(None, alias="eDisposition_16")
    transport_mode_from_scene: NEMSISValue[str] | None = Field(None, alias="eDisposition_17")
    transport_descriptors: list[NEMSISValue[str]] = Field(default_factory=list, alias="eDisposition_18")
    final_acuity: NEMSISValue[str] | None = Field(None, alias="eDisposition_19")
    destination_reason: NEMSISValue[str] | None = Field(None, alias="eDisposition_20")
    destination_type: NEMSISValue[str] | None = Field(None, alias="eDisposition_21")
    inpatient_disposition: NEMSISValue[str] | None = Field(None, alias="eDisposition_22")
    hospital_capability: list[NEMSISValue[str]] = Field(default_factory=list, alias="eDisposition_23")
    prealerts: list[HospitalTeamActivationGroup] = Field(default_factory=list)
    disposition_instructions: NEMSISValue[str] | None = Field(None, alias="eDisposition_26")
    level_of_care: NEMSISValue[str] | None = Field(None, alias="eDisposition_32")
    level_of_care_text: str | None = Field(
        None, description="Derived display text for level of care"
    )

class CurrentMedsGroup(NemsisModel):
    xml_correlation_id: str | None = Field(
        None, description="CorrelationID XML attribute on this eHistory.CurrentMedsGroup."
    )
    custom_fields: dict[str, CustomFieldValue] = Field(
        default_factory=dict,
        description="Custom elements (it*) extending this record, keyed by custom element ID.",
    )
    current_medications: NEMSISValue[str] | None = Field(None, alias="eHistory_12")
    current_medications_dosage: NEMSISValue[float] = Field(None, alias="eHistory_13")
    current_medications_dosage_units: NEMSISValue[str] | None = Field(None, alias="eHistory_14")
    current_medications_route: NEMSISValue[str] | None = Field(None, alias="eHistory_15")
    current_medications_frequency: NEMSISValue[str] | None = Field(None, alias="eHistory_20")

class ImmunizationsGroup(NemsisModel):
    xml_correlation_id: str | None = Field(
        None, description="CorrelationID XML attribute on this eHistory.ImmunizationsGroup."
    )
    custom_fields: dict[str, CustomFieldValue] = Field(
        default_factory=dict,
        description="Custom elements (it*) extending this record, keyed by custom element ID.",
    )
    immunization_type: NEMSISValue[str] | None = Field(None, alias="eHistory_10")
    immunization_year: NEMSISValue[int] | None = Field(None, alias="eHistory_11")

class EHistory(NemsisModel):

    model_config = ConfigDict(populate_by_name=True)
    barriers_to_care: list[NEMSISValue[str]] = Field(default_factory=list, alias="eHistory_01")
    advance_directives: list[NEMSISValue[str]] = Field(default_factory=list, alias="eHistory_05")
    med_allergies: list[NEMSISValue[str]] = Field(default_factory=list, alias="eHistory_06")
    environmental_allergies: list[NEMSISValue[str]] = Field(default_factory=list, alias="eHistory_07")
    medical_surgical_history: list[NEMSISValue[str]] = Field(default_factory=list, alias="eHistory_08")
    history_obtained_from: list[NEMSISValue[str]] = Field(default_factory=list, alias="eHistory_09")
    immunization_groups: list[ImmunizationsGroup] = Field(default_factory=list)
    current_medication_groups: list[CurrentMedsGroup] = Field(default_factory=list)
    presence_emergency_information: NEMSISValue[str] | None = Field(None, alias="eHistory_16")
    alcohol_drug_use: list[NEMSISValue[str]] = Field(default_factory=list, alias="eHistory_17")
    pregnancy: NEMSISValue[str] | None = Field(None, alias="eHistory_18")
    last_oral_intake: NEMSISValue[str] = Field(None, alias="eHistory_19")



class ENarrative(NemsisModel):

    model_config = ConfigDict(populate_by_name=True)

    narrative: NEMSISValue[str] | None = Field(None, alias="eNarrative_01")


class EArrest(NemsisModel):

    model_config = ConfigDict(populate_by_name=True)

    cardiac_arrest: NEMSISValue[str] | None = Field(None, alias="eArrest_01")
    cardiac_arrest_etiology: NEMSISValue[str] | None = Field(None, alias="eArrest_02")
    resuscitation_attempted: list[NEMSISValue[str]] = Field(default_factory=list, alias="eArrest_03")
    arrest_witnessed_by: list[NEMSISValue[str]] = Field(default_factory=list, alias="eArrest_04")
    aed_use_prior_to_arrival: NEMSISValue[str] | None = Field(None, alias="eArrest_07")
    type_of_cpr_provided: list[NEMSISValue[str]] = Field(default_factory=list, alias="eArrest_09")
    therapeutic_hypothermia: NEMSISValue[str] | None = Field(None, alias="eArrest_10")
    first_monitored_arrest_rhythm: NEMSISValue[str] | None = Field(None, alias="eArrest_11")
    any_rosc: list[NEMSISValue[str]] = Field(default_factory=list, alias="eArrest_12")
    neurological_outcome: NEMSISValue[str] | None = Field(None, alias="eArrest_13")
    cardiac_arrest_datetime: NEMSISValue[datetime] | None = Field(None, alias="eArrest_14")
    resuscitation_discontinued_datetime: NEMSISValue[datetime] | None = Field(None, alias="eArrest_15")
    reason_resuscitation_discontinued: NEMSISValue[str] | None = Field(None, alias="eArrest_16")
    cardiac_rhythm_on_arrival: list[NEMSISValue[str]] = Field(default_factory=list, alias="eArrest_17")
    end_of_arrest_event: NEMSISValue[str] | None = Field(None, alias="eArrest_18")
    initial_cpr_datetime: NEMSISValue[datetime] | None = Field(None, alias="eArrest_19")
    who_first_initiated_cpr: NEMSISValue[str] | None = Field(None, alias="eArrest_20")
    who_first_applied_aed: NEMSISValue[str] | None = Field(None, alias="eArrest_21")
    who_first_defibrillated: NEMSISValue[str] | None = Field(None, alias="eArrest_22")


class EAirwayConfirmation(NemsisModel):

    model_config = ConfigDict(populate_by_name=True)
    xml_correlation_id: str | None = Field(
        None, description="CorrelationID XML attribute on this eAirway.ConfirmationGroup."
    )
    custom_fields: dict[str, CustomFieldValue] = Field(
        default_factory=dict,
        description="Custom elements (it*) extending this record, keyed by custom element ID.",
    )
    confirmation_datetime: NEMSISValue[datetime] | None = Field(None, alias="eAirway_02")
    device_being_confirmed: NEMSISValue[str] | None = Field(None, alias="eAirway_03")
    confirmation_method: list[NEMSISValue[str]] = Field(default_factory=list, alias="eAirway_04")
    tube_depth: NEMSISValue[int] | None = Field(None, alias="eAirway_05")
    type_of_individual_confirming: NEMSISValue[str] | None = Field(None, alias="eAirway_06")
    crew_member_id: NEMSISValue[str] | None = Field(None, alias="eAirway_07")


class EAirway(NemsisModel):

    model_config = ConfigDict(populate_by_name=True)
    indications: list[NEMSISValue[str]] = Field(default_factory=list, alias="eAirway_01")
    confirmations: list[EAirwayConfirmation] = Field(default_factory=list)
    complications: list[NEMSISValue[str]] = Field(default_factory=list, alias="eAirway_08")
    failed_airway_reasons: list[NEMSISValue[str]] = Field(default_factory=list, alias="eAirway_09")
    decision_datetime: NEMSISValue[datetime] | None = Field(None, alias="eAirway_10")
    attempts_abandoned_datetime: NEMSISValue[datetime] | None = Field(None, alias="eAirway_11")


class EInjurySeatGroup(NemsisModel):

    model_config = ConfigDict(populate_by_name=True)
    xml_correlation_id: str | None = Field(
        None, description="CorrelationID XML attribute on this eInjury.SeatGroup."
    )
    custom_fields: dict[str, CustomFieldValue] = Field(
        default_factory=dict,
        description="Custom elements (it*) extending this record, keyed by custom element ID.",
    )
    seat_location: NEMSISValue[str] | None = Field(None, alias="eInjury_26")
    seat_occupied: NEMSISValue[str] | None = Field(None, alias="eInjury_27")
    seatbelt_use: NEMSISValue[str] | None = Field(None, alias="eInjury_28")
    airbag_deployed: NEMSISValue[str] | None = Field(None, alias="eInjury_29")


class EInjuryCollisionGroup(NemsisModel):

    model_config = ConfigDict(populate_by_name=True)
    xml_correlation_id: str | None = Field(
        None, description="CorrelationID XML attribute on this eInjury.CollisionGroup."
    )
    custom_fields: dict[str, CustomFieldValue] = Field(
        default_factory=dict,
        description="Custom elements (it*) extending this record, keyed by custom element ID.",
    )
    acn_system: NEMSISValue[str] | None = Field(None, alias="eInjury_11")
    acn_incident_id: NEMSISValue[str] | None = Field(None, alias="eInjury_12")
    acn_phone: list[NEMSISValue[str]] = Field(default_factory=list, alias="eInjury_13")
    acn_datetime: NEMSISValue[datetime] | None = Field(None, alias="eInjury_14")
    acn_location: NEMSISValue[str] | None = Field(None, alias="eInjury_15")
    acn_body_type: NEMSISValue[str] | None = Field(None, alias="eInjury_16")
    acn_manufacturer: NEMSISValue[str] | None = Field(None, alias="eInjury_17")
    acn_make: NEMSISValue[str] | None = Field(None, alias="eInjury_18")
    acn_model: NEMSISValue[str] | None = Field(None, alias="eInjury_19")
    acn_model_year: NEMSISValue[str] | None = Field(None, alias="eInjury_20")
    acn_multiple_impacts: NEMSISValue[str] | None = Field(None, alias="eInjury_21")
    # I doubt we will need this, but as-is this is dropping an attribute for the velocity unit
    acn_delta_velocity: list[NEMSISValue[int]] = Field(default_factory=list, alias="eInjury_22")
    acn_high_prob_injury: NEMSISValue[str] | None = Field(None, alias="eInjury_23")
    acn_pdof: NEMSISValue[str] | None = Field(None, alias="eInjury_24")
    acn_rollover: NEMSISValue[str] | None = Field(None, alias="eInjury_25")
    seat_groups: list[EInjurySeatGroup] = Field(default_factory=list)


class EInjury(NemsisModel):

    model_config = ConfigDict(populate_by_name=True)

    cause_of_injury: list[NEMSISValue[str]] = Field(default_factory=list, alias="eInjury_01")
    mechanism_of_injury: list[NEMSISValue[str]] = Field(default_factory=list, alias="eInjury_02")
    trauma_triage_high_risk: list[NEMSISValue[str]] = Field(default_factory=list, alias="eInjury_03")
    trauma_triage_moderate_risk: list[NEMSISValue[str]] = Field(default_factory=list, alias="eInjury_04")
    vehicle_impact_area: NEMSISValue[str] | None = Field(None, alias="eInjury_05")
    patient_vehicle_location: NEMSISValue[str] | None = Field(None, alias="eInjury_06")
    occupant_safety_equipment: list[NEMSISValue[str]] = Field(default_factory=list, alias="eInjury_07")
    airbag_deployment: list[NEMSISValue[str]] = Field(default_factory=list, alias="eInjury_08")
    height_of_fall_feet: NEMSISValue[int] | None = Field(None, alias="eInjury_09")
    osha_ppe_used: list[NEMSISValue[str]] = Field(default_factory=list, alias="eInjury_10")
    # technically there's only one of these
    collision_groups: list[EInjuryCollisionGroup] = Field(default_factory=list)


class AbdomenGroup(NemsisModel):
    model_config = ConfigDict(populate_by_name=True)

    abdomen_location: NEMSISValue[str] | None = Field(None, alias="eExam_10")
    abdomen: list[NEMSISValue[str]] = Field(default_factory=list, alias="eExam_11")

class SpineGroup(NemsisModel):
    model_config = ConfigDict(populate_by_name=True)

    back_spine_location: NEMSISValue[str] | None = Field(None, alias="eExam_13")
    back_spine: list[NEMSISValue[str]] = Field(default_factory=list, alias="eExam_14")

class ExtremityGroup(NemsisModel):
    model_config = ConfigDict(populate_by_name=True)

    extremity_location: NEMSISValue[str] | None = Field(None, alias="eExam_15")
    extremities: list[NEMSISValue[str]] = Field(default_factory=list, alias="eExam_16")

class EyeGroup(NemsisModel):
    model_config = ConfigDict(populate_by_name=True)

    eye_location: NEMSISValue[str] | None = Field(None, alias="eExam_17")  # EyesAssessmentLocation
    eye: list[NEMSISValue[str]] = Field(default_factory=list, alias="eExam_18")

class LungGroup(NemsisModel):
    model_config = ConfigDict(populate_by_name=True)

    lung_location: NEMSISValue[str] | None = Field(None, alias="eExam_22")  # LungAssessmentLocation
    lung: list[NEMSISValue[str]] = Field(default_factory=list, alias="eExam_23")


class ChestGroup(NemsisModel):
    model_config = ConfigDict(populate_by_name=True)

    chest_location: NEMSISValue[str] | None = Field(None, alias="eExam_24")  # ChestAssessmentLocation
    chest: list[NEMSISValue[str]] = Field(default_factory=list, alias="eExam_25")


class EExamAssessment(NemsisModel):

    model_config = ConfigDict(populate_by_name=True)
    xml_correlation_id: str | None = Field(
        None,
        description=(
            "The CorrelationID XML attribute on this eExam.AssessmentGroup element"),
    )
    custom_fields: dict[str, CustomFieldValue] = Field(
        default_factory=dict,
        description="Custom elements (it*) extending this record, keyed by custom element ID.",
    )
    # Timestamp
    assessment_time: NEMSISValue[datetime] | None = Field(None, alias="eExam_03")

    skin: list[NEMSISValue[str]] = Field(default_factory=list, alias="eExam_04")
    head: list[NEMSISValue[str]] = Field(default_factory=list, alias="eExam_05")
    face: list[NEMSISValue[str]] = Field(default_factory=list, alias="eExam_06")
    neck: list[NEMSISValue[str]] = Field(default_factory=list, alias="eExam_07")
    heart: list[NEMSISValue[str]] = Field(default_factory=list, alias="eExam_09")
    abdomen_groups: list[AbdomenGroup] = Field(default_factory=list)
    pelvis_gu: list[NEMSISValue[str]] = Field(default_factory=list, alias="eExam_12")
    spine_groups: list[SpineGroup] = Field(default_factory=list)
    extremity_groups: list[ExtremityGroup] = Field(default_factory=list)
    eye_groups: list[EyeGroup] = Field(default_factory=list)
    lung_groups: list[LungGroup] = Field(default_factory=list)
    chest_groups: list[ChestGroup] = Field(default_factory=list)
    mental_status: list[NEMSISValue[str]] = Field(default_factory=list, alias="eExam_19")
    neurological: list[NEMSISValue[str]] = Field(default_factory=list, alias="eExam_20")


class EExam(NemsisModel):
    estimated_weight_kg: NEMSISValue[float] | None = Field(None, alias="eExam_01")
    length_tape_color: NEMSISValue[str] | None = Field(None, alias="eExam_02")
    assessments: list[EExamAssessment] = Field(default_factory=list)
    stroke_cva_symptoms_resolved: NEMSISValue[str] | None = Field(None, alias="eExam_21")


class EOutcome(NemsisModel):

    model_config = ConfigDict(populate_by_name=True)

    ed_disposition: NEMSISValue[str] | None = Field(None, alias="eOutcome_01")
    hospital_disposition: NEMSISValue[str] | None = Field(None, alias="eOutcome_02")
    ed_diagnosis: list[NEMSISValue[str]] = Field(default_factory=list, alias="eOutcome_10")
    hospital_admission_time: NEMSISValue[datetime] | None = Field(None, alias="eOutcome_11")
    hospital_diagnosis: list[NEMSISValue[str]] = Field(default_factory=list, alias="eOutcome_13")
    injury_severity_score: NEMSISValue[int] | None = Field(None, alias="eOutcome_21")

class DAgency(NemsisModel):
    """
    Agency information from dAgency NEMSIS section.
    """

    model_config = ConfigDict(populate_by_name=True)

    ems_agency_unique_state_id: NEMSISValue[str] | None = Field(None, alias="dAgency_01")
    ems_agency_number: NEMSISValue[str] | None = Field(None, alias="dAgency_02")
    ems_agency_name: NEMSISValue[str] | None = Field(None, alias="dAgency_03")
    ems_agency_state: NEMSISValue[str] | None = Field(None, alias="dAgency_04")


# ============================================================================
# Parsed PCR (Structured/Focused Fields)
# ============================================================================


class ERecord(NemsisModel):
    """NEMSIS Record and Software information from eRecord section."""

    model_config = ConfigDict(populate_by_name=True)

    record_number: NEMSISValue[str] | None = Field(None, alias="eRecord_01")
    # SoftwareApplicationGroup fields
    software_creator: NEMSISValue[str] | None = Field(None, alias="eRecord_02")
    software_name: NEMSISValue[str] | None = Field(None, alias="eRecord_03")
    software_version: NEMSISValue[str] | None = Field(None, alias="eRecord_04")


class ECrewMember(NemsisModel):
    """Crew member from eCrew section - for provider-level QA tracking."""

    model_config = ConfigDict(populate_by_name=True)

    xml_correlation_id: str | None = Field(
        None, description="CorrelationID XML attribute on this eCrew.CrewGroup."
    )
    custom_fields: dict[str, CustomFieldValue] = Field(
        default_factory=dict,
        description="Custom elements (it*) extending this record, keyed by custom element ID.",
    )
    crew_id: NEMSISValue[str] | None = Field(None, alias="eCrew_01")
    crew_level: NEMSISValue[str] | None = Field(None, alias="eCrew_02")
    crew_response_role: list[NEMSISValue[str]] = Field(default_factory=list, alias="eCrew_03")


class EProtocol(NemsisModel):
    """Protocol used during the call from eProtocols section."""

    model_config = ConfigDict(populate_by_name=True)

    xml_correlation_id: str | None = Field(
        None,
        description=(
            "CorrelationID XML attribute on this eProtocols.ProtocolGroup"),
    )
    custom_fields: dict[str, CustomFieldValue] = Field(
        default_factory=dict,
        description="Custom elements (it*) extending this record, keyed by custom element ID.",
    )
    protocol_used: NEMSISValue[str] | None = Field(None, alias="eProtocols_01")
    protocol_age_category: NEMSISValue[str] | None = Field(None, alias="eProtocols_02")


class EResponse(NemsisModel):
    """Unit/Agency response info from eResponse section."""

    model_config = ConfigDict(populate_by_name=True)

    agency_number: NEMSISValue[str] | None = Field(None, alias="eResponse_01")
    agency_name: NEMSISValue[str] | None = Field(None, alias="eResponse_02")
    pcr_number: NEMSISValue[str] | None = Field(None, alias="eResponse_03")
    type_of_service: NEMSISValue[str] | None = Field(None, alias="eResponse_05")
    primary_role: NEMSISValue[str] | None = Field(None, alias="eResponse_07")
    type_of_scene_delay: list[NEMSISValue[str]] = Field(default_factory=list, alias="eResponse_10")
    response_unit_id: NEMSISValue[str] | None = Field(None, alias="eResponse_13")
    unit_call_sign: NEMSISValue[str] | None = Field(None, alias="eResponse_14")
    # note: eResponse.15 is dead in NEMSIS 3.5
    level_of_care: NEMSISValue[str] | None = Field(None, alias="eResponse_15")
    level_of_care_text: str | None = Field(
        None, description="Derived display text for response level of care"
    )
    response_mode_to_scene: NEMSISValue[str] | None = Field(None, alias="eResponse_23")
    additional_response_mode: list[NEMSISValue[str]] = Field(default_factory=list, alias="eResponse_24")


class EDispatch(NemsisModel):
    """Dispatch information from eDispatch section."""

    model_config = ConfigDict(populate_by_name=True)

    dispatch_reason: NEMSISValue[str] | None = Field(None, alias="eDispatch_01")
    emd_performed: NEMSISValue[str] | None = Field(None, alias="eDispatch_02")
    emd_determinant_code: NEMSISValue[str] | None = Field(None, alias="eDispatch_03")
    dispatch_center_id: NEMSISValue[str] | None = Field(None, alias="eDispatch_04")
    dispatch_priority: NEMSISValue[str] | None = Field(None, alias="eDispatch_05")


class ESceneResponderGroup(NemsisModel):
    """Other EMS/Public Safety agencies at scene (eScene.ResponderGroup)."""

    model_config = ConfigDict(populate_by_name=True)
    xml_correlation_id: str | None = Field(
        None, description="CorrelationID XML attribute on this eScene.ResponderGroup."
    )
    custom_fields: dict[str, CustomFieldValue] = Field(
        default_factory=dict,
        description="Custom elements (it*) extending this record, keyed by custom element ID.",
    )
    other_agency_at_scene: NEMSISValue[str] | None = Field(None, alias="eScene_02")
    other_agency_id: NEMSISValue[str] | None = Field(None, alias="eScene_03")
    other_service_type: NEMSISValue[str] | None = Field(None, alias="eScene_04")
    first_other_agency_patient_care: NEMSISValue[str] | None = Field(None, alias="eScene_24")
    transferred_patient_to_from: NEMSISValue[str] | None = Field(None, alias="eScene_25")


class EScene(NemsisModel):
    """Scene information from eScene section."""

    model_config = ConfigDict(populate_by_name=True)

    first_ems_unit_on_scene: NEMSISValue[str] | None = Field(None, alias="eScene_01")
    responder_groups: list[ESceneResponderGroup] = Field(default_factory=list)
    initial_responder_arrival_datetime: NEMSISValue[datetime] | None = Field(None, alias="eScene_05")
    number_of_patients: NEMSISValue[str] | None = Field(None, alias="eScene_06")
    mass_casualty_incident: NEMSISValue[str] | None = Field(None, alias="eScene_07")
    triage_classification: NEMSISValue[str] | None = Field(None, alias="eScene_08")
    incident_location_type: NEMSISValue[str] | None = Field(None, alias="eScene_09")
    incident_facility_code: NEMSISValue[str] | None = Field(None, alias="eScene_10")
    scene_gps: NEMSISValue[str] | None = Field(None, alias="eScene_11")
    scene_national_grid: NEMSISValue[str] | None = Field(None, alias="eScene_12")
    incident_location_name: NEMSISValue[str] | None = Field(None, alias="eScene_13")
    mile_post_roadway: NEMSISValue[str] | None = Field(None, alias="eScene_14")
    incident_street_address: NEMSISValue[str] | None = Field(None, alias="eScene_15")
    incident_apartment: NEMSISValue[str] | None = Field(None, alias="eScene_16")
    incident_city: NEMSISValue[str] | None = Field(None, alias="eScene_17")
    incident_state: NEMSISValue[str] | None = Field(None, alias="eScene_18")
    incident_zip: NEMSISValue[str] | None = Field(None, alias="eScene_19")
    scene_cross_street: NEMSISValue[str] | None = Field(None, alias="eScene_20")
    incident_county: NEMSISValue[str] | None = Field(None, alias="eScene_21")
    incident_country: NEMSISValue[str] | None = Field(None, alias="eScene_22")
    incident_census_tract: NEMSISValue[str] | None = Field(None, alias="eScene_23")


class SignatureGroup(NemsisModel):
    """eOther.SignatureGroup — can occur multiple times (e.g. crew signature,
    patient/representative signature), so it carries a CorrelationID attribute."""

    model_config = ConfigDict(populate_by_name=True)
    xml_correlation_id: str | None = Field(
        None, description="CorrelationID XML attribute on this eOther.SignatureGroup."
    )
    custom_fields: dict[str, CustomFieldValue] = Field(
        default_factory=dict,
        description="Custom elements (it*) extending this record, keyed by custom element ID.",
    )
    type_of_person_signing: NEMSISValue[str] | None = Field(None, alias="eOther_12")
    signature_reason: list[NEMSISValue[str]] = Field(default_factory=list, alias="eOther_13")
    signature_datetime: NEMSISValue[datetime] | None = Field(None, alias="eOther_19")


class EOther(NemsisModel):
    model_config = ConfigDict(populate_by_name=True)
    review_requested: NEMSISValue[str] | None = Field(None, alias="eOther_01")
    signature_groups: list[SignatureGroup] = Field(default_factory=list)


class DeviceGroup(NemsisModel):
    model_config = ConfigDict(populate_by_name=True)
    xml_correlation_id: str | None = Field(
        None, description="CorrelationID XML attribute on this eDevice.DeviceGroup."
    )
    custom_fields: dict[str, CustomFieldValue] = Field(
        default_factory=dict,
        description="Custom elements (it*) extending this record, keyed by custom element ID.",
    )
    serial_number: NEMSISValue[str] | None = Field(None, alias="eDevice_01")
    device_event_time: NEMSISValue[datetime] | None = Field(None, alias="eDevice_02")
    event_types: list[NEMSISValue[str]] = Field(default_factory=list, alias="eDevice_03")
    # the omitted fields here are for waveform graphic data. not likely to be useful unless we can render them.
    ecg_lead: NEMSISValue[str] | None = Field(None, alias="eDevice_07")
    ecg_interpretation: NEMSISValue[str] | None = Field(None, alias="eDevice_08")
    type_of_shock: NEMSISValue[str] | None = Field(None, alias="eDevice_09")
    shock_or_pacing_energy: NEMSISValue[str] | None = Field(None, alias="eDevice_10")
    number_of_shocks: NEMSISValue[int] | None = Field(None, alias="eDevice_11")
    pacing_rate: NEMSISValue[int] | None = Field(None, alias="eDevice_12")



class ECustomResult(NemsisModel):
    model_config = ConfigDict(populate_by_name=True)
    custom_data_element_result: list[NEMSISValue[str]] = Field(
        default_factory=list, alias="eCustomResults_01"
    )
    custom_element_id_referenced: NEMSISValue[str] | None = Field(None, alias="eCustomResults_02")
    # eCustomResults.03: references  the CorrelationID of a standard NEMSIS
    # element/group elsewhere in the PCR being extended or the results_group_correlation_id
    # attribute below, on the anchor field's own ResultsGroup
    correlation_id: NEMSISValue[str] | None = Field(None, alias="eCustomResults_03")
    # The `CorrelationID` XML attribute on the <eCustomResults.ResultsGroup> itself.
    results_group_correlation_id: str | None = Field(default=None)


class ECustomConfig(NemsisModel):
    model_config = ConfigDict(populate_by_name=True)
    custom_element_id: str = attr("CustomElementID")
    custom_data_element_title: NEMSISValue[str] | None = Field(None, alias="eCustomConfiguration_01")
    custom_definition: NEMSISValue[str] | None = Field(None, alias="eCustomConfiguration_02")
    custom_data_type: NEMSISValue[str] | None = Field(None, alias="eCustomConfiguration_03")
    custom_data_element_recurrence: NEMSISValue[str] | None = Field(None, alias="eCustomConfiguration_04")
    custom_data_element_usage: NEMSISValue[str] | None = Field(None, alias="eCustomConfiguration_05")
    custom_data_element_potential_values: list[NEMSISValue[str]] = Field(default_factory=list, alias='eCustomConfiguration_06')
    custom_data_element_potential_not_values: list[NEMSISValue[str]] = Field(default_factory=list, alias='eCustomConfiguration_07')
    custom_data_element_potential_pertinent_negative_values: list[NEMSISValue[str]] = Field(default_factory=list, alias='eCustomConfiguration_08')
    custom_data_element_grouping_id: NEMSISValue[str] | None = Field(None, alias='eCustomConfiguration_09')


class EMSDataSetModel(BaseXmlModel):
    model_config = ConfigDict(
        populate_by_name=True,
        arbitrary_types_allowed=True,
    )

_NSMAP = {
    '': 'http://www.nemsis.org',
    'ns': "http://www.nemsis.org",
    'xsi': "http://www.w3.org/2001/XMLSchema-instance",
}

class CustomElementTitle(BaseXmlModel, ns='ns', nsmap=_NSMAP):
    nemsis_element: str | None = attr(default=None, name="nemsisElement")
    title: str


class CustomElementValues(BaseXmlModel, ns='ns', nsmap=_NSMAP):
    nemsis_code: str | None = attr(name="nemsisCode", default=None)
    description: str | None = attr(name="customValueDescription", default=None)
    value: str


class eCustomConfigurationGroup(EMSDataSetModel, ns='ns', nsmap=_NSMAP, tag='eCustomConfiguration.CustomGroup'):
    custom_element_id: str = attr("CustomElementID")
    custom_data_element_title: CustomElementTitle = element(tag="eCustomConfiguration.01", alias="eCustomConfiguration_01")
    custom_definition: str = element(tag="eCustomConfiguration.02", alias="eCustomConfiguration_02")
    custom_data_type: str = element(tag="eCustomConfiguration.03", alias="eCustomConfiguration_03")
    custom_data_element_recurrence: str = element(tag="eCustomConfiguration.04", alias="eCustomConfiguration_04")
    custom_data_element_usage: str = element(tag="eCustomConfiguration.05", alias="eCustomConfiguration_05")
    custom_data_element_potential_values: list[CustomElementValues] = element(tag='eCustomConfiguration.06', default_factory=list, alias="eCustomConfiguration_06")
    custom_data_element_potential_not_values: list[str] = element(tag='eCustomConfiguration.07', default_factory=list, alias="eCustomConfiguration_07")
    custom_data_element_potential_pertinent_negative_values: list[str] = element(tag='eCustomConfiguration.08', default_factory=list, alias="eCustomConfiguration_08")
    custom_data_element_grouping_id: str | None = element(tag='eCustomConfiguration.09', default=None, alias="eCustomConfiguration_09")


class ECustom(NemsisModel):
    """
    This is a combo of eCustomResults and eCustomConfiguration, the latter of which is outside the PCR in the XML.
    """
    custom_results: list[ECustomResult] = Field(default_factory=list)
    # mixing in the pydantic-xml model here because there are some unique attributes to preserve that we will need if
    # we ever need to do some
    custom_configuration: list[eCustomConfigurationGroup] = Field(default_factory=list)


class ScoringOverride(BaseModel):
    """Reviewer's decision to score a PCR as the primary or supporting unit.
    """

    unit_role: Literal["primary", "supporting"]
    reason: str
    by: str
    at: datetime



class ParsedPCR(MongoModel, NemsisModel):
    """
    Parsed PCR with structured fields extracted from NEMSIS data.

    **Purpose**: Performance & Querying.
    Unlike `RawPCR`, this model is indexed and optimized for the Rule Engine.
    It flattens key clinical data into a predictable structure, removing the
    complexity of traversing raw XML paths during rule execution.

    **Structure**:
    - Metadata (ID, Status, Agency)
    - Sections (Patient, Vitals, Medications, etc.)
    - QA Results (Review Queue, Evaluation)
    """

    model_config = ConfigDict(populate_by_name=True)

    incident_id: str | None = Field(..., description="Incident number from eResponse.03. Can be used to tie multiple PCRs from one scene together and is often used colloquially as the identifier when discussing calls even if not unique.")
    pcr_id: str = Field(..., description="Clinical PCR Number (from eRecord.01)")
    pcr_uuid: UUID | None = None
    """UUID attribute of the PatientCareReport element. This is increasingly being used as a cross-system id (eg to connect w/ hospitals),
    so we are preemptively extracting it although we use it for nothing at the moment"""
    raw_pcr_id: MongoObjectId = Field(..., description="Reference to the source RawPCR document ID")

    status: PCRStatus = Field(default=PCRStatus.INGESTED)

    # Agency Identity (Unwrapped for quick lookup)
    ems_agency_unique_state_id: str | None = Field(None, alias="dAgency_01")
    ems_agency_number: str | None = Field(None, alias="dAgency_02")
    ems_agency_state: str | None = Field(None, alias="dAgency_04")
    agency_id: MongoObjectId | None = Field(
        None, description="EMS agency identifier (Resolved ObjectId)"
    )
    # this is eSituation.04 for which eSituation.03 is 2803001 (Chief)
    chief_complaint: str | None = None

    # Parsed sections
    agency: DAgency | None = None
    times: ETimes | None = None
    record: ERecord = Field(default_factory=lambda: ERecord())
    patient: EPatient | None = None
    medications: list[EMedication] = Field(default_factory=list)
    procedures: list[EProcedure] = Field(default_factory=list)
    vitals: list[EVitals] = Field(default_factory=list)
    situation: ESituation | None = None
    disposition: EDisposition | None = None
    exams: EExam | None = None
    history: EHistory | None = None
    arrest: EArrest | None = None
    airway: EAirway | None = None
    injury: EInjury | None = None
    other: EOther | None = None
    payment: EPayment | None = None
    outcome: EOutcome | None = None
    crew: list[ECrewMember] = Field(default_factory=list)
    protocols: list[EProtocol] = Field(default_factory=list)
    response: EResponse | None = None
    dispatch: EDispatch | None = None
    scene: EScene | None = None
    narrative: ENarrative | None = None
    custom: ECustom | None = None
    devices: list[DeviceGroup] = Field(default_factory=list)

    # QA Workflow
    review_queue: ReviewQueue = Field(
        default_factory=lambda: ReviewQueue(), description="Review queue status"
    )

    # Metadata
    nemsis_version: str | None = Field(None, description="NEMSIS version of the source data")
    unit_id: str | None = Field(None, description="Unit/vehicle identifier")
    incident_datetime: datetime | None = Field(None, description="Incident date (from eTimes.01)")
    utc_offset_seconds: int | None = Field(None, description="Used to recover local times since db storage normalizes to UTC")
    is_deidentified: bool = Field(default=False)
    deid_metadata: DeidentificationMetadata | None = Field(default=None)
    created_at: datetime = Field(default_factory=lambda: datetime.now(UTC))

    # Additional extracted data (for fields not in specific sections)
    extra_fields: dict[str, Any] = Field(
        default_factory=dict,
        description="Additional extracted fields not in standard sections",
    )

    evaluation: PCREvaluation | None = None
    scoring_override: ScoringOverride | None = None

    _nemsis_elements: dict[str, Any] | None = None

    def get_element(self, element_name: str) -> str | NEMSISValue | list[NEMSISValue | None] | None:
        """
        gets the value(s) for a given element name. Note that this is a columnar view so many of these are returned as lists.
        For example, `pcr.get_element('eAirway_05')` will return a list of all eAirway.05 values in all eAirway.ConfirmationGroup groups

        Nones are included in the lists, so you can technically zip() related sets of element columns together, but at that point maybe
        consider just grabbing the object normally. I mostly wrote this to adapt some code that used to deal with the pcr data as a dictionary
        and needed to look up values from NEMSIS field names in fact/alias configs.
        """
        if not self._nemsis_elements:
            self._nemsis_elements = self.get_alias_map()
        return self._nemsis_elements.get(element_name)

    def _iter_correlated_records(self) -> Iterator[Any]:
        """Yields every parsed record that can carry a `CorrelationID`, i.e. every
        possible denormalization target. A record only qualifies if it declares
        `custom_fields` (so this stays in sync with the models automatically)."""
        buckets: list[Any] = [
            self.vitals,
            self.medications,
            self.procedures,
            self.crew,
            self.protocols,
            self.devices,
        ]
        if self.exams:
            # `exams` is a single EExam; the correlated records are its assessments
            buckets.append(self.exams.assessments)
        if self.situation:
            buckets.append(self.situation.patient_complaints)
        if self.history:
            buckets.append(self.history.current_medication_groups)
            buckets.append(self.history.immunization_groups)
        if self.airway:
            buckets.append(self.airway.confirmations)
        if self.injury:
            buckets.append(self.injury.collision_groups)
            # seat groups are nested one level deeper, inside each collision group
            for collision in self.injury.collision_groups or []:
                buckets.append(collision.seat_groups)
        if self.scene:
            buckets.append(self.scene.responder_groups)
        if self.other:
            buckets.append(self.other.signature_groups)
        if self.payment:
            buckets.append(self.payment.insurance_groups)
        if self.disposition:
            buckets.append(self.disposition.prealerts)

        for bucket in buckets:
            for record in bucket or []:
                if hasattr(record, "custom_fields"):
                    yield record

# maybe todo: push this down to the rest of the PCR so we don't need the parser
class EMSDataSetHeader(EMSDataSetModel, ns='ns', nsmap=_NSMAP):
    ems_agency_unique_state_id: str = wrapped("DemographicGroup", element(tag="dAgency.01"))
    ems_agency_number: str = wrapped("DemographicGroup", element(tag="dAgency.02"))
    ems_agency_state: str = wrapped("DemographicGroup", element(tag="dAgency.04"))
    # this custom config applies to all PCRs in the same header
    custom_configurations: list[eCustomConfigurationGroup] = wrapped("eCustomConfiguration", element(tag="eCustomConfiguration.CustomGroup"))
    patient_care_reports_raw: list[_Element] = element(tag="PatientCareReport")


class EMSDataSet(EMSDataSetModel, tag="EMSDataSet", ns='ns', nsmap=_NSMAP):
    """
    Top level container model for PCRs and custom configs. Technically an EMSDataSet can contain many PCRs from multiple
    agencies, but best practice according to NEMSIS is to send 1 PCR per file. This is not in use yet.
    """
    headers: list[EMSDataSetHeader] = element(tag="Header")


