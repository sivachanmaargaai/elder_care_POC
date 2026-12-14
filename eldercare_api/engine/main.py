"""Command line for local AWS report analysis."""

import argparse
import json
import logging
from pathlib import Path

from hybrid_analysis.data_loader import (
    ROOT,
    SETTINGS_PATH,
    InputError,
    load_inputs,
    load_yaml,
)
from hybrid_analysis.engine import analyze_reports_with_artifacts

LOGGER = logging.getLogger("hybrid_analysis")
FINAL_NAME = "final_analytical_report.json"


def save_results(destination: Path, report: dict, artifacts: dict) -> Path:
    payloads = {
        name: value.to_csv(index=False)
        if name.endswith(".csv")
        else json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False) + "\n"
        for name, value in {**artifacts, FINAL_NAME: report}.items()
    }
    destination.mkdir(parents=True, exist_ok=True)
    lock = destination / ".analysis-write-lock"
    try:
        lock.mkdir()
    except FileExistsError as exc:
        raise InputError(
            "Another analysis is writing to the output directory."
        ) from exc
    created = []
    try:
        if any((destination / name).exists() for name in payloads):
            raise InputError(
                "An output file already exists. Choose another output directory."
            )
        for name, contents in payloads.items():
            path = destination / name
            with path.open("x", encoding="utf-8", newline="") as handle:
                created.append(path)
                handle.write(contents)
    except BaseException:
        for path in reversed(created):
            path.unlink()
        raise
    finally:
        lock.rmdir()
    return destination / FINAL_NAME


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Analyse consolidated AWS laboratory report JSON locally."
    )
    parser.add_argument(
        "--input",
        type=Path,
        action="append",
        required=True,
        help="AWS input JSON. Repeat for one patient.",
    )
    parser.add_argument(
        "--output", type=Path, help="Destination directory for this run."
    )
    parser.add_argument("--analysis", help="Override the configured analysis type.")
    parser.add_argument(
        "--poc",
        action="store_true",
        help="Enable analysis of a locally approved synthetic fixture.",
    )
    outputs = parser.add_mutually_exclusive_group()
    outputs.add_argument("--intermediates", action="store_true", help="Include diagnostic files.")
    outputs.add_argument(
        "--final-only", action="store_true", help="Write only the final analysis."
    )
    args = parser.parse_args(argv)
    try:
        data, warnings = load_inputs(args.input)
        output = load_yaml(SETTINGS_PATH)["output"]
        use_artifacts = args.intermediates or (output["save_intermediate_results"] and not args.final_only)
        report, artifacts = analyze_reports_with_artifacts(
            data, args.analysis, poc=args.poc, input_warnings=warnings,
            include_artifacts=use_artifacts,
        )
        if report["analysis_status"] == "not_configured":
            LOGGER.error("Requested analysis type is not configured.")
            return 2
        file = save_results(
            args.output or ROOT / output["directory"],
            report,
            artifacts,
        )
    except (InputError, OSError, ValueError) as exc:
        LOGGER.error("%s", exc)
        return 2
    context, quality = report["analysis_context"], report["data_quality"]
    print("Input", ", ".join(path.name for path in args.input))
    print("Reports received", context["total_reports"])
    print("Observations received", context["total_observations"])
    print("Eligible numerical observations", context["eligible_observations"])
    print("Parameters available", report["overall_summary"]["available_parameters"])
    print("Analysis mode", report["analysis_mode"])
    print("Analytical validation", quality["analytical_validation_status"])
    for warning in (
        quality["warnings"] + quality["input_errors"] + quality["verification_errors"]
    ):
        LOGGER.warning("%s", warning)
    print("Final output", file.resolve())
    return {"blocked": 3, "invalid": 4}.get(report["analysis_status"], 0)


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    raise SystemExit(main())
