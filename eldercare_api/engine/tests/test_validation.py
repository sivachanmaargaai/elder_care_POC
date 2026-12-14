from copy import deepcopy
from datetime import date

import pytest
import test_input
from test_input import (
    FIXTURE,
    HDL,
    LDL,
    LDL_RATIO,
    NON,
    TC,
    TC_RATIO,
    parameter,
    payload,
    reading,
)

from hybrid_analysis import analyze_reports
from hybrid_analysis.data_loader import InputError, load_input, load_inputs
from hybrid_analysis.data_validator import age_at
from hybrid_analysis.engine import analyze_reports_with_artifacts

authorize = test_input.authorize


def demographics(data):
    return analyze_reports(data)["patient_context"]["demographic_resolution"]


def set_contexts(data, contexts):
    data["patient_context"] = {}
    for report, context in zip(data["reports"], contexts):
        report["patient_context"] = context


def test_complete_missing_demographics():
    data = payload()
    set_contexts(data, [None])
    result = analyze_reports(data)
    assert parameter(result)["classification_status"] == "context_required"
    assert parameter(result)["total_readings"] == 1


def test_all_fields_majority_and_conflicting_observation():
    data = payload((12, 13, 14, 15, 16))
    a = {"date_of_birth": "1980-04-06", "age_years": 43, "sex": "male"}
    b = {"date_of_birth": "1980-04-06", "age_years": 43, "sex": "female"}
    set_contexts(data, [a, a, None, a, b])
    resolved = demographics(data)
    assert resolved["age_years"] == 43
    assert resolved["date_of_birth"] == "1980-04-06"
    assert resolved["sex"] == "male"
    assert resolved["fields"]["sex"]["agreement_percentage"] == 75
    assert resolved["fields"]["age_years"]["report_consensus"] == 43
    assert len(resolved["fields"]["sex"]["observations"]) == 4


def test_competing_dob_without_profile_resolves_strict_majority():
    data = payload((1, 2, 3, 4))
    set_contexts(
        data,
        [{"date_of_birth": value} for value in ["1980-04-06"] * 3 + ["1981-01-01"]],
    )
    info = demographics(data)
    assert info["date_of_birth"] == "1980-04-06"
    assert info["fields"]["date_of_birth"]["supporting_reports"] == 3


def test_missing_dob_uses_temporally_compatible_age_consensus():
    data = payload((1, 2, 3))
    set_contexts(data, [{"age_years": age} for age in (43, 43, 44)])
    result = analyze_reports(data)
    resolved = result["patient_context"]["demographic_resolution"]
    assert resolved["date_of_birth"] is None
    assert resolved["fields"]["age_years"]["report_consensus"] == 43
    assert [
        row["age_at_collection"] for row in parameter(result)["historical_readings"]
    ] == [43, 43, 44]


def test_age_inconsistency_and_birthday():
    data = payload((1, 2, 3))
    set_contexts(data, [{"age_years": age} for age in (43, 43, 50)])
    assert demographics(data)["fields"]["age_years"]["status"] == "unresolved_conflict"
    assert age_at("1980-04-06", "2024-04-05") == 43
    assert age_at("1980-04-06", "2024-04-06") == 44
    assert age_at("1980-04-06", "1979-04-06") is None


def test_tied_vote_single_source_and_root_conflict():
    data = payload((1, 2, 3, 4))
    male, female = {"sex": "male"}, {"sex": "female"}
    set_contexts(data, [male, female, female, male])
    assert demographics(data)["fields"]["sex"]["status"] == "unresolved_conflict"
    assert demographics(data)["sex"] is None
    set_contexts(data, [male, None, None, None])
    result = demographics(data)["fields"]["sex"]
    assert (
        result["status"] == "single_source_candidate" and result["candidate"] == "male"
    )
    set_contexts(data, [female] * 4)
    data["patient_context"] = male
    result = demographics(data)["fields"]["sex"]
    assert result["status"] == "unresolved_conflict"
    assert result["profile_value"] == "male" and result["report_consensus"] == "female"


def test_duplicate_reports_and_conflicting_measurements():
    data = payload((100, 110))
    data["reports"].append(deepcopy(data["reports"][0]))
    result = analyze_reports(data)
    assert parameter(result)["total_readings"] == 2
    assert result["analysis_context"]["unique_reports"] == 2
    data["reports"][0]["parameters"].append(reading(TC, 140))
    result = analyze_reports(data)
    assert parameter(result)["total_readings"] == 1


def test_suspected_duplicate_excluded_from_voting():
    data = payload((100, 100, 120))
    set_contexts(data, [{"sex": "male"}, {"sex": "male"}, {"sex": "female"}])
    first, second, _ = data["reports"]
    for key in ("laboratory_name", "sample_collection_date", "sample_collection_time"):
        second[key] = first[key]
    result = analyze_reports(data)
    assert result["analysis_context"]["unique_reports"] == 1
    assert (
        result["patient_context"]["demographic_resolution"]["fields"]["sex"]["status"]
        == "single_source_candidate"
    )


def test_mixed_patients():
    with pytest.raises(InputError, match="Mixed-patient"):
        load_inputs([payload(patient="A"), payload(patient="B")])
    data = payload()
    data["reports"][0]["patient_profile_id"] = "wrong"
    with pytest.raises(InputError, match="Mixed-patient"):
        analyze_reports(data)


@pytest.mark.parametrize("day", [None, "2024-02-30", "1010-09-10", "2099-09-10"])
def test_undated_invalid_or_future_readings_keep_descriptives(day):
    data = payload((120, 150))
    data["reports"][0]["sample_collection_date"] = day
    result, _ = analyze_reports_with_artifacts(data, as_of=date(2026, 12, 8))
    row = parameter(result)
    assert row["descriptive_statistics"]["mean"] == 135
    assert row["absolute_change"] is None
    assert "No usable chronological date." in result["data_quality"]["warnings"]


def test_test_date_overrides_only_for_distinct_event():
    data = payload()
    data["reports"][0]["parameters"] += [
        reading(LDL, 120, test_date="2024-01-02"),
        reading(NON, 150, test_date="2024-01-02"),
    ]
    result = analyze_reports(data)
    row = parameter(result, LDL)
    assert row["latest_reading_date"] == "2024-01-02" and row["current_reading"] is None
    assert [
        item["evaluation_status"]
        for item in result["combined_abnormalities"]["evaluations"]
        if item["rule_id"] == "LIPID_COMBINED_005"
    ] == ["matched"]


@pytest.mark.parametrize(
    "value,unit",
    [
        (-2, "mg/dL"),
        (float("nan"), "mg/dL"),
        (float("inf"), "mg/dL"),
        ("<5", "mg/dL"),
        (True, "mg/dL"),
        ("qualitative", "mg/dL"),
        (180, "mmol/L"),
        (180, "Ratio"),
    ],
)
def test_invalid_affected_only(value, unit):
    data = payload()
    data["reports"][0]["parameters"] += [reading(LDL, value, unit)]
    result = analyze_reports(data)
    assert parameter(result)["current_reading"] == 190
    assert parameter(result, LDL)["classification_status"] == "invalid"


@pytest.mark.parametrize(
    "ranges,expected",
    [
        (None, "unavailable"),
        ([{"text": "<200", "unit": None}], "unit_unknown"),
        ([{"text": "<200", "unit": "mmol/L"}], "unit_incompatible"),
        ([{"text": "<200", "unit": "mg/dL"}], "reported_range_available"),
    ],
)
def test_independent_lab_reference_handling(ranges, expected):
    data = payload()
    data["reports"][0]["parameters"][0].update(
        reference_ranges=ranges, reported_status="high"
    )
    row = parameter(analyze_reports(data))
    assert row["laboratory_reference_status"] == expected
    assert row["historical_readings"][0]["reported_status"] == "high"
    assert row["current_classification"] == "Desirable"


@pytest.mark.parametrize(
    "hdl,non,tc_ratio,ldl_ratio,bad",
    [
        (50, 150, 4, 2, ()),
        (50, 165, 10, 3, (NON, TC_RATIO, LDL_RATIO)),
        (0, 200, 4, 2, (TC_RATIO, LDL_RATIO)),
    ],
)
def test_formula_consistency(hdl, non, tc_ratio, ldl_ratio, bad):
    data = payload((200,))
    data["reports"][0]["parameters"] += [
        reading(LDL, 100),
        reading(HDL, hdl),
        reading(NON, non),
        reading(TC_RATIO, tc_ratio, "Ratio"),
        reading(LDL_RATIO, ldl_ratio, "Ratio"),
    ]
    result = analyze_reports(data)
    assert {
        row["parameter"]
        for row in result["parameter_analysis"]
        if row["classification_status"] == "invalid"
    } == set(bad)


def test_authorized_poc_preserves_upstream(authorize):
    data = authorize(payload())
    result, artifacts = analyze_reports_with_artifacts(data, poc=True)
    assert result["data_quality"]["analytical_validation_status"] == "validated_for_poc"
    assert result["data_quality"]["clinical_analysis_allowed"] is False
    assert result["data_quality"]["clinical_verification_status"] == "not_performed"
    row = artifacts["normalized_readings.json"][0]["readings"][0]
    assert row["source"]["standardization_review_status"] == "pending"
    assert not result["llm_context"]["ready_for_patient_facing_llm"]
    assert analyze_reports(data)["analysis_status"] == "blocked"
    data["reports"][0]["parameters"][0]["value"] = 200
    assert analyze_reports(data, poc=True)["analysis_status"] == "blocked"


def test_flag_alone_does_not_authorize():
    data = load_input(FIXTURE)
    data["reports"][0]["parameters"][0]["value"] = 150
    assert analyze_reports(data, poc=True)["analysis_status"] == "blocked"


def test_profile_current_age_does_not_replace_age_from_birth_date():
    data = payload((200, 201))
    data["patient_context"]["age_years"] = 65
    data["reports"][0]["patient_context"] = {"age_years": 43}
    result = analyze_reports(data)
    assert (
        result["patient_context"]["demographic_resolution"]["conflicting_fields"] == []
    )
    assert result["patient_context"]["age_years"] == 43
    assert [
        row["age_at_collection"] for row in parameter(result)["historical_readings"]
    ] == [43, 43]


def test_pending_verification_blocks_otherwise_eligible_report():
    data = payload()
    data["reports"][0]["quality"]["verification_status"] = "pending"
    result = analyze_reports(data)
    assert result["analysis_status"] == "blocked"
    assert parameter(result)["total_readings"] == 0


@pytest.mark.parametrize("count", [1, 2, 3, 12])
def test_alternative_authorized_synthetic_payloads(authorize, count):
    data = authorize(payload(tuple(range(175, 175 + count)), patient="another-fixture"))
    result = analyze_reports(data, poc=True)
    assert result["data_quality"]["analytical_validation_status"] == "validated_for_poc"
    assert result["analysis_context"]["observations_analyzed_for_poc"] == count
    assert parameter(result)["latest_reading"] == 174 + count


def test_dynamic_synthetic_poc_requires_explicit_opt_in():
    data = load_input(FIXTURE)
    data["reports"][0]["parameters"][0]["value"] = 150
    assert analyze_reports(data, poc=True)["analysis_status"] == "blocked"

    allowed = analyze_reports(data, poc=True, allow_dynamic_synthetic=True)
    assert allowed["analysis_status"] == "completed"
    assert allowed["data_quality"]["analytical_validation_status"] == "validated_for_poc"
    assert allowed["data_quality"]["clinical_analysis_allowed"] is False
    assert allowed["llm_context"]["ready_for_synthetic_llm_test"] is True
    assert allowed["llm_context"]["ready_for_patient_facing_llm"] is False

    non_synthetic = load_input(FIXTURE)
    non_synthetic["reports"][0]["quality"]["is_synthetic"] = None
    assert (
        analyze_reports(non_synthetic, poc=True, allow_dynamic_synthetic=True)[
            "analysis_status"
        ]
        == "blocked"
    )
