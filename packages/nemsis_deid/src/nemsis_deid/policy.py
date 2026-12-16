"""The de-identification policy: what happens to each NEMSIS element, decided by its schema type."""

from dataclasses import dataclass, field, replace
from enum import StrEnum

from nemsis_deid.catalog import Element


class Action(StrEnum):
    KEEP = "keep"
    BLANK = "blank"  # remove the element, or leave it empty as Not Recorded
    HASH = "hash"  # keyed hash, so the same id still links records
    SHIFT = "shift"  # move the date by the record's day offset
    SURROGATE = "surrogate"  # realistic fake value
    SCRUB = "scrub"  # free text: sent to the scrubber, blanked when there is none
    AGE_CAP = "age_cap"  # ages over 89 years become 90


class AttributeAction(StrEnum):
    KEEP = "keep"
    DROP = "drop"
    HASH_UUID = "hash_uuid"


# by XSD type name; an element's own entry in Policy.elements wins over this
TYPE_ACTIONS: dict[str, Action] = {
    # people
    "PersonLastName": Action.BLANK,
    "PersonFirstName": Action.BLANK,
    "PersonMiddleName": Action.BLANK,
    "PersonNameSuffix": Action.BLANK,
    "PersonName": Action.BLANK,
    "DateOfBirth": Action.BLANK,
    "Age": Action.AGE_CAP,
    "SocialSecurityNumber": Action.BLANK,
    "DriversLicenseNumber": Action.BLANK,
    "PhoneNumber": Action.BLANK,
    "EmailAddress": Action.BLANK,
    # places smaller than a state
    "StreetAddress": Action.BLANK,
    "SceneApartment": Action.BLANK,
    "SceneCrossStreet": Action.BLANK,
    "MilePostOrMajorRoadway": Action.BLANK,
    "VehicleDispatchLocation": Action.BLANK,
    "CityGnisCode": Action.BLANK,
    "CityGnisCodePayment": Action.BLANK,
    "ANSICountyCode": Action.BLANK,
    "CensusTracts": Action.BLANK,
    "ZIP": Action.BLANK,
    "GPSLocation": Action.BLANK,
    "USNG": Action.BLANK,
    "IncidentFacilityName": Action.BLANK,
    "ANSIStateCode": Action.KEEP,
    "ANSICountryCode": Action.KEEP,
    # record, agency, unit and crew ids
    "PatientID": Action.HASH,
    "PatientCareReportNumber": Action.HASH,
    "EMSIncidentNumber": Action.HASH,
    "EMSResponseNumber": Action.HASH,
    "EMSAgencyStateID": Action.HASH,
    "EMSAgencyNumber": Action.HASH,
    "EMSAgencyID": Action.HASH,
    "EMSAgencyName": Action.HASH,
    "OtherEMSAgenciesAtScene": Action.HASH,
    "EMSVehicleNumber": Action.HASH,
    "EMSUnitCallSign": Action.HASH,
    "CrewMemberID": Action.HASH,
    "UnitDispatchedCADRecordID": Action.HASH,
    "ComputerAidedDispatchCADNameorID": Action.HASH,
    "DestinationTransferredToName": Action.HASH,
    "DestinationTransferredToCode": Action.HASH,
    "IncidentFacilityCode": Action.HASH,
    "DeviceSerialNumber": Action.HASH,
    "IncidentID": Action.HASH,
    # billing
    "InsuranceCompanyID": Action.KEEP,
    "InsuranceCompanyName": Action.KEEP,
    "InsuranceGroupID": Action.BLANK,
    "InsuranceGroupName": Action.BLANK,
    "InsurancePolicyIDNumber": Action.BLANK,
    "AuthorizationCode": Action.BLANK,
    "EmployerName": Action.BLANK,
    "ExternalReportID": Action.BLANK,
    # free text
    "PCRNarrative": Action.SCRUB,
    "Complaint": Action.SCRUB,
    "JustificationforTransferorEncounter": Action.SCRUB,
    "ImagingStudyResults": Action.SCRUB,
    "TripPurposeDesciption": Action.SCRUB,
    "StretcherPurposeDesciption": Action.SCRUB,
    "CustomResults": Action.BLANK,  # vendor fields of unknown content
    # attachments, signatures and waveforms
    "FileImage": Action.BLANK,
    "Graphic": Action.BLANK,
    "WaveformGraphic": Action.BLANK,
    "FileName": Action.BLANK,
    "GraphicType": Action.KEEP,
    # clinical, device and vehicle values that describe care, not a person
    "AssociatedSymptoms": Action.KEEP,
    "ProvidersImpression": Action.KEEP,
    "MedicationAllergies": Action.KEEP,
    "Medication": Action.KEEP,
    "icd10Code": Action.KEEP,
    "icd10CodeInjury": Action.KEEP,
    "icd10CodeOutcomeProcedures": Action.KEEP,
    "icd10MedSurge": Action.KEEP,
    "icd10Activity": Action.KEEP,
    "IncidentLocationType": Action.KEEP,
    "BloodGlucoseLevel": Action.KEEP,
    "DBP": Action.KEEP,
    "LaboratoryResult": Action.KEEP,
    "ECGInterpretation": Action.KEEP,
    "SizeOfProcedureEquipment": Action.KEEP,
    "EMDDeterminantCode": Action.KEEP,
    "SupplyUsed": Action.KEEP,
    "OtherReportRegistryType": Action.KEEP,
    "Company": Action.KEEP,
    "BodyType": Action.KEEP,
    "Manufacturer": Action.KEEP,
    "Make": Action.KEEP,
    "Model": Action.KEEP,
    "SoftwareCreator": Action.KEEP,
    "SoftwareName": Action.KEEP,
    "SoftwareVersion": Action.KEEP,
    # custom element definitions and links
    "CorrelationID": Action.KEEP,
    "CustomTitle": Action.KEEP,
    "CustomDefinition": Action.KEEP,
    "CustomValue": Action.KEEP,
}

# kinds safe to decide without naming the type; text, pattern and date always need an entry above
KIND_ACTIONS: dict[str, Action] = {
    "enum": Action.KEEP,
    "number": Action.KEEP,
    "boolean": Action.KEEP,
    "datetime": Action.SHIFT,
}

# an attribute not listed here is dropped
ATTRIBUTE_ACTIONS: dict[str, AttributeAction] = {
    "NV": AttributeAction.KEEP,
    "PN": AttributeAction.KEEP,
    "CorrelationID": AttributeAction.KEEP,
    "ProcedureGroupCorrelationID": AttributeAction.KEEP,
    "CustomElementID": AttributeAction.KEEP,
    "PhoneNumberType": AttributeAction.KEEP,
    "EmailAddressType": AttributeAction.KEEP,
    "CodeType": AttributeAction.KEEP,
    "ETCO2Type": AttributeAction.KEEP,
    "VelocityUnit": AttributeAction.KEEP,
    "DeltaVelocityOrdinal": AttributeAction.KEEP,
    "nemsisElement": AttributeAction.KEEP,
    "nemsisCode": AttributeAction.KEEP,
    "UUID": AttributeAction.HASH_UUID,
    "StreetAddress2": AttributeAction.DROP,
    "customValueDescription": AttributeAction.DROP,
}


@dataclass(frozen=True)
class Policy:
    """Actions by type, by element and by attribute. Unlisted means blank or drop."""

    types: dict[str, Action] = field(default_factory=lambda: dict(TYPE_ACTIONS))
    elements: dict[str, Action] = field(default_factory=dict)  # {"ePatient.02": Action.SURROGATE}
    attributes: dict[str, AttributeAction] = field(default_factory=lambda: dict(ATTRIBUTE_ACTIONS))

    def action_for(self, element: Element) -> Action | None:
        """The action for one element, or None when the policy has no decision for it."""
        if element.number in self.elements:
            return self.elements[element.number]
        if element.xsd_type in self.types:
            return self.types[element.xsd_type]
        return KIND_ACTIONS.get(element.kind)

    def override(self, elements: dict[str, Action]) -> "Policy":
        """A copy of the policy with these per-element actions added."""
        return replace(self, elements={**self.elements, **elements})

    def problems(self, catalog: dict[str, Element]) -> list[str]:
        """Elements the policy cannot handle: no decision, or a blank the schema does not allow."""
        found = []
        for element in catalog.values():
            action = self.action_for(element)
            if action is None:
                found.append(f"{element.number} ({element.xsd_type or element.kind}): no decision")
            elif action is Action.BLANK and not (element.optional or element.nillable):
                found.append(f"{element.number}: required, cannot be blanked")
        return found


DEFAULT_POLICY = Policy()

# the same policy with fake names in place of blanks, for demo data
SURROGATE_NAMES_POLICY = Policy(
    types={
        **TYPE_ACTIONS,
        "PersonLastName": Action.SURROGATE,
        "PersonFirstName": Action.SURROGATE,
        "PersonMiddleName": Action.SURROGATE,
    }
)
