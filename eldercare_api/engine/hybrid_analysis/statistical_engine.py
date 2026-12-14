"""Descriptive statistics, chronological changes and elapsed-day regression."""

import math
from datetime import date

import numpy as np
import pandas as pd
from scipy.stats import linregress

from .time_series_builder import clock_key, unambiguous


def ordered_series(rows: list[dict]) -> list[dict]:
    if len(rows) < 2:
        return rows
    keys = [clock_key(row["analysis_date"], row["collection_time"]) for row in rows]
    return (
        rows if all(row["trend_allowed"] for row in rows) and unambiguous(keys) else []
    )


def summarize(frame: pd.DataFrame, rows: list[dict], settings: dict) -> dict:
    values = frame["value"].to_numpy(dtype=float)
    count = len(values)
    ordered = ordered_series(rows)
    first = ordered[0] if ordered else {}
    previous = ordered[-2] if len(ordered) > 1 else {}
    latest = ordered[-1] if ordered else {}
    result = {
        "total_readings": count,
        "first_reading": first.get("value"),
        "previous_reading": previous.get("value"),
        "latest_reading": latest.get("value"),
        "latest_reading_date": latest.get("analysis_date"),
        "absolute_change": None,
        "recent_absolute_change": None,
        "overall_change_percent": None,
        "recent_change_percent": None,
        "duration_days": None,
        "rate_per_day": None,
        "rate_per_30_days": None,
        "overall_direction": "Insufficient Data",
        "trend_pattern": "Insufficient Data",
        "regression_slope_per_day": None,
        "r_squared": None,
        "chronological_status": "available"
        if len(ordered) > 1
        else "insufficient_observations"
        if count < 2
        else "unavailable",
    }
    decimals = settings["rounding_decimals"]

    def rounded(value: float | None) -> float | None:
        if value is None or not math.isfinite(value):
            return None
        return round(float(value), decimals) or 0.0

    scale = (float(values.max()) or 1.0) if count else 1.0
    scaled = values / scale
    result["descriptive_statistics"] = {
        "minimum": rounded(values.min()) if count else None,
        "maximum": rounded(values.max()) if count else None,
        "mean": rounded(np.mean(scaled) * scale) if count else None,
        "median": rounded(np.median(scaled) * scale) if count else None,
        "sample_standard_deviation": rounded(np.std(scaled, ddof=1) * scale)
        if count > 1
        else None,
    }
    if len(ordered) < 2:
        return result
    start, prior, current = first["value"], previous["value"], latest["value"]
    absolute, recent = current - start, current - prior
    with np.errstate(over="ignore", divide="ignore"):
        overall_percent = np.float64(absolute) / start * 100 if start else None
        recent_percent = np.float64(recent) / prior * 100 if prior else None
    dates = [date.fromisoformat(row["analysis_date"]) for row in ordered]
    elapsed = np.array([(day - dates[0]).days for day in dates])
    duration = int(elapsed[-1])
    tolerance = settings["trend_tolerance"]
    direction = (
        "Increasing"
        if absolute > tolerance
        else "Decreasing"
        if absolute < -tolerance
        else "Stable"
    )
    steps = np.diff([row["value"] for row in ordered])
    increases = bool((steps > tolerance).any())
    decreases = bool((steps < -tolerance).any())
    pattern = (
        "Fluctuating"
        if increases and decreases
        else "Increasing"
        if increases
        else "Decreasing"
        if decreases
        else "Stable"
    )
    result.update(
        absolute_change=rounded(absolute),
        recent_absolute_change=rounded(recent),
        overall_change_percent=rounded(overall_percent),
        recent_change_percent=rounded(recent_percent),
        duration_days=duration,
        rate_per_day=rounded(absolute / duration) if duration else None,
        rate_per_30_days=rounded(absolute / duration * 30) if duration else None,
        overall_direction=direction,
        trend_pattern=pattern,
        trend_evidence="sequence_observed" if len(ordered) > 2 else "two_point_change",
    )
    if len(set(dates)) >= max(3, settings["minimum_regression_dates"]):
        series = np.array([row["value"] for row in ordered]) / scale
        if np.all(series == series[0]):
            result.update(regression_slope_per_day=0.0, r_squared=None)
        else:
            fit = linregress(elapsed, series)
            result.update(
                regression_slope_per_day=rounded(fit.slope * scale),
                r_squared=rounded(fit.rvalue**2),
            )
    return result
