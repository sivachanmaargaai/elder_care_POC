def get_reference_range_context(reference_ranges):

    valid_ranges = []

    if isinstance(reference_ranges, list):

        for item in reference_ranges:

            if not isinstance(item, dict):
                continue

            if any(
                item.get(key) is not None
                and str(item.get(key)).strip()
                for key in ("text", "low", "high")
            ):
                valid_ranges.append(item)

    available = bool(valid_ranges)

    return {
        "laboratory_reference_available": available,
        "laboratory_reference_source": (
            "extracted_pdf" if available else None
        ),
        "laboratory_reference_count": len(valid_ranges),
        "laboratory_reference_verified": False,
        "laboratory_reference_included": False,
        "configured_reference_source": None,
        "configured_reference_applied": False,
    }
