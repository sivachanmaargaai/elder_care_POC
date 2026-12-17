import json
from datetime import date, timedelta

import pytest
import yaml

from hybrid_analysis import analyze_reports, data_loader
from hybrid_analysis.data_loader import (
    InputError,
    fixture_digest,
    load_input,
    load_inputs,
    load_yaml,
)

FIXTURE = data_loader.ROOT / "data/input/aws_output2_json.json"
TC = "total_cholesterol"
LDL = "ldl_cholesterol"
HDL = "hdl_cholesterol"
TG = "triglycerides"
NON = "non_hdl_cholesterol"
TC_RATIO = "total_cholesterol_hdl_ratio"
LDL_RATIO = "ldl_hdl_ratio"


def reading(parameter=TC, value=190, unit="mg/dL", **fields):
    return {
        "parameter": parameter,
        "value": value,
        "unit": unit,
        "technical_validation_passed": True,
        "standardization_review_status": "approved",
        "review_status": "approved",
        **fields,
    }


def payload(values=(190,), parameter=TC, *, patient="independent-test"):
    return {
        "schema_version": "1.0",
        "analysis_type": "lipid_profile",
        "patient_profile_id": patient,
        "patient_context": {"date_of_birth": "1980-04-06", "age_years": 44, "sex": "M"},
        "total_reports": len(values),
        "is_synthetic": False,
        "data_quality": {"status": "ready", "clinical_analysis_allowed": True},
        "reports": [
            {
                "report_id": f"test-{index}",
                "extraction_id": f"extract-{index}",
                "sample_collection_date": (
                    date(2024, 1, 1) + timedelta(days=index * 11)
                ).isoformat(),
                "sample_collection_time": "08:00:00+05:30",
                "specimen": " Serum ",
                "fasting_status": "fasting",
                "laboratory_name": f"Lab {index}",
                "quality": {
                    key: True
                    for key in (
                        "clinical_analysis_allowed",
                        "source_verified",
                        "date_verified",
                        "patient_identity_verified",
                        "trend_analysis_allowed",
                    )
                },
                "parameters": [reading(parameter, value)],
            }
            for index, value in enumerate(values)
        ],
    }


def parameter(result, key=TC):
    return next(row for row in result["parameter_analysis"] if row["parameter"] == key)


@pytest.mark.parametrize("origin, readings", [("unknown", 1), ("unexpected_origin", 0)])
def test_result_origin_validation(origin, readings, authorize):
    data = payload()
    data["reports"][0]["parameters"][0]["result_origin"] = origin
    result = analyze_reports(authorize(data), poc=True)

    cholesterol = parameter(result)
    assert cholesterol["total_readings"] == readings
    if readings:
        assert cholesterol["historical_readings"][0]["result_origin"] == origin


@pytest.fixture
def authorize(tmp_path, monkeypatch):
    settings = load_yaml(data_loader.SETTINGS_PATH)
    path = tmp_path / "local_settings.yaml"
    monkeypatch.setattr(data_loader, "SETTINGS_PATH", path)

    def enable(data):
        data["is_synthetic"] = True
        data["data_quality"].update(clinical_analysis_allowed=False, status="blocked")
        for report in data["reports"]:
            report["quality"].update(
                is_synthetic=True,
                clinical_analysis_allowed=False,
                trend_analysis_allowed=False,
            )
            for row in report["parameters"]:
                row["standardization_review_status"] = "pending"
                row["review_status"] = "needs_review"
        settings["poc"]["approved_fixture_sha256"] = [fixture_digest(data)]
        path.write_text(yaml.safe_dump(settings), encoding="utf-8")
        return data

    return enable


def test_actual_aws_load_and_renamed_copy(tmp_path):
    raw = load_input(FIXTURE)
    other = tmp_path / "renamed.json"
    other.write_bytes(FIXTURE.read_bytes())
    assert load_input(other) == raw
    assert len(raw["reports"]) == 6
    assert sum(len(row["parameters"]) for row in raw["reports"]) == 42


@pytest.mark.parametrize(
    "text",
    ['{"reports":', '{"a":1,"a":2}', '{"value": NaN}', "[]", '{"schema_version": "2"}'],
)
def test_invalid_json_or_structure(tmp_path, text):
    path = tmp_path / "test.json"
    path.write_text(text, encoding="utf-8")
    with pytest.raises(InputError):
        load_input(path)


def test_optional_values_count_and_unsupported_parameter():
    data = payload()
    report = data["reports"][0]
    report.pop("extraction_id")
    report.pop("laboratory_name")
    report["parameters"].append(reading("vldl", 12))
    data["total_reports"] = 3
    data["data_quality"].update(total_parameters=10, technically_valid_parameters=9)
    result = analyze_reports(data)
    assert result["data_quality"]["unsupported_parameters"] == ["vldl"]
    assert len([x for x in result["data_quality"]["warnings"] if "Declared" in x]) == 3
    assert parameter(result)["current_reading"] == 190


@pytest.mark.parametrize(
    "name,value,unit,normalized",
    [
        (" TC ", "252.00000000", "MG/DL", 252),
        ("Total Cholesterol", " 12.00 ", "mg/dl", 12),
        (LDL_RATIO, "4.90", "dimensionless", 4.9),
        (LDL_RATIO, "4.90", "unitless", 4.9),
        (LDL_RATIO, "4.90", "ratio", 4.9),
        (LDL_RATIO, "4.90", 1, 4.9),
    ],
)
def test_normalized_reading(name, value, unit, normalized):
    data = payload()
    data["reports"][0]["parameters"] = [reading(name, value, unit)]
    result = analyze_reports(data)
    assert (
        parameter(result, LDL_RATIO if name == LDL_RATIO else TC)["current_reading"]
        == normalized
    )


def test_input_order_independence():
    data = load_input(FIXTURE)
    first = analyze_reports(data, poc=True)
    data["reports"].reverse()
    for report in data["reports"]:
        report["parameters"].reverse()
    assert analyze_reports(data, poc=True) == first


def test_multiple_files_same_patient_and_malformed_reading(tmp_path):
    a = payload()
    b = payload(values=(190, 198))
    a["reports"][0]["parameters"].append("invalid item")
    paths = [tmp_path / name for name in ("a.json", "b.json")]
    for path, body in zip(paths, [a, b]):
        path.write_text(json.dumps(body), encoding="utf-8")
    merged, warnings = load_inputs(paths)
    assert merged["total_reports"] == 3
    assert warnings == []
    assert parameter(analyze_reports(merged))["total_readings"] == 2


def test_nullable_quality_blocks_standard():
    data = payload()
    data["data_quality"] = None
    data["reports"][0]["quality"] = None
    assert analyze_reports(data)["analysis_status"] == "blocked"
