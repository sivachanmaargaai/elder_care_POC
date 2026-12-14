import json
from copy import deepcopy
from importlib.util import find_spec
from statistics import mean, median, stdev

import pytest
from test_input import (
    FIXTURE,
    HDL,
    LDL,
    LDL_RATIO,
    NON,
    TC,
    TC_RATIO,
    TG,
    parameter,
    payload,
    reading,
)

from hybrid_analysis import analyze_reports, data_loader
from hybrid_analysis.data_loader import InputError, load_input, load_yaml
from hybrid_analysis.engine import analyze_reports_with_artifacts
from hybrid_analysis.schemas import FinalAnalyticalReport

if find_spec("engine"):
    from engine.main import main, save_results
else:  # Standalone engine checkout
    from main import main, save_results

SIX_REPORT_EXPECTED = {
    TC: ([252, 232, 246, 240, 218, 190], -62, -24.60, -12.84, "Desirable"),
    LDL: ([177, 152, 169, 162, 143, 112], -65, -36.72, -21.68, "Above Desirable"),
    HDL: ([36, 40, 39, 42, 48, 55], 19, 52.78, 14.58, "Acceptable"),
    TG: ([210, 190, 205, 180, 135, 115], -95, -45.24, -14.81, "Normal"),
    NON: ([216, 192, 207, 198, 170, 135], -81, -37.50, -20.59, "Above Desirable"),
    TC_RATIO: (
        [7, 5.8, 6.3, 5.7, 4.5, 3.5],
        -3.5,
        -50.00,
        -22.22,
        "Within Reference Range",
    ),
    LDL_RATIO: ([4.9, 3.8, 4.3, 3.9, 3, 2], -2.9, -59.18, -33.33, "Below Average Risk"),
}


def test_complete_actual_six_report_integration():
    raw = load_input(FIXTURE)
    result, artifacts = analyze_reports_with_artifacts(raw, poc=True)
    assert (
        FinalAnalyticalReport.model_validate_json(
            json.dumps(result, allow_nan=False)
        ).analysis_status
        == "completed"
    )
    assert raw == load_input(FIXTURE)
    assert (
        result["analysis_context"]["total_reports"]
        == result["analysis_context"]["unique_reports"]
        == 6
    )
    assert result["analysis_context"]["duration_days"] == 58
    assert (
        result["analysis_context"]["observations_analyzed_for_poc"]
        == len(artifacts["time_series.csv"])
        == 42
    )
    assert result["data_quality"]["missing_reference_range_units"] == 21
    assert result["data_quality"]["upstream_approved_parameters"] == 0
    assert result["data_quality"]["analytical_validation_status"] == "validated_for_poc"
    assert result["patient_context"]["age_years"] == 65
    assert result["patient_context"]["sex"] == "male"
    assert (
        result["patient_context"]["demographic_resolution"]["conflicting_fields"] == []
    )
    assert result["llm_context"]["ready_for_synthetic_llm_test"] is True
    assert result["llm_context"]["ready_for_patient_facing_llm"] is False
    assert raw["patient_profile_id"] not in json.dumps(result["llm_context"])
    assert raw["reports"][0]["report_id"] not in json.dumps(result["llm_context"])
    assert result["overall_summary"] == {
        "total_parameters": 7,
        "available_parameters": 7,
        "classified_parameters": 7,
        "within_desired_reference_count": 5,
        "outside_desired_reference_count": 2,
        "missing_parameter_count": 0,
        "not_evaluable_parameter_count": 0,
        "parameters_requiring_attention": [LDL, NON],
    }
    items = result["combined_abnormalities"]["latest_report"]
    assert [
        item["rule_id"] for item in items if item["evaluation_status"] == "matched"
    ] == ["LIPID_COMBINED_005"]
    elapsed = [0, 14, 28, 36, 46, 58]
    for key, (
        sequence,
        change,
        overall,
        recent,
        category,
    ) in SIX_REPORT_EXPECTED.items():
        row = parameter(result, key)
        assert [entry["value"] for entry in row["historical_readings"]] == sequence
        assert (
            row["absolute_change"],
            row["overall_change_percent"],
            row["recent_change_percent"],
        ) == (change, overall, recent)
        assert row["current_classification"] == category
        assert row["trend_pattern"] == "Fluctuating"
        assert row["overall_direction"] == (
            "Increasing" if key == HDL else "Decreasing"
        )
        assert row["calculation_validation_status"] == "validated"
        assert row["descriptive_statistics"] == {
            "minimum": min(sequence),
            "maximum": max(sequence),
            "mean": round(mean(sequence), 2),
            "median": round(median(sequence), 2),
            "sample_standard_deviation": round(stdev(sequence), 2),
        }
        n = len(elapsed)
        xy = n * sum(x * y for x, y in zip(elapsed, sequence)) - sum(elapsed) * sum(
            sequence
        )
        xx = n * sum(x * x for x in elapsed) - sum(elapsed) ** 2
        yy = n * sum(y * y for y in sequence) - sum(sequence) ** 2
        assert row["regression_slope_per_day"] == round(xy / xx, 2)
        assert row["r_squared"] == round(xy**2 / (xx * yy), 2)
        assert row["rate_per_day"] == round(change / 58, 2)
        assert row["rate_per_30_days"] == round(change / 58 * 30, 2)


@pytest.mark.parametrize(
    "values", [(200,), (90, 110), (120, 150, 140), tuple(range(90, 102))]
)
def test_partial_inputs_with_new_patients(values):
    data = payload(values, patient="new-patient-🧪")
    data["patient_context"]["sex"] = "female"
    for report in data["reports"]:
        report["parameters"].extend(
            [
                reading(LDL, 112, reference_ranges=[{"text": "<100", "unit": None}]),
                reading(HDL, 48),
            ]
        )
    before = deepcopy(data)
    result = analyze_reports(data)
    assert data == before
    assert result["patient_context"]["sex"] == "female"
    assert result["analysis_context"]["total_reports"] == len(values)
    assert result["analysis_context"]["eligible_observations"] == 3 * len(values)
    assert result["overall_summary"]["missing_parameter_count"] == 4
    assert len(result["parameter_analysis"]) == 7
    assert parameter(result)["latest_reading"] == values[-1]
    assert parameter(result, LDL)["laboratory_reference_status"] == "unit_unknown"
    assert parameter(result, HDL)["current_classification"] == "Low"
    assert analyze_reports(data) == result


def test_supported_type_fallback_and_unknown_type():
    data = payload()
    data.pop("analysis_type")
    assert analyze_reports(data)["analysis_context"]["analysis_type"] == "lipid_profile"
    assert analyze_reports(data, "unconfigured")["analysis_status"] == "not_configured"


def test_standard_blocked_for_fixture():
    result = analyze_reports(load_input(FIXTURE))
    assert result["analysis_status"] == "blocked"
    assert result["analysis_context"]["eligible_observations"] == 0
    assert not result["data_quality"]["clinical_analysis_allowed"]


def test_default_and_diagnostic_runs_produce_identical_analysis(tmp_path):
    args = ["--input", str(FIXTURE), "--poc", "--output"]
    normal = tmp_path / "normal"
    diagnostic = tmp_path / "diagnostic"
    assert main([*args, str(normal)]) == 0
    assert main([*args, str(diagnostic), "--intermediates"]) == 0
    assert [item.name for item in normal.iterdir()] == ["final_analytical_report.json"]
    assert (diagnostic / "time_series.csv").exists()
    assert (normal / "final_analytical_report.json").read_bytes() == (
        diagnostic / "final_analytical_report.json"
    ).read_bytes()


def test_cli_final_only_and_no_overwrite(tmp_path):
    folder = tmp_path / "output"
    args = ["--input", str(FIXTURE), "--output", str(folder), "--poc", "--final-only"]
    assert main(args) == 0
    assert [item.name for item in folder.iterdir()] == ["final_analytical_report.json"]
    assert main(args) == 2
    report = json.loads(
        (folder / "final_analytical_report.json").read_text(encoding="utf-8")
    )
    assert report["analysis_status"] == "completed"
    assert main(["--input", str(FIXTURE), "--analysis", "unconfigured"]) == 2
    assert main(["--input", str(tmp_path / "missing.json")]) == 2
    assert (
        main(
            [
                "--input",
                str(FIXTURE),
                "--output",
                str(tmp_path / "blocked"),
                "--final-only",
            ]
        )
        == 3
    )


def test_output_serialization_failure_preserves_directory(tmp_path):
    with pytest.raises(ValueError):
        save_results(tmp_path, {"value": float("nan")}, {})
    assert not list(tmp_path.iterdir())
    (tmp_path / ".analysis-write-lock").mkdir()
    with pytest.raises(InputError, match="Another analysis"):
        save_results(tmp_path, {}, {})


def test_independent_verification_catches_altered_outputs(monkeypatch):
    from hybrid_analysis import engine

    merge = engine.merge_results

    def corrupt(*args, **kwargs):
        result = merge(*args, **kwargs)
        result[0]["descriptive_statistics"]["mean"] = -999
        result[0]["reference_source_id"] = "bogus"
        result[0]["classification_transition"] = "bogus"
        return result

    monkeypatch.setattr(engine, "merge_results", corrupt)
    result = analyze_reports(payload((210, 180, 160)))
    assert result["analysis_status"] == "invalid"
    assert parameter(result)["calculation_validation_status"] == "invalid"
    assert len(result["data_quality"]["verification_errors"]) == 3


def test_malformed_rule_file(tmp_path, monkeypatch):
    file = tmp_path / "bad.yaml"
    file.write_text("[invalid", encoding="utf-8")
    monkeypatch.setitem(data_loader.RULES, "lipid_profile", file)
    with pytest.raises(InputError, match="YAML"):
        analyze_reports(payload())
    file.write_text("- an array", encoding="utf-8")
    with pytest.raises(InputError, match="mapping"):
        load_yaml(file)
