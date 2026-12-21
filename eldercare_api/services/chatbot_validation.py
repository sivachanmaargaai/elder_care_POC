"""Deterministic evidence and numerical checks before semantic answer review."""

import re
from decimal import Decimal, InvalidOperation

from schemas.chatbot import ChatEvidence, ChatbotDraft
from services.chatbot_context import json_text


NUMBER = re.compile(r"(?<![\w.])(?:\d{4}-\d{2}-\d{2}|[+-]?(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d+)?|[+-]?\.\d+)")
DATE = re.compile(r"\d{4}-\d{2}-\d{2}\Z")
MAX_ANSWER_CHARS = 6000
MAX_EVIDENCE_PATHS = 40


def _resolve_pointer(context: dict, path: str):
    if not path.startswith("/") or len(path) > 500:
        raise ValueError("Invalid evidence path.")
    value = context
    for part in path[1:].split("/"):
        if re.search(r"~(?![01])", part):
            raise ValueError("Invalid JSON Pointer escape.")
        key = part.replace("~1", "/").replace("~0", "~")
        if isinstance(value, list):
            if not re.fullmatch(r"0|[1-9]\d*", key):
                raise ValueError("Invalid evidence index.")
            value = value[int(key)]
        elif isinstance(value, dict):
            value = value[key]
        else:
            raise ValueError("Evidence is not addressable.")
    return value


def _tokens(text: str) -> set[str]:
    tokens = set()
    for match in NUMBER.finditer(text.replace("−", "-")):
        token = match.group()
        if DATE.fullmatch(token):
            tokens.add(token)
        else:
            try:
                tokens.add(str(Decimal(token.replace(",", "")).normalize()))
            except InvalidOperation:
                continue
    return tokens


def validate_draft(draft: ChatbotDraft, context: dict) -> tuple[list[ChatEvidence], list[str]]:
    errors = []
    evidence = []
    if not draft.answer.strip() or len(draft.answer) > MAX_ANSWER_CHARS:
        errors.append("Answer is empty or exceeds the response limit.")
    if len(draft.evidence_paths) > MAX_EVIDENCE_PATHS:
        return [], errors + ["Too many evidence paths; cite only relevant facts."]

    for path in dict.fromkeys(draft.evidence_paths):
        try:
            value = _resolve_pointer(context, path)
            if len(json_text(value).encode("utf-8")) > 4000:
                raise ValueError("Evidence is too broad.")
            evidence.append(ChatEvidence(path=path, value=value))
        except (KeyError, IndexError, ValueError, TypeError, OverflowError):
            errors.append(f"Invalid or overly broad evidence path: {path[:100]}")

    if draft.answer_kind == "report_answer" and not evidence:
        errors.append("Report answers must cite analytical evidence.")

    numbers = _tokens(draft.answer)
    supported = set().union(*(_tokens(json_text(item.value)) for item in evidence))
    if numbers - supported:
        errors.append("Answer contains numerical values or dates absent from cited evidence.")
    return evidence, errors
