import json
from datetime import datetime
from functools import lru_cache
from pathlib import Path
from typing import Any, get_origin, Tuple
from uuid import UUID

import structlog
from pydantic import BaseModel
from pydantic_extra_types.mongo_object_id import MongoObjectId
from pymongo.asynchronous.database import AsyncDatabase

from pcr import (
    _NSMAP,
    AbdomenGroup,
    ChestGroup,
    CurrentMedsGroup,
    DAgency,
    DeviceGroup,
    EAirway,
    EAirwayConfirmation,
    EArrest,
    ECrewMember,
    ECustom,
    ECustomResult,
    EDispatch,
    EDisposition,
    EExam,
    EExamAssessment,
    EHistory,
    EInjury,
    EInjuryCollisionGroup,
    EInjurySeatGroup,
    EMedication,
    EMSDataSetHeader,
    ENarrative,
    EOther,
    EOutcome,
    EPatient,
    EPayment,
    EProcedure,
    EProtocol,
    ERecord,
    EResponse,
    EScene,
    ESceneResponderGroup,
    ESituation,
    ETimes,
    EVitals,
    ExtremityGroup,
    EyeGroup,
    HospitalTeamActivationGroup,
    ImmunizationsGroup,
    InsuranceGroup,
    LungGroup,
    ParsedPCR,
    PatientComplaintGroup,
    PCRStatus,
    SignatureGroup,
    SpineGroup,
    eCustomConfigurationGroup,
)

from .xpath_utils import XPathExtractor

logger = structlog.getLogger(__name__)


class PCRMetadata(BaseModel):
    agency_id: MongoObjectId | None
    pcr_id: str
    pcr_uuid: UUID | None = None
    incident_id: str | None
    ems_agency_unique_state_id: str
    ems_agency_number: str
    ems_agency_state: str
    ems_agency_name: str | None
    nemsis_version: str


class NEMSISParser:
    """Parser for NEMSIS XML data using XPath for extraction and Pydantic models.

    This class bridges the gap between raw XML and our internal `ParsedPCR` domain model.
    It handles namespace stripping, version detection, and null-safe value extraction.
    """

    def __init__(self):
        """Initialize parser and load local code-description lookup maps.

        Lookup files provide user-friendly labels for coded values used in
        selected text-enrichment fields.
        """
        self.icd10_map = {}
        self.nemsis_enum_map = {}
        self.MULTI_VALUE_FIELDS = {
            "eSituation": [
                "eSituation.10",  # Other Associated Symptoms
                "eSituation.12",  # Provider's Secondary Impressions
                "eSituation.17",  # Patient Activity
            ],
            "eExam": [
                "eExam.04",
                "eExam.05",
                "eExam.06",
                "eExam.07",
                "eExam.09",
                "eExam.11",
                "eExam.12",
                "eExam.14",
                "eExam.16",
                "eExam.18",
                "eExam.19",
                "eExam.20",
                "eExam.21",
                "eExam.23",
                "eExam.25",
            ],
        }


    def _extract_fields_from_element(self, group: Any, model_class: Any) -> dict:
        """Generic helper to extract fields from an lxml Element for a given model.

        Args:
            group (Any): The XML element (group) to search inside.
            model_class (Any): The Pydantic model definition (e.g., EMedication).

        Returns:
            dict: Data dictionary ready to instantiate the model.
        """
        data = {}

        for _, field_info in model_class.model_fields.items():
            alias = field_info.alias
            if not alias:
                continue

            # Convert storage format (underscore) back to NEMSIS format (dot) for
            # XML lookup
            xml_tag = alias.replace("_", ".")

            is_list = get_origin(field_info.annotation) is list

            nemsis_val_type_arg = get_nemsis_val_type_arg(field_info)

            # Search relative to the group element
            elements = group.findall(f".//ns:{xml_tag}", namespaces=_NSMAP)

            items = []
            for el in elements:
                item_data = {}
                if el.text:
                    val = _cast_val(xml_tag, el.text, nemsis_val_type_arg)
                    item_data["val"] = val
                if el.get("NV"):
                    item_data["nv"] = el.get("NV")
                if el.get("PN"):
                    item_data["pn"] = el.get("PN")
                if el.get("CorrelationID"):
                    item_data["correlation_id"] = el.get("CorrelationID")
                if el.get("CodeType"):
                    item_data["code_type"] = el.get("CodeType")

                # Only add if we have some data
                if item_data:
                    items.append(item_data)

            if items:
                if is_list:
                    data[alias] = items
                else:
                    data[alias] = items[0]

        return data

    def _extract_fields_from_root(
        self, extractor: XPathExtractor, model_class: Any, root_xpath: str
    ) -> dict:
        """Generic helper to extract fields from the Root Document for a model.

        Used for singleton sections (e.g., ePatient, eTimes).

        Args:
            extractor (XPathExtractor): The extractor instance for the XML tree.
            model_class (Any): The Pydantic model class.
            root_xpath (str): The root XPath for the section.

        Returns:
            dict: Extracted data for the model.
        """
        data = {}
        for _, field_info in model_class.model_fields.items():
            alias = field_info.alias
            if not alias:
                continue

            # Convert storage format (underscore) back to NEMSIS format (dot) for
            # XML lookup
            xml_tag = alias.replace("_", ".")

            is_list = get_origin(field_info.annotation) is list
            nemsis_val_type_arg = get_nemsis_val_type_arg(field_info)

            xpath = f"{root_xpath}//ns:{xml_tag}"

            # extractor.get_elements_with_attrs returns dicts with 'val', 'nv', 'pn' keys
            elements = extractor.get_elements_with_attrs(xpath)

            if elements:
                for el in elements:
                    if 'val' in el:
                        el['val'] = _cast_val(xml_tag, el['val'], nemsis_val_type_arg)
                if is_list:
                    data[alias] = elements
                else:
                    data[alias] = elements[0]

        return data

    def _get_field_value(self, extractor: XPathExtractor, section: str, alias: str):
        """Extract single or multiple values based on field type.

        Args:
            extractor (XPathExtractor): The extractor instance.
            section (str): The XML section name.
            alias (str): The field alias (NEMSIS tag).

        Returns:
            Any: The extracted value or list of values.
        """
        # Check standard sections
        if alias in self.MULTI_VALUE_FIELDS.get(section, []):
            elements = extractor.get_list(f"//ns:{section}//{alias}")
            return [e.text for e in elements if e.text] if elements else []

        # Default single value
        return extractor.get_value(f"//ns:{section}//{alias}")

    async def parse(
        self,
        xml_content: bytes,
        raw_pcr_id: MongoObjectId,
        db: AsyncDatabase | None = None,
        nemsis_version: str = '3.5.1',
    ) -> ParsedPCR:
        """Parse NEMSIS XML and return a ParsedPCR model.

        Args:
            xml_content (bytes): The raw XML content.
            raw_pcr_id (str): The ID of the generic `RawPCR` record this parses.
            db (AsyncDatabase, optional): Database connection for agency lookup.

        Returns:
            ParsedPCR: A structured Pydantic object ready for MongoDB.
        """
        extractor = XPathExtractor(xml_content)

        pcr_metadata = await self._parse_metadata(db, extractor, nemsis_version)

        # Business IDs (Strings)
        incident_id = pcr_metadata.incident_id
        pcr_id = pcr_metadata.pcr_id

        # Parse sections
        record = self._parse_record(extractor)
        agency = self._parse_agency(extractor)

        # Multi-Tenancy (Lookup ObjectId from DB)
        agency_id = pcr_metadata.agency_id
        roster_map = {}

        # Agency ID components (unwrapped for lookup and root-level storage)
        ems_agency_unique_state_id = pcr_metadata.ems_agency_unique_state_id
        ems_agency_number = pcr_metadata.ems_agency_number
        ems_agency_state = pcr_metadata.ems_agency_state

        times = self._parse_times(extractor)
        patient = self._parse_patient(extractor)
        vitals = self._parse_vitals(extractor)
        situation = self._parse_situation(extractor)
        disposition = self._parse_disposition(extractor)
        medications = self._parse_medications(extractor)
        procedures = self._parse_procedures(extractor)
        exams = self._parse_exams(extractor)
        history = self._parse_history(extractor)
        arrest = self._parse_arrest(extractor)
        airway = self._parse_airway(extractor)
        injury = self._parse_injury(extractor)
        other = self._parse_other(extractor)
        payment = self._parse_payment(extractor)
        outcome = self._parse_outcome(extractor)
        crew = self._parse_crew(extractor)
        protocols = self._parse_protocols(extractor)
        response = self._parse_response(extractor)
        dispatch = self._parse_dispatch(extractor)
        scene = self._parse_scene(extractor)
        devices = self._parse_devices(extractor)

        chief_complaint = None
        if situation and situation.patient_complaints:
            for complaint_group in situation.patient_complaints:
                if complaint_group and complaint_group.complaint and complaint_group.complaint.has_value and not chief_complaint:
                    # take the first value we find just to have something
                    chief_complaint = complaint_group.complaint.val
                if complaint_group and complaint_group.complaint and complaint_group.complaint.has_value and complaint_group.complaint_type and complaint_group.complaint_type.val == '2803001':
                    # if we find an explicitly marked chief complaint, take it and bail
                    chief_complaint = complaint_group.complaint.val
                    break

        custom_configurations = self._extract_custom_config(extractor)
        custom_results = self._extract_custom_results(extractor)
        custom = None
        if custom_results or custom_configurations:
            custom = ECustom(custom_results=custom_results, custom_configuration=custom_configurations)

        # Extract narrative
        narrative = self._parse_narrative(extractor)

        # Extract extra metadata
        unit_id = (
            response.response_unit_id.val
            if response and response.response_unit_id
            else extractor.get_value("//ns:eResponse.13")
        )

        incident_datetime = None
        if times and times.incident_datetime and times.incident_datetime.has_value:
            incident_datetime = times.incident_datetime.val

        utc_offset = None
        time_for_offset = None
        if incident_datetime:
            time_for_offset = incident_datetime
        elif times and times.unit_notified_by_dispatch_datetime:
            time_for_offset = times.unit_notified_by_dispatch_datetime.val
        if time_for_offset:
            utc_offset = time_for_offset.utcoffset().total_seconds()

        parsed = ParsedPCR(
            incident_id=incident_id,
            pcr_id=pcr_id,
            pcr_uuid=pcr_metadata.pcr_uuid,
            raw_pcr_id=raw_pcr_id,
            agency_id=agency_id,
            ems_agency_unique_state_id=ems_agency_unique_state_id,
            ems_agency_number=ems_agency_number,
            ems_agency_state=ems_agency_state,
            ems_agency_name=pcr_metadata.ems_agency_name,
            chief_complaint=chief_complaint,
            agency=agency,
            times=times,
            record=record,
            patient=patient,
            vitals=vitals,
            situation=situation,
            disposition=disposition,
            medications=medications,
            procedures=procedures,
            exams=exams,
            history=history,
            arrest=arrest,
            airway=airway,
            injury=injury,
            other=other,
            payment=payment,
            outcome=outcome,
            crew=crew,
            protocols=protocols,
            response=response,
            dispatch=dispatch,
            scene=scene,
            narrative=narrative,
            nemsis_version=nemsis_version,
            unit_id=unit_id,
            incident_datetime=incident_datetime,
            custom=custom,
            devices=devices,
            utc_offset_seconds=utc_offset,
        )

        parsed.denormalize_custom_fields()
        return parsed

    async def _parse_metadata(self, db, extractor: XPathExtractor, nemsis_version = '3.5.1') -> PCRMetadata:
        pcr_id = extractor.get_value("//ns:eRecord.01")
        pcr_uuid = extractor.get_value("//ns:PatientCareReport/@UUID")
        incident_id = extractor.get_value("//ns:eResponse.03")
        ems_agency_unique_state_id = extractor.get_value("//ns:dAgency.01")
        ems_agency_number = extractor.get_value("//ns:dAgency.02")
        ems_agency_state = extractor.get_value("//ns:dAgency.04")
        agency_id, agency_display_name = await self._lookup_agency(db, ems_agency_unique_state_id, ems_agency_state)
        return PCRMetadata(
            agency_id=agency_id,
            pcr_id=pcr_id,
            pcr_uuid=pcr_uuid,
            incident_id=incident_id,
            ems_agency_unique_state_id=ems_agency_unique_state_id,
            ems_agency_number=ems_agency_number,
            ems_agency_state=ems_agency_state,
            ems_agency_name=agency_display_name,
            nemsis_version=nemsis_version,
        )


    def _parse_agency(self, extractor: XPathExtractor) -> DAgency | None:
        """Extract `dAgency` section."""
        data = self._extract_fields_from_root(extractor, DAgency, "//ns:DemographicGroup")
        return DAgency(**data) if data else None

    def _parse_history(self, extractor: XPathExtractor) -> EHistory | None:
        """Extract `eHistory` section."""
        data = self._extract_fields_from_root(extractor, EHistory, "//ns:eHistory")
        current_med_groups = extractor.get_list("//ns:eHistory.CurrentMedsGroup")
        current_meds = []
        for group in current_med_groups:
            d = self._extract_fields_from_element(group, CurrentMedsGroup)
            if d:
                group_correlation_id = group.get("CorrelationID")
                if group_correlation_id:
                    d["xml_correlation_id"] = group_correlation_id
                current_meds.append(CurrentMedsGroup(**d))
        if current_meds:
            data['current_medication_groups'] = current_meds
        immu_groups = extractor.get_list("//ns:eHistory.ImmunizationsGroup")
        immus = []
        for group in immu_groups:
            d = self._extract_fields_from_element(group, ImmunizationsGroup)
            if d:
                group_correlation_id = group.get("CorrelationID")
                if group_correlation_id:
                    d["xml_correlation_id"] = group_correlation_id
                immus.append(ImmunizationsGroup(**d))
        if immus:
            data['immunization_groups'] = immus

        return EHistory(**data) if data else None

    def _parse_arrest(self, extractor: XPathExtractor) -> EArrest | None:
        """Extract `eArrest` section."""
        data = self._extract_fields_from_root(extractor, EArrest, "//ns:eArrest")
        return EArrest(**data) if data else None

    def _parse_narrative(self, extractor: XPathExtractor) -> ENarrative | None:
        """Extract `eNarrative` section."""
        data = self._extract_fields_from_root(extractor, ENarrative, "//ns:eNarrative")
        return ENarrative(**data) if data else None

    def _parse_airway(self, extractor: XPathExtractor) -> EAirway | None:
        """Extract `eAirway` and nested `eAirway.ConfirmationGroup` entries."""
        data = self._extract_fields_from_root(extractor, EAirway, "//ns:eAirway")

        # Handle Confirmations
        conf_groups = extractor.get_list("//ns:eAirway.ConfirmationGroup")
        confirmations = []
        for group in conf_groups:
            c_data = self._extract_fields_from_element(group, EAirwayConfirmation)
            if c_data:
                group_correlation_id = group.get("CorrelationID")
                if group_correlation_id:
                    c_data["xml_correlation_id"] = group_correlation_id
                confirmations.append(EAirwayConfirmation(**c_data))

        if confirmations:
            data["confirmations"] = confirmations

        return EAirway(**data) if data else None

    def _parse_injury(self, extractor: XPathExtractor) -> EInjury | None:
        """Extract `eInjury` including collision/seat nested groups."""
        data = self._extract_fields_from_root(extractor, EInjury, "//ns:eInjury")

        # Handle Collision Groups
        c_groups = extractor.get_list("//ns:eInjury.CollisionGroup")
        collision_groups = []
        for c_group in c_groups:
            c_data = self._extract_fields_from_element(c_group, EInjuryCollisionGroup)

            # Handle Nested Seat Groups
            seat_groups = []
            s_groups = c_group.findall(".//ns:eInjury.SeatGroup")
            for s_group in s_groups:
                s_data = self._extract_fields_from_element(s_group, EInjurySeatGroup)
                if s_data:
                    group_correlation_id = s_group.get("CorrelationID")
                    if group_correlation_id:
                        s_data["xml_correlation_id"] = group_correlation_id
                    seat_groups.append(EInjurySeatGroup(**s_data))

            if seat_groups:
                c_data["seat_groups"] = seat_groups

            if c_data:
                group_correlation_id = c_group.get("CorrelationID")
                if group_correlation_id:
                    c_data["xml_correlation_id"] = group_correlation_id
                collision_groups.append(EInjuryCollisionGroup(**c_data))

        if collision_groups:
            data["collision_groups"] = collision_groups

        return EInjury(**data) if data else None

    def _parse_outcome(self, extractor: XPathExtractor) -> EOutcome | None:
        """Extract eOutcome section."""
        data = self._extract_fields_from_root(extractor, EOutcome, "//ns:eOutcome")
        return EOutcome(**data) if data else None

    def _parse_other(self, extractor: XPathExtractor) -> EOther | None:
        data = self._extract_fields_from_root(extractor, EOther, "//ns:eOther")

        sig_groups = extractor.get_list("//ns:eOther.SignatureGroup")
        signatures = []
        for group in sig_groups:
            d = self._extract_fields_from_element(group, SignatureGroup)
            if d:
                group_correlation_id = group.get("CorrelationID")
                if group_correlation_id:
                    d["xml_correlation_id"] = group_correlation_id
                signatures.append(SignatureGroup(**d))
        if signatures:
            data["signature_groups"] = signatures

        return EOther(**data) if data else None

    def _parse_payment(self, extractor: XPathExtractor) -> EPayment | None:
        """Extract `ePayment.InsuranceGroup` entries."""
        insurance_groups = extractor.get_list("//ns:ePayment.InsuranceGroup")
        insurances = []
        for group in insurance_groups:
            d = self._extract_fields_from_element(group, InsuranceGroup)
            if d:
                group_correlation_id = group.get("CorrelationID")
                if group_correlation_id:
                    d["xml_correlation_id"] = group_correlation_id
                insurances.append(InsuranceGroup(**d))
        if not insurances:
            return None
        return EPayment(insurance_groups=insurances)

    def _parse_exams(self, extractor: XPathExtractor) -> EExam | None:
        """Extract eExam.AssessmentGroup with PN/NV attributes."""
        data = self._extract_fields_from_root(extractor, EExam, "//ns:eExam")
        exam_assessments = []
        groups = extractor.get_list("//ns:eExam.AssessmentGroup")
        for group in groups:
            assessment_data = self._extract_fields_from_element(group, EExamAssessment)

            exam_groups = {
                (".//ns:eExam.AbdomenGroup", AbdomenGroup, 'abdomen_groups'),
                (".//ns:eExam.SpineGroup", SpineGroup, 'spine_groups'),
                (".//ns:eExam.ExtremityGroup", ExtremityGroup, 'extremity_groups'),
                (".//ns:eExam.EyeGroup", EyeGroup, 'eye_groups'),
                (".//ns:eExam.LungGroup", LungGroup, 'lung_groups'),
                (".//ns:eExam.ChestGroup", ChestGroup, 'chest_groups'),
            }
            for xpath, model, field in exam_groups:
                exam_assessment_groups = extractor.get_list(xpath)
                assessment_dicts = []
                for exam_group in exam_assessment_groups:
                    exam_group_data = self._extract_fields_from_element(exam_group, model)
                    if exam_group_data:
                        assessment_dicts.append(exam_group_data)
                if assessment_dicts:
                    assessment_data[field] = assessment_dicts
            if assessment_data:
                group_correlation_id = group.get("CorrelationID")
                if group_correlation_id:
                    assessment_data["xml_correlation_id"] = group_correlation_id
                exam_assessments.append(EExamAssessment(**assessment_data))
        if exam_assessments:
            data['assessments'] = exam_assessments
        return EExam(**data) if data else None

    def _parse_times(self, extractor: XPathExtractor) -> ETimes | None:
        """Extract singleton `eTimes` section."""
        data = self._extract_fields_from_root(extractor, ETimes, "//ns:eTimes")
        return ETimes(**data) if data else None

    def _parse_patient(self, extractor: XPathExtractor) -> EPatient | None:
        """Extract singleton `ePatient` section."""
        data = self._extract_fields_from_root(extractor, EPatient, "//ns:ePatient")
        return EPatient(**data) if data else None

    def _parse_vitals(self, extractor: XPathExtractor) -> list[EVitals]:
        """Extract repeating `eVitals.VitalGroup` entries."""
        vitals = []
        groups = extractor.get_list("//ns:eVitals.VitalGroup")
        for i, group in enumerate(groups):
            data = self._extract_fields_from_element(group, EVitals)
            if data:
                data["record_id"] = f"v{i}"
                group_correlation_id = group.get("CorrelationID")
                if group_correlation_id:
                    data["xml_correlation_id"] = group_correlation_id
                vitals.append(EVitals(**data))
        return vitals

    def _parse_situation(self, extractor: XPathExtractor) -> ESituation | None:
        """Extract `eSituation` and derive friendly text fields from code maps."""
        data = self._extract_fields_from_root(extractor, ESituation, "//ns:eSituation")

        complaint_groups = extractor.get_list("//ns:eSituation.PatientComplaintGroup")
        complaints = []
        for complaint_group in complaint_groups:
            complaint_data = self._extract_fields_from_element(
                complaint_group, PatientComplaintGroup
            )
            if complaint_data:
                group_correlation_id = complaint_group.get("CorrelationID")
                if group_correlation_id:
                    complaint_data["xml_correlation_id"] = group_correlation_id
                complaints.append(PatientComplaintGroup(**complaint_data))
        if complaints:
            data["patient_complaints"] = complaints
        if data:
            # Inject Display Text for primary symptom
            self._enrich_coded_field(data, "eSituation_09", "primary_symptom_text", "icd10")

            # Inject Display Text for other symptoms
            if "eSituation_10" in data and isinstance(data["eSituation_10"], list):
                other_texts = [
                    (
                        self._get_description(s_obj.get("val"), "icd10") or s_obj.get("val")
                        if s_obj.get("val")
                        else None
                    )
                    for s_obj in data["eSituation_10"]
                ]
                data["other_symptoms_text"] = [t for t in other_texts if t]
            else:
                data["other_symptoms_text"] = []

            # Inject Display Text for primary impression
            self._enrich_coded_field(
                data, "eSituation_11", "provider_primary_impression_text", "icd10"
            )

            # Inject Display Text for secondary impressions
            if "eSituation_12" in data and isinstance(data["eSituation_12"], list):
                secondary_texts = [
                    (
                        self._get_description(s_obj.get("val"), "icd10") or s_obj.get("val")
                        if s_obj.get("val")
                        else None
                    )
                    for s_obj in data["eSituation_12"]
                ]
                data["provider_secondary_impressions_text"] = [t for t in secondary_texts if t]
            else:
                data["provider_secondary_impressions_text"] = []

        return ESituation(**data) if data else None

    def _parse_disposition(self, extractor: XPathExtractor) -> EDisposition | None:
        """Extract `eDisposition` and derive text labels for key coded fields."""
        data = self._extract_fields_from_root(extractor, EDisposition, "//ns:eDisposition")

        prealert_groups = extractor.get_list("//ns:eDisposition.HospitalTeamActivationGroup")
        prealerts = []
        for group in prealert_groups:
            d = self._extract_fields_from_element(group, HospitalTeamActivationGroup)
            if d:
                group_correlation_id = group.get("CorrelationID")
                if group_correlation_id:
                    d["xml_correlation_id"] = group_correlation_id
                prealerts.append(d)
        if prealerts:
            data["prealerts"] = prealerts
        if data:
            # Inject Display Text for transport disposition
            if "eDisposition_30" in data:
                code = data["eDisposition_30"].get("val")
                if code:
                    description = self._get_description(code, "nemsis", "eDisposition.30")
                    # Always set text field - use description or fallback to code
                    data["transport_disposition_text"] = description if description else code
                else:
                    # No code present - set to None explicitly
                    data["transport_disposition_text"] = None
            else:
                data["transport_disposition_text"] = None

            # Inject Display Text for level of care
            if "eDisposition_32" in data:
                code = data["eDisposition_32"].get("val")
                if code:
                    description = self._get_description(code, "nemsis", "eDisposition.32")
                    # Always set text field - use description or fallback to code
                    data["level_of_care_text"] = description if description else code
                else:
                    # No code present - set to None explicitly
                    data["level_of_care_text"] = None
            else:
                data["level_of_care_text"] = None

        return EDisposition(**data) if data else None

    def _parse_medications(self, extractor: XPathExtractor) -> list[EMedication]:
        """Extract repeating `eMedications.MedicationGroup` entries."""
        meds = []
        groups = extractor.get_list("//ns:eMedications.MedicationGroup")
        for i, group in enumerate(groups):
            data = self._extract_fields_from_element(group, EMedication)
            if data:
                data["record_id"] = f"m{i}"
                group_correlation_id = group.get("CorrelationID")
                if group_correlation_id:
                    data["xml_correlation_id"] = group_correlation_id

                meds.append(EMedication(**data))
        return meds

    def _parse_procedures(self, extractor: XPathExtractor) -> list[EProcedure]:
        """Extract repeating `eProcedures.ProcedureGroup` entries."""
        procs = []
        groups = extractor.get_list("//ns:eProcedures.ProcedureGroup")
        for i, group in enumerate(groups):
            data = self._extract_fields_from_element(group, EProcedure)
            if data:
                data["record_id"] = f"p{i}"
                group_correlation_id = group.get("CorrelationID")
                if group_correlation_id:
                    data["xml_correlation_id"] = group_correlation_id
                procs.append(EProcedure(**data))
        return procs

    def _parse_crew(self, extractor: XPathExtractor) -> list[ECrewMember]:
        """Extract repeating `eCrew.CrewGroup` entries."""
        crews = []
        # eCrew.01 is inside eCrew.CrewGroup
        groups = extractor.get_list("//ns:eCrew.CrewGroup")
        for group in groups:
            data = self._extract_fields_from_element(group, ECrewMember)
            if data:
                group_correlation_id = group.get("CorrelationID")
                if group_correlation_id:
                    data["xml_correlation_id"] = group_correlation_id
                crews.append(ECrewMember(**data))
        return crews

    def _parse_protocols(self, extractor: XPathExtractor) -> list[EProtocol]:
        """Extract eProtocols.ProtocolGroup for QA tracking."""
        protocols = []
        groups = extractor.get_list("//ns:eProtocols.ProtocolGroup")
        for group in groups:
            data = self._extract_fields_from_element(group, EProtocol)
            if data:
                group_correlation_id = group.get("CorrelationID")
                if group_correlation_id:
                    data["xml_correlation_id"] = group_correlation_id
                protocols.append(EProtocol(**data))
        return protocols

    def _parse_response(self, extractor: XPathExtractor) -> EResponse | None:
        """Extract `eResponse` and enrich level-of-care display text."""
        data = self._extract_fields_from_root(extractor, EResponse, "//ns:eResponse")
        if data:
            # Inject Display Text for Level of Care (eResponse.15 / Level of Service)
            if "eResponse_15" in data:
                code = data["eResponse_15"].get("val")
                if code:
                    # eResponse.15 often shares codes with eDisposition.32 or has its own map
                    description = self._get_description(code, "nemsis", "eResponse.15")
                    # Always set text field - use description or fallback to code
                    data["level_of_care_text"] = description if description else code
                else:
                    # No code present - set to None explicitly
                    data["level_of_care_text"] = None
            else:
                data["level_of_care_text"] = None

        return EResponse(**data) if data else None

    def _parse_dispatch(self, extractor: XPathExtractor) -> EDispatch | None:
        """Extract eDispatch section."""
        data = self._extract_fields_from_root(extractor, EDispatch, "//ns:eDispatch")
        return EDispatch(**data) if data else None

    def _parse_scene(self, extractor: XPathExtractor) -> EScene | None:
        """Extract `eScene` and nested responder groups."""
        data = self._extract_fields_from_root(extractor, EScene, "//ns:eScene")

        # Responder groups
        r_groups = extractor.get_list("//ns:eScene.ResponderGroup")
        responder_groups = []
        for group in r_groups:
            r_data = self._extract_fields_from_element(group, ESceneResponderGroup)
            if r_data:
                group_correlation_id = group.get("CorrelationID")
                if group_correlation_id:
                    r_data["xml_correlation_id"] = group_correlation_id
                responder_groups.append(ESceneResponderGroup(**r_data))

        if responder_groups:
            data["responder_groups"] = responder_groups

        return EScene(**data) if data else None

    def _extract_custom_results(self, extractor: XPathExtractor) -> list[ECustomResult]:
        """Extract custom configuration/results groups for lossless persistence.

        These custom blocks are agency-specific extensions and should be carried
        forward even when core models do not have dedicated typed fields.
        """
        custom_results = []
        result_groups = extractor.get_list("//ns:eCustomResults.ResultsGroup")
        for group in result_groups:
            data = self._extract_fields_from_element(group, ECustomResult)
            if not data:
                continue
            group_correlation_id = group.get("CorrelationID")
            if group_correlation_id:
                data["results_group_correlation_id"] = group_correlation_id
            custom_results.append(ECustomResult(**data))
        return custom_results

    def _extract_custom_config(self, extractor: XPathExtractor) -> list[eCustomConfigurationGroup]:
        """
        This is technically located outside the PatientCareReport, but currently the parser is being passed an
        entire EMSDataSet. An EMSDataSet can have multiple PCRs and even multiple custom configs, it is likely we will
        either have to make this parser capable of parsing out multiple PCRs, or only pass it PatientCareReports and
        tack on the custom config/agency data.
        """
        custom_configs = []
        custom_config_groups = extractor.get_list("//ns:eCustomConfiguration.CustomGroup")
        for group in custom_config_groups:
            g = eCustomConfigurationGroup.from_xml_tree(group)
            custom_configs.append(g)

        return custom_configs

    def _parse_record(self, extractor: XPathExtractor) -> ERecord:
        """Extract eRecord section using model metadata."""
        data = self._extract_fields_from_root(extractor, ERecord, "//ns:eRecord")
        return ERecord(**data)

    def _parse_devices(self, extractor: XPathExtractor) -> list[DeviceGroup]:
        device_groups = extractor.get_list("//ns:eDevice.DeviceGroup")
        device_data = []
        for group in device_groups:
            d_data = self._extract_fields_from_element(group, DeviceGroup)
            if d_data:
                group_correlation_id = group.get("CorrelationID")
                if group_correlation_id:
                    d_data["xml_correlation_id"] = group_correlation_id
                device_data.append(DeviceGroup(**d_data))

        return device_data


# Memoize a default parser instance for simple use cases to avoid repeated initialization overhead.
@lru_cache(maxsize=1)
def _get_default_parser() -> NEMSISParser:
    return NEMSISParser()


async def parse_nemsis_xml(
    xml_bytes: bytes,
    raw_pcr_id: MongoObjectId | None = None,
    db: AsyncDatabase | None = None,
    nemsis_version: str = '3.5.1',
) -> ParsedPCR:
    return await _get_default_parser().parse(xml_bytes, raw_pcr_id, db, nemsis_version)


async def parse_pcr_metadata(
        xml_bytes: bytes,
        db: AsyncDatabase | None = None,
        nemsis_version: str = '3.5.1',
) -> PCRMetadata:
    extractor = XPathExtractor(xml_bytes)
    return await _get_default_parser()._parse_metadata(db, extractor, nemsis_version)

def _cast_val(xml_tag, value, ty):
    if value:
        if ty is float:
            return float(value)
        if ty is int:
            return int(value)
        if ty is datetime:
            try:
                # NEMSIS standard requires tz in all timestamps
                dt = datetime.fromisoformat(value)
                if not dt.tzinfo:
                    raise Exception(f"{xml_tag} contains invalid datetime")
                return dt
            except:
                logger.error(f"failed parsing datetime for {xml_tag}: {value}")
                raise
    return value
