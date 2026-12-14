from copy import deepcopy

import pytest
import yaml
from test_input import (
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
from hybrid_analysis.data_loader import InputError, load_yaml
from hybrid_analysis.rule_engine import classify, validate_rules

BOUNDARIES = [
    (TC, 199.99, "Desirable", "male"),
    (TC, 200, "Borderline High", "male"),
    (TC, 239.99, "Borderline High", "male"),
    (TC, 240, "High", "male"),
    (LDL, 99.99, "Desirable", "male"),
    (LDL, 100, "Above Desirable", "male"),
    (LDL, 129.99, "Above Desirable", "male"),
    (LDL, 130, "Borderline High", "male"),
    (LDL, 159.99, "Borderline High", "male"),
    (LDL, 160, "High", "male"),
    (LDL, 189.99, "High", "male"),
    (LDL, 190, "Very High", "male"),
    (HDL, 39.99, "Low", "male"),
    (HDL, 40, "Acceptable", "male"),
    (HDL, 49.99, "Low", "female"),
    (HDL, 50, "Acceptable", "female"),
    (HDL, 50, None, None),
    (TG, 149.99, "Normal", "male"),
    (TG, 150, "Borderline High", "male"),
    (TG, 199.99, "Borderline High", "male"),
    (TG, 200, "High", "male"),
    (TG, 499.99, "High", "male"),
    (TG, 500, "Very High", "male"),
    (NON, 129.99, "Desirable", "male"),
    (NON, 130, "Above Desirable", "male"),
    (NON, 159.99, "Above Desirable", "male"),
    (NON, 160, "Borderline High", "male"),
    (NON, 189.99, "Borderline High", "male"),
    (NON, 190, "High", "male"),
    (NON, 219.99, "High", "male"),
    (NON, 220, "Very High", "male"),
    (TC_RATIO, 4.99, "Within Reference Range", "male"),
    (TC_RATIO, 5, "Above Reference Range", "male"),
    (TC_RATIO, 5.01, "Above Reference Range", "male"),
    (LDL_RATIO, 2.27, "Below Average Risk", "male"),
    (LDL_RATIO, 2.28, None, "male"),
    (LDL_RATIO, 2.29, "Average Risk", "male"),
    (LDL_RATIO, 4.9, "Average Risk", "male"),
    (LDL_RATIO, 4.905, None, "male"),
    (LDL_RATIO, 4.91, "Moderate Risk", "male"),
    (LDL_RATIO, 7.12, "Moderate Risk", "male"),
    (LDL_RATIO, 7.13, None, "male"),
    (LDL_RATIO, 7.14, "High Risk", "male"),
    (LDL_RATIO, 2.33, "Below Average Risk", "female"),
    (LDL_RATIO, 2.34, None, "female"),
    (LDL_RATIO, 2.35, "Average Risk", "female"),
    (LDL_RATIO, 4.12, "Average Risk", "female"),
    (LDL_RATIO, 4.125, None, "female"),
    (LDL_RATIO, 4.13, "Moderate Risk", "female"),
    (LDL_RATIO, 5.56, "Moderate Risk", "female"),
    (LDL_RATIO, 5.57, None, "female"),
    (LDL_RATIO, 5.58, "High Risk", "female"),
]


@pytest.fixture(scope="module")
def rules():
    return load_yaml(data_loader.RULES["lipid_profile"])


def candidate(
    key, value, unit, sex="male", age=45, fasting="fasting", specimen="serum"
):
    return {
        "parameter": key,
        "value": value,
        "unit": unit,
        "sex": sex,
        "age_at_collection": age,
        "fasting_status": fasting,
        "specimen": specimen,
        "source": {},
        "errors": [],
        "eligible": True,
        "reference_ranges": [],
    }


@pytest.mark.parametrize("key,value,expected,sex", BOUNDARIES)
def test_classification_boundaries(rules, key, value, expected, sex):
    spec = rules["parameters"][key]
    result = classify(candidate(key, value, spec["unit"], sex), spec, "1.0", True)
    assert result["classification"] == expected
    assert result["classification_status"] == (
        "classified_for_poc"
        if expected
        else "context_required"
        if sex is None
        else "classification_requires_review"
    )
    assert result["requires_attention"] == (
        expected not in spec["preferred_categories"] if expected else None
    )


@pytest.mark.parametrize(
    "key,age,fasting,specimen,status",
    [
        (TC, 17, "fasting", "serum", "not_evaluable"),
        (TC, 18, "fasting", "serum", "classified"),
        (TC_RATIO, 19, "fasting", "serum", "not_evaluable"),
        (TC_RATIO, 20, "fasting", "serum", "classified"),
        (TC, None, "fasting", "serum", "context_required"),
        (TG, 40, None, "serum", "context_required"),
        (TG, 40, "non-fasting", "serum", "not_evaluable"),
        (TG, 40, "fasting", "plasma", "not_evaluable"),
    ],
)
def test_context_applicability(rules, key, age, fasting, specimen, status):
    spec = rules["parameters"][key]
    row = candidate(
        key,
        4 if spec["unit"] == "Ratio" else 100,
        spec["unit"],
        age=age,
        fasting=fasting,
        specimen=specimen,
    )
    assert classify(row, spec, "1.0", False)["classification_status"] == status


def test_all_combined_rules_and_missing_data():
    data = payload((250, 180))
    data["reports"][0]["parameters"].extend(
        [
            reading(LDL, 165),
            reading(HDL, 35),
            reading(TG, 185),
            reading(NON, 215),
            reading(TC_RATIO, 7.1, "Ratio"),
        ]
    )
    result = analyze_reports(data)
    combined = result["combined_abnormalities"]
    assert [entry["rule_id"] for entry in combined["historical_matched"]] == [
        f"LIPID_COMBINED_{index:03}" for index in range(1, 6)
    ]
    assert all(
        item["evaluation_status"] == "not_evaluable"
        for item in combined["latest_report"]
    )
    assert len(combined["evaluations"]) == 10


def test_classification_transitions():
    data = payload((250, 220, 180))
    row = parameter(analyze_reports(data))
    assert row["classification_transition"] == "High to Desirable"
    assert row["recent_classification_transition"] == "Borderline High to Desirable"


def test_yaml_updates_results_and_reject_overlaps(rules, tmp_path, monkeypatch):
    config = load_yaml(data_loader.RULES["lipid_profile"])
    bands = config["parameters"][TC]["classifications"]
    bands[0]["upper"] = bands[1]["lower"] = 195
    file = tmp_path / "local_rules.yaml"
    file.write_text(yaml.safe_dump(config), encoding="utf-8")
    monkeypatch.setitem(data_loader.RULES, "lipid_profile", file)
    assert (
        parameter(analyze_reports(payload((197,))))["current_classification"]
        == "Borderline High"
    )
    bands[0]["upper"] = 196
    sources = load_yaml(data_loader.REFERENCES_PATH)["sources"]
    with pytest.raises(InputError, match="overlap"):
        validate_rules(config, sources, rules["analysis_type"])
    bands[0]["upper"] = 195
    config["parameters"][LDL]["aliases"].append("TC")
    with pytest.raises(InputError, match="alias"):
        validate_rules(config, sources, rules["analysis_type"])


@pytest.mark.parametrize(
    "damage",
    [
        "empty",
        "bounds",
        "overlap_at_point",
        "invalid_flags",
        "missing_preference",
        "invalid_formula",
    ],
)
def test_rule_configuration_errors(rules, damage):
    config = deepcopy(rules)
    spec = config["parameters"][TC]
    if damage == "empty":
        spec["classifications"] = []
    elif damage == "bounds":
        spec["classifications"][0]["upper"] = float("inf")
    elif damage == "overlap_at_point":
        spec["classifications"][0]["upper_inclusive"] = True
    elif damage == "invalid_flags":
        spec["classifications"][0]["upper_inclusive"] = "no"
    elif damage == "missing_preference":
        spec["preferred_categories"] = ["unknown"]
    else:
        spec["consistency"] = {"operation": "multiply", "operands": [LDL, HDL]}
    sources = load_yaml(data_loader.REFERENCES_PATH)["sources"]
    with pytest.raises(InputError, match="Invalid rule configuration"):
        validate_rules(config, sources, rules["analysis_type"])
