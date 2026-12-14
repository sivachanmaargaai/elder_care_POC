from math import isclose

import pytest
from test_input import LDL, TC, parameter, payload, reading

from hybrid_analysis import analyze_reports


@pytest.mark.parametrize("count", [1, 2, 3, 6, 10, 16])
def test_dynamic_statistics_counts(count):
    values = tuple(range(100, 100 + count))
    row = parameter(analyze_reports(payload(values)))
    assert row["total_readings"] == count
    assert row["first_reading"] == values[0]
    assert row["latest_reading"] == values[-1]
    assert row["previous_reading"] == (values[-2] if count >= 2 else None)
    assert row["absolute_change"] == (count - 1 if count >= 2 else None)
    assert row["regression_slope_per_day"] == (0.09 if count >= 3 else None)
    assert row["r_squared"] == (1 if count >= 3 else None)


def test_elapsed_day_regression_and_statistics():
    data = payload((10, 15, 32))
    for row, day in zip(data["reports"], ["2024-01-01", "2024-01-03", "2024-01-11"]):
        row["sample_collection_date"] = day
    row = parameter(analyze_reports(data))
    assert row["duration_days"] == 10
    assert row["rate_per_day"] == 2.2 and row["rate_per_30_days"] == 66
    assert (
        row["overall_change_percent"] == 220 and row["recent_change_percent"] == 113.33
    )
    assert row["regression_slope_per_day"] == 2.18
    assert row["r_squared"] == 1.0
    assert row["descriptive_statistics"] == {
        "minimum": 10,
        "maximum": 32,
        "mean": 19,
        "median": 15,
        "sample_standard_deviation": 11.53,
    }
    assert row["calculation_validation_status"] == "validated"


@pytest.mark.parametrize(
    "values,direction,pattern",
    [
        ((10, 20, 30), "Increasing", "Increasing"),
        ((30, 20, 10), "Decreasing", "Decreasing"),
        ((10, 10, 10), "Stable", "Stable"),
        ((10, 10.004, 10), "Stable", "Stable"),
        ((30, 40, 10), "Decreasing", "Fluctuating"),
        ((30, 40, 30), "Stable", "Fluctuating"),
        ((5,), "Insufficient Data", "Insufficient Data"),
    ],
)
def test_trend_direction_and_pattern(values, direction, pattern):
    row = parameter(analyze_reports(payload(values)))
    assert row["overall_direction"] == direction
    assert row["trend_pattern"] == pattern
    if values == (10, 10, 10):
        assert row["r_squared"] is None
        assert row["regression_slope_per_day"] == 0


def test_zero_baseline():
    row = parameter(analyze_reports(payload((0, 0, 40))))
    assert row["absolute_change"] == 40
    assert (
        row["overall_change_percent"] is None and row["recent_change_percent"] is None
    )


def test_latest_missing_and_historical_still_available():
    data = payload((190, 180))
    data["reports"][1]["parameters"] = [reading(LDL, 140)]
    row = parameter(analyze_reports(data))
    assert row["latest_reading"] == 190
    assert row["latest_available_classification"] == "Desirable"
    assert row["current_reading"] is None and row["current_classification"] is None
    assert row["present_in_latest_report"] is False
    assert row["availability_status"] == "historical_only"


def test_same_date_unordered_with_distinct_labs_preserves_measurements():
    data = payload((160, 150))
    for report in data["reports"]:
        report["sample_collection_date"] = "2024-01-01"
        report.pop("sample_collection_time")
    row = parameter(analyze_reports(data))
    assert row["total_readings"] == 2
    assert row["latest_reading"] is None and row["absolute_change"] is None
    assert row["descriptive_statistics"]["mean"] == 155


def test_offsets_order_same_day_and_keep_calendar_duration():
    data = payload((160, 150))
    first, second = data["reports"]
    second["sample_collection_date"] = first["sample_collection_date"]
    first["sample_collection_time"] = "09:00:00+05:30"
    second["sample_collection_time"] = "04:00:00Z"
    row = parameter(analyze_reports(data))
    assert row["first_reading"] == 160 and row["latest_reading"] == 150
    assert row["duration_days"] == 0 and row["rate_per_day"] is None
    assert isclose(row["recent_change_percent"], -6.25)


def test_upstream_trend_restriction_keeps_descriptive_statistics():
    data = payload((160, 150))
    data["reports"][1]["quality"]["trend_analysis_allowed"] = False
    result = analyze_reports(data)
    row = parameter(result, TC)
    assert row["descriptive_statistics"]["mean"] == 155
    assert row["overall_direction"] == "Insufficient Data"
    assert row["current_reading"] == 150
