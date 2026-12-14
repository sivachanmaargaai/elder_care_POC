import re


def normalize_phone_number(value: str) -> str:
    """
    Normalize Indian mobile numbers to E.164.
    Accepts 10-digit Indian numbers, 91XXXXXXXXXX, or +91XXXXXXXXXX.
    """
    phone = re.sub(r"[\s()-]", "", value or "")

    if phone.startswith("00"):
        phone = "+" + phone[2:]

    if phone.startswith("+"):
        digits = phone[1:]
    else:
        digits = phone
        if len(digits) == 10:
            digits = "91" + digits

    if not digits.isdigit() or not digits.startswith("91") or len(digits) != 12:
        raise ValueError("Enter a valid 10-digit Indian mobile number.")

    # Indian mobile numbers begin with 6, 7, 8, or 9.
    if digits[2] not in "6789":
        raise ValueError("Enter a valid Indian mobile number.")

    return f"+{digits}"
