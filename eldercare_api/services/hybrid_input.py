"""Compact, read-only analytical input for the lipid POC; not a clinical engine."""
from datetime import date, time
from decimal import Decimal, InvalidOperation
import math

LIPID_PARAMETERS = (
    'total_cholesterol', 'ldl_cholesterol', 'hdl_cholesterol',
    'triglycerides', 'non_hdl_cholesterol',
    'total_cholesterol_hdl_ratio', 'ldl_hdl_ratio',
)
ORIGINS = {'reported_value', 'reported_calculation', 'unknown'}


def number(value):
    """Return a JSON number without silently rounding a stored decimal."""
    if value is None or isinstance(value, bool):
        return None
    try:
        d = Decimal(str(value))
        if not d.is_finite():
            return None
        if d == d.to_integral_value() and abs(d) <= 2**53 - 1:
            return int(d)
        f = float(d)
        return f if math.isfinite(f) and Decimal(str(f)) == d else None
    except (InvalidOperation, ValueError, OverflowError, TypeError):
        return None


def date_string(value):
    try:
        d = date.fromisoformat(str(value))
        return d.isoformat() if date(1900, 1, 1) <= d <= date.today() else None
    except (ValueError, TypeError):
        return None


def sex_context(context):
    context = context or {}
    sex = context.get('sex')
    if isinstance(sex, str):
        sex = sex.strip().lower()
        sex = {'m': 'male', 'f': 'female'}.get(sex, sex)
    return {'date_of_birth': date_string(context.get('date_of_birth')),
            'age_years': context.get('age_years'), 'sex': sex}


def collection_time(report, source):
    """Never infer UTC. Stored wall time is authoritative; raw export is evidence."""
    stored = report.get('sample_collection_time')
    if stored is None:
        return None, 'missing'
    stored_text = stored.isoformat() if isinstance(stored, time) else str(stored)
    try:
        stored_time = time.fromisoformat(stored_text.replace('Z', '+00:00'))
    except ValueError:
        return None, 'invalid'
    if stored_time.tzinfo is not None:
        return stored_text, 'database_offset'
    for snapshot, provenance in (
        (source.get('confirmed_extraction_snapshot'), 'confirmed_extraction_unverified'),
        ((source.get('historical_extraction_evidence') or {}).get('report'),
         'supplied_extraction_unverified'),
    ):
        if not isinstance(snapshot, dict):
            continue
        original = snapshot.get('specimen_collection_time')
        if not isinstance(original, str):
            continue
        try:
            candidate = time.fromisoformat(original.replace('Z', '+00:00'))
        except ValueError:
            continue
        if candidate.replace(tzinfo=None) == stored_time.replace(tzinfo=None):
            return original, provenance if candidate.tzinfo is not None else 'offset_unknown'
    return stored_text, 'offset_unknown'


def make_ranges(raw_ranges):
    ranges = []
    issues = set()
    for raw in raw_ranges or []:
        if not isinstance(raw, dict):
            issues.add('invalid_reference_range')
            continue
        item = {'text': raw.get('text'), 'comparator': raw.get('comparator')}
        for key in ('low', 'high'):
            if raw.get(key) is not None:
                item[key] = number(raw[key])
                if item[key] is None:
                    issues.add('invalid_reference_bound')
        item['unit'] = raw.get('unit')
        item['applies_to'] = raw.get('applies_to')
        if item['unit'] is None:
            issues.add('reference_range_unit_unknown')
        ranges.append(item)
    if not ranges:
        issues.add('laboratory_reference_ranges_missing')
    return ranges, issues


def build_hybrid_input(history):
    """Project an owner-authorized history with DB-backed internal source fields."""
    reports = []
    blockers = set()
    warnings = set()
    excluded_reports = 0
    approved_count = 0
    for entry in history['reports']:
        r = entry['report']
        # Fail closed if installer didn't add the internal database-backed fields.
        source = entry['_hybrid_source']
        verification = r['verification_context']
        readiness = r['analysis_readiness']
        selected = [p for p in r['parameters'] if p.get('standard_test_name') in LIPID_PARAMETERS]
        if not selected:
            excluded_reports += 1
            continue
        report_blockers = set(readiness.get('blocking_issues') or [])
        report_blockers.add('clinical_authorization_not_implemented')
        report_warnings = set(readiness.get('warnings') or [])
        excluded = len(r['parameters']) - len(selected)
        if excluded:
            report_warnings.add('non_lipid_or_unmapped_parameters_excluded')
        ids = [p['standard_test_name'] for p in selected]
        if len(set(ids)) != len(ids):
            report_blockers.add('repeated_lipid_parameter_requires_review')
        if set(ids) != set(LIPID_PARAMETERS):
            report_warnings.add('lipid_panel_incomplete')
        parameters = []
        all_ranges = []
        for p in selected:
            raw = p['_hybrid_source']
            validation = p['standardization_validation']
            ranges, range_issues = make_ranges(raw.get('reference_ranges'))
            report_warnings.update(range_issues)
            all_ranges.extend(ranges)
            val = number(p.get('value_numeric'))
            technical = validation.get('technical_validation_passed') is True and val is not None
            if not technical:
                report_blockers.add('parameter_technical_validation_failed')
            if technical and validation.get('standardization_approved') is True:
                approved_count += 1
            test_date = date_string(raw.get('test_date'))
            if test_date is None:
                report_warnings.add('individual_test_date_missing_or_invalid')
            origin = raw.get('result_origin')
            if origin not in ORIGINS:
                origin = 'unknown'
            if origin == 'unknown':
                report_warnings.add('result_origin_unknown')
            parameters.append({
                'parameter': p['standard_test_name'], 'value': val, 'unit': p.get('unit'),
                'test_date': test_date, 'reference_ranges': ranges,
                'method': p.get('method'), 'result_origin': origin,
                'reported_status': p.get('status'),
                'standardization_status': p.get('standardization_status'),
                'technical_validation_passed': technical,
                'standardization_review_status': p.get('standardization_review_status') or 'pending',
                'review_status': p.get('review_status'),
            })
        # Factor out only a truly shared applicability. Otherwise retain each range's context.
        applicability = [a.get('applies_to') for a in all_ranges]
        common = applicability[0] if applicability and applicability[0] and all(a == applicability[0] for a in applicability) else None
        if common is not None:
            for a in all_ranges:
                a.pop('applies_to', None)
        parameters.sort(key=lambda p: (LIPID_PARAMETERS.index(p['parameter']), p['test_date'] or '9999-12-31'))
        sample_time, time_source = collection_time(r, source)
        if time_source in {'offset_unknown', 'missing', 'invalid'}:
            report_warnings.add('collection_time_offset_not_available')
        synthetic = verification.get('is_synthetic')
        if synthetic is not True and not (synthetic is False and verification.get('data_classification') == 'non_synthetic'):
            synthetic = None
        if synthetic is True:
            report_blockers.add('synthetic_report_not_for_clinical_use')
        elif synthetic is not False or verification.get('data_classification') != 'non_synthetic':
            report_blockers.add('report_classification_unknown')
        blockers.update(report_blockers)
        warnings.update(report_warnings)
        ranges_verified = bool(selected) and all(
            bool(p['_hybrid_source'].get('reference_ranges')) and
            p['reference_range_context'].get('laboratory_reference_verified') is True
            for p in selected
        )
        reports.append({
            'report_id': str(entry['report_id']),
            'extraction_id': str(source['extraction_id']) if source.get('extraction_id') else None,
            'file_name': entry['file_name'], 'laboratory_name': r.get('laboratory_name'),
            'report_date': date_string(r.get('report_date')),
            'sample_collection_date': date_string(r.get('sample_collection_date')),
            'sample_collection_time': sample_time,
            'patient_context': sex_context(r.get('patient_context')),
            'specimen': r.get('specimen'), 'fasting_status': r.get('fasting_status'),
            'fasting_duration_hours': number(r.get('fasting_duration_hours')),
            'reference_applies_to': common,
            'quality': {
                'analysis_status': 'blocked', 'verification_status': verification.get('verification_status'),
                'source_verified': verification.get('source_verified') is True,
                'date_verified': verification.get('date_verified') is True,
                'patient_identity_verified': verification.get('patient_identity_verified') is True,
                'duplicate_status': r['duplicate_validation'].get('status'),
                'reference_ranges_verified': ranges_verified,
                'is_synthetic': synthetic,
                'demographic_status': r['demographic_validation'].get('status'),
                'collection_time_source': time_source,
                'clinical_analysis_allowed': False, 'trend_analysis_allowed': False,
                'blocking_issues': sorted(report_blockers),
                **({'excluded_parameter_count': excluded} if excluded else {}),
            },
            'parameters': parameters,
        })
    if excluded_reports:
        warnings.add('reports_without_lipid_parameters_excluded')
    reports.sort(key=lambda r: (r['sample_collection_date'] or r['report_date'] or '9999-12-31', r['report_id']))
    flags = [r['quality']['is_synthetic'] for r in reports]
    synthetic = True if any(v is True for v in flags) else (False if flags and all(v is False for v in flags) else None)
    total = sum(len(r['parameters']) for r in reports)
    technical = sum(p['technical_validation_passed'] for r in reports for p in r['parameters'])
    return {
        'schema_version': '1.0', 'analysis_type': 'lipid_profile', 'is_synthetic': synthetic,
        'patient_profile_id': str(history['patient_profile_id']),
        'patient_context': sex_context(history.get('patient_context')),
        'total_reports': len(reports),
        'data_quality': {
            'status': 'blocked' if reports else 'no_data', 'clinical_analysis_allowed': False,
            'analysis_ready_reports': 0, 'technically_valid_parameters': technical,
            'approved_parameters': approved_count, 'blocking_issues': sorted(blockers),
            'warnings': sorted(warnings), 'requires_manual_review': bool(reports),
            'total_parameters': total,
            **({'excluded_report_count': excluded_reports} if excluded_reports else {}),
        },
        'reports': reports,
    }
