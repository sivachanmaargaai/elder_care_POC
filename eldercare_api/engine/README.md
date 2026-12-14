# Hybrid Medical Data Analysis Engine

This offline Python engine reads consolidated AWS laboratory reports and returns deterministic analytical JSON. The lipid profile configuration covers total, LDL, HDL and non-HDL cholesterol, triglycerides, TC/HDL and LDL/HDL. It supports partial panels and variable report counts.

## Environment and commands

Python 3.12.10 was used for implementation and verification. Install the tested runtime and development dependencies with PowerShell.

```powershell
py -3.12 -m venv .venv
.\.venv\Scripts\python.exe -m pip install --upgrade pip
.\.venv\Scripts\python.exe -m pip install -r requirements-dev.txt
.\.venv\Scripts\python.exe -m pip check
```

The project pins pandas 3.1.2, NumPy 2.5.5, SciPy 1.18.1, Pydantic 2.14.4, PyYAML 6.0.4, pytest 9.2.0, pytest-cov 7.1.0 and Ruff 0.17.6. If the Windows Python launcher is unavailable, run the installed Python executable directly to create the environment.

```powershell
.\.venv\Scripts\python.exe main.py --input data/input/aws_output2_json.json --analysis lipid_profile --poc
.\.venv\Scripts\python.exe main.py --input data/input/aws_output2_json.json --output data/output/recheck --poc --final-only
.\.venv\Scripts\python.exe main.py --input data/input/another_export.json --output data/output/another_run
.\.venv\Scripts\python.exe -m pytest -v --cov=hybrid_analysis --cov-report=term-missing
.\.venv\Scripts\ruff.exe check .
```

Pass `--input` repeatedly to combine exports for the same patient. Use a separate output directory for each run. The CLI rejects existing output filenames. Exit codes are 0 for a completed or partial analysis, 2 for input, configuration or write errors, 3 for blocked eligibility and 4 for an analytical verification failure.

## Layout

| Path | Responsibility |
|---|---|
| `main.py` | CLI and strict UTF-8 JSON and CSV publication |
| `config/settings.yaml` | Date policy, demographic support requirements, numerical precision, fixture authorization and output |
| `hybrid_analysis/engine.py` | Pipeline and backend entry point |
| `hybrid_analysis/schemas.py` | Pydantic input, normalized and output boundaries |
| `hybrid_analysis/data_loader.py` | JSON, YAML, same-patient consolidation and count verification |
| `hybrid_analysis/data_normalizer.py` | Parameter aliases, units, source data and date normalization |
| `hybrid_analysis/data_validator.py` | Demographic resolution, duplicates, mathematical consistency and eligibility |
| `hybrid_analysis/time_series_builder.py` | Ordered Pandas observations and latest eligible report |
| `hybrid_analysis/rule_engine.py` | Rule validation, classification and same-event combined findings |
| `hybrid_analysis/statistical_engine.py` | Descriptive statistics, sequential comparisons and regression |
| `hybrid_analysis/result_merger.py` | Parameter summaries and classification transitions |
| `hybrid_analysis/result_validator.py` | Independent numerical and rule verification |
| `hybrid_analysis/analytical_context_builder.py` | Factual, minimized context for future synthetic summarization |
| `hybrid_analysis/rules/` | Lipid rules and reference catalog |
| `tests/` | Five test modules including the six-report integration |
| `data/input/` and `data/output/` | Local AWS exports and generated artifacts |

## AWS input

The root object requires `schema_version: "1.0"`, a nonempty `patient_profile_id` and a nonempty `reports` array. The catalog defaults to `lipid_profile`. Each report directly contains a `parameters` array. The reading fields `parameter`, `value` and `unit` establish numerical eligibility. Numbers and strictly numeric strings are supported. Unknown parameters are recorded and excluded. Each report can carry its own collection date, time, sex, age, specimen, fasting status, quality flags and source identifiers. Measurement dates, method, result origin and laboratory reference ranges are optional. For a report without a source ID, the engine derives a stable local ID from its contents.

The input's declared counts are checked against the reports and parameter entries. Malformed structural fields raise `InputError`. Individual malformed or unsupported values stay traceable in intermediate output. Unapproved readings remain excluded in standard mode. Standard use requires positive upstream clinical eligibility at the input and report levels plus report source, date and identity verification and approved technically valid readings. Upstream trend permission controls chronological numerical comparisons.

## Demographics, chronology and consistency

A valid patient profile supplies demographic context. Independent reports must support an inferred missing field with at least two observations and a strict majority. The result preserves each field's provenance, agreement, competing values and single-source candidates. Suspected and confirmed duplicates cannot vote. An unresolved profile conflict makes the affected context unavailable. A resolved birth date gives completed age at each measurement date. With reported ages alone, the engine checks whether a single possible birth-date interval could explain the observations, including ordinary birthday changes. The interval expresses uncertainty and the engine leaves the actual date of birth unset.

The engine prefers specimen collection dates. A conflicting explicit test date establishes a separate measurement event. Settings control test and report date fallback. Missing dates can leave descriptive statistics available while preventing order-dependent calculations. Same-day time comparisons require consistent offset availability and distinct times. Conflicting measurements and suspected duplicate sources are excluded. The report's current reading and a parameter's latest historical reading appear separately.

Non-HDL should match total cholesterol minus HDL within the configured absolute tolerance. Reported ratios are checked against the span implied by the source concentrations' precision plus the configured ratio tolerance. A zero HDL denominator excludes the reported ratio from validated calculations. Formula checks require the relevant readings from the same measurement event.

## Rules and reference sources

The YAML catalog defines required context, canonical units, exact aliases, classifications, preferred categories and five co-occurrence rules. Adult concentration rules use age 18 and the POC ratio rules use age 20. The triglyceride rule requires fasting context. The LDL/HDL bands preserve the gaps in the supplied Quest thresholds and mark uncovered values for review. Combined rules require an applicable category for each participating measurement in the same event. Laboratory-reported ranges and flags remain available separately. Unavailable ranges and absent range units have separate statuses and leave the measurement unit and configured classification independent.

- Adult concentration references. [Mayo Clinic Laboratories, Lipid Panel, Serum](https://www.mayocliniclabs.com/api/sitecore/testcatalog/TestCatalogSetupPDF?testid=616696)
- Ratio references. [Quest Diagnostics, Lipid Panel with Ratios](https://testdirectory.questdiagnostics.com/test/test-detail/19543/lipid-panel-with-ratios?cc=MASTER&p=r)

## Statistics

The report gives the count, minimum, maximum, mean, median and sample standard deviation with `ddof=1`. Ordered measurements add overall and recent absolute changes, percentage changes using their respective baseline readings and a duration in calendar days. A zero baseline yields an unavailable percentage. Time-based rates divide the overall difference by calendar duration, with the 30-day rate scaled by 30. The engine fits a linear regression against actual elapsed days with at least three distinct dates. Constant measurements yield a zero slope and unavailable R-squared. Presentation statistics use two decimal places by default.

Overall direction uses the first and last readings. The pattern uses consecutive movements and the configured engineering tolerance, so a series can have a decreasing overall direction and a fluctuating pattern. One observation yields descriptive statistics. Two ordered observations yield a change and no fitted regression. Classification transitions require comparable rule context and an eligible current result.

## Synthetic POC and backend integration

`--poc` requires the root and every report to be marked synthetic and the full input content to match a trusted local fingerprint. The repository settings authorize the supplied synthetic AWS fixture. An independently established synthetic dataset can be authorized by adding its fingerprint from `fixture_digest(load_input(path))` to the local `poc.approved_fixture_sha256` list. The fingerprint retains all payload content and ignores report and parameter order. Upstream restrictions and pending approvals remain visible during authorized software testing. Patient-facing readiness stays disabled.

```python
from hybrid_analysis import analyze_reports
from hybrid_analysis.data_loader import load_input

data = load_input("data/input/aws_output2_json.json")
report = analyze_reports(data, poc=True)
print(report["data_quality"]["analytical_validation_status"])
```

In a backend, pass the consolidated Python dictionary to `analyze_reports(data)`. The API returns a dictionary and performs no output writes. An unsupported analysis type returns `not_configured`. Use `analyze_reports_with_artifacts` for intermediate results or an explicit execution as-of date. Repeating the same input and configuration on the same as-of date produces the same analysis.

## Output and boundaries

The final JSON contains patient and demographic context, analysis period and counts, seven parameter results, report-level combined evaluations, reference sources, current summary counts, analytical and clinical quality states and a future summarization context. The independent verifier recalculates statistics, classifications, transitions and combined matches. A failed calculation marks the affected analysis invalid and prevents synthetic summarization readiness.

By default the CLI writes only `final_analytical_report.json`. A diagnostic run with `--intermediates` writes `normalized_readings.json`, `validation_report.json`, `time_series.csv`, `rule_based_results.json`, `statistical_results.json`, `combined_abnormalities.json`, `merged_analysis.json` and `final_analytical_report.json`. Use `--final-only` to keep only the final file. Intermediate artifacts can contain local source identifiers. The future summarization context omits patient and report identifiers, source filenames and birth dates.

The current scope is the configured adult serum lipid POC. The engine keeps reported values and uses the configured measurement units without unit conversion. Combined rules use a single report and identifiable measurement date. It operates on consolidated AWS JSON and generates local analytical output. Additional panels can reuse the validation and statistics pipeline through a registered YAML rules file and reference records. Clinical verification, diagnosis and patient-facing interpretation remain outside the engine.
