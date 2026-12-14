import logging
import re
import subprocess

logger = logging.getLogger(__name__)

CHOLESTEROL_RATIO_NAMES = {
    "total_cholesterol_hdl_ratio",
    "ldl_hdl_ratio",
}

LIPID_CONCENTRATION_NAMES = {
    "total_cholesterol",
    "ldl_cholesterol",
    "hdl_cholesterol",
    "triglycerides",
    "non_hdl_cholesterol",
}


def extract_pdf_text(file_content):

    try:

        result = subprocess.run(
            ["pdftotext", "-layout", "-", "-"],
            input=file_content,
            capture_output=True,
            timeout=30,
            check=True,
        )

        return result.stdout.decode(
            "utf-8",
            errors="replace",
        )

    except (
        subprocess.SubprocessError,
        OSError,
    ):

        logger.warning("PDF provenance text extraction unavailable.")
        return None


def normalize_text(text):

    return re.sub(
        r"\s+",
        " ",
        text.casefold(),
    ).strip()


def validate_result_origins(report, source_text):

    if not source_text:
        return report

    text = normalize_text(source_text)

    clear_group_rule = (
        "both cholesterol ratios are reported calculations"
        in text
        and
        "other results are reported values"
        in text
    )

    ambiguous_group_rule = (
        "cholesterol and ldl/hdl ratios - reported calculations"
        in text
        and
        "other analytes: reported results"
        in text
    )

    names = [
        item.standard_test_name
        for item in report.parameters
    ]

    expected_names = (
        CHOLESTEROL_RATIO_NAMES
        | LIPID_CONCENTRATION_NAMES
    )

    complete_lipid_panel = (
        len(names) == 7
        and set(names) == expected_names
    )

    if not complete_lipid_panel:
        return report

    if not clear_group_rule and not ambiguous_group_rule:
        return report

    for item in report.parameters:

        name = item.standard_test_name
        unit = (item.unit or "").strip().casefold()

        if name in CHOLESTEROL_RATIO_NAMES:

            if unit not in {
                "ratio",
                "dimensionless",
                "1",
            }:

                item.result_origin = "unknown"
                continue

            if clear_group_rule:
                item.result_origin = "reported_calculation"

            elif name == "ldl_hdl_ratio":
                # Explicitly named in the source note.
                item.result_origin = "reported_calculation"

            else:
                # Ambiguous group wording.
                item.result_origin = "unknown"

        elif name in LIPID_CONCENTRATION_NAMES:

            if unit != "mg/dl":

                item.result_origin = "unknown"
                continue

            if clear_group_rule:
                item.result_origin = "reported_value"

            elif name == "total_cholesterol":
                # Do not guess whether "cholesterol"
                # refers to the concentration or ratio.
                item.result_origin = "unknown"

            else:
                item.result_origin = "reported_value"

        if item.review_status != "unreadable":
            item.review_status = "needs_review"

    return report


def validate_pdf_provenance(
    report,
    file_content,
    content_type,
):

    if content_type != "application/pdf":
        return report

    source_text = extract_pdf_text(file_content)

    return validate_result_origins(
        report,
        source_text,
    )
