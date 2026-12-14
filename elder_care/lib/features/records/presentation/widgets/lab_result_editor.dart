import 'dart:convert';
import 'package:flutter/material.dart';
import '../../domain/entities/lab_report.dart';

/// An isolated edit draft. Closing the sheet never mutates the source report.
class LabResultEditor extends StatefulWidget {
  final Map<String, dynamic> result;
  const LabResultEditor({super.key, required this.result});

  @override
  State<LabResultEditor> createState() => _LabResultEditorState();
}

class _LabResultEditorState extends State<LabResultEditor> {
  final _form = GlobalKey<FormState>();
  late final Map<String, dynamic> _draft =
      jsonDecode(jsonEncode(widget.result)) as Map<String, dynamic>;
  String? _error;
  final _numericModes = <String, bool>{};

  void _save() {
    if (!_form.currentState!.validate()) return;
    try {
      ExtractedLabReport.fromJson({
        'report_name': 'Result review',
        'report_type': 'unknown',
        'parameters': [_draft],
      }).validateForSave();
    } on FormatException catch (error) {
      setState(() => _error = error.message);
      return;
    }
    FocusScope.of(context).unfocus();
    Navigator.of(context).pop(_draft);
  }

  Widget _field(
    Map<String, dynamic> data,
    String keyName,
    String label, {
    required String path,
    bool numeric = false,
    bool required = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        key: ValueKey('$path/$keyName'),
        initialValue: data[keyName]?.toString() ?? '',
        decoration: InputDecoration(labelText: label, alignLabelWithHint: true),
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true, signed: true)
            : TextInputType.text,
        textInputAction: TextInputAction.next,
        maxLines: numeric ? 1 : null,
        onChanged: (value) {
          data[keyName] = value.trim().isEmpty && !required
              ? null
              : value.trim();
          if (_error != null) setState(() => _error = null);
        },
        validator: (value) {
          final text = value?.trim() ?? '';
          if (required && text.isEmpty) return 'Enter the test name.';
          if (required && text.length > 200) {
            return 'Use 200 characters or fewer.';
          }
          if (numeric && text.isNotEmpty) {
            final parsed = double.tryParse(text);
            if (parsed == null || !parsed.isFinite) {
              return 'Enter a number without commas, or leave blank.';
            }
          }
          if (keyName == 'comparator' &&
              text.isNotEmpty &&
              !const {'<', '<=', '>', '>=', '=', 'between'}.contains(text)) {
            return 'Use <, <=, >, >=, =, or between.';
          }
          return null;
        },
      ),
    );
  }

  String _friendly(Object? value) {
    const labels = {
      'needs_review': 'Needs review',
      'unknown': 'Not specified',
      'matched': 'Matched to the test catalog',
      'reviewed': 'Marked clear during extraction',
      'unreadable': 'Could not be read clearly',
    };
    final text = value?.toString() ?? '';
    return labels[text] ?? text.replaceAll('_', ' ');
  }

  Widget _detail(String label, Object? value) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 3),
        Text(
          value?.toString() ?? '',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ],
    ),
  );

  Widget _fields(
    Map<String, dynamic> data,
    String path, {
    bool component = false,
  }) {
    final hasNumeric = _numericModes.putIfAbsent(
      path,
      () => data['value_numeric'] != null || data['value_text'] == null,
    );
    final ranges = (data['reference_ranges'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    final components = (data['components'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _field(
          data,
          component ? 'name' : 'test_name',
          'Test name',
          path: path,
          required: true,
        ),
        // Keep the chosen value field stable while typing; fields have persistent
        // keys and both numeric and textual values are preserved in the draft.
        _field(
          data,
          hasNumeric ? 'value_numeric' : 'value_text',
          hasNumeric ? 'Numeric result' : 'Text result',
          path: path,
          numeric: hasNumeric,
        ),
        _field(data, 'unit', 'Unit', path: path),
        for (var index = 0; index < ranges.length; index++)
          ExpansionTile(
            key: ValueKey('$path/reference/$index'),
            tilePadding: EdgeInsets.zero,
            title: Text('Reference range ${index + 1}'),
            children: [
              _field(
                ranges[index],
                'text',
                'Displayed reference',
                path: '$path/reference/$index',
              ),
              _field(
                ranges[index],
                'comparator',
                'Comparator',
                path: '$path/reference/$index',
              ),
              _field(
                ranges[index],
                'low',
                'Lower bound',
                path: '$path/reference/$index',
                numeric: true,
              ),
              _field(
                ranges[index],
                'high',
                'Upper bound',
                path: '$path/reference/$index',
                numeric: true,
              ),
              _field(
                ranges[index],
                'unit',
                'Reference unit',
                path: '$path/reference/$index',
              ),
            ],
          ),
        ExpansionTile(
          key: ValueKey('$path/details'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(top: 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: const Text('More details'),
          subtitle: const Text('Source information and optional values'),
          children: [
            _field(
              data,
              hasNumeric ? 'value_text' : 'value_numeric',
              hasNumeric
                  ? 'Text result / qualifier (optional)'
                  : 'Numeric result (optional)',
              path: path,
              numeric: !hasNumeric,
            ),
            if (data['standard_test_name'] != null)
              _detail('Standard test name', data['standard_test_name']),
            if (data['standardization_status'] != null)
              _detail(
                'Test-name matching',
                _friendly(data['standardization_status']),
              ),
            if (data['status'] != null)
              _detail('Status from the document', _friendly(data['status'])),
            if (data['abnormal_flag'] != null)
              _detail('Flag from the document', data['abnormal_flag']),
            if (data['review_status'] != null)
              _detail(
                'Extraction review flag',
                _friendly(data['review_status']),
              ),
            if (data['extraction_confidence'] != null) ...[
              _detail('AI confidence estimate', data['extraction_confidence']),
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'This estimate does not replace checking the original report.',
                ),
              ),
            ],
            for (final pair in const {
              'specimen': 'Specimen',
              'method': 'Method',
              'source_page': 'Source page',
              'original_text': 'Original text',
            }.entries)
              if (data[pair.key] != null) _detail(pair.value, data[pair.key]),
          ],
        ),
        for (var index = 0; index < components.length; index++)
          ExpansionTile(
            key: ValueKey('$path/component/$index'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(top: 12),
            title: Text('Component ${index + 1}'),
            children: [
              _fields(
                components[index],
                '$path/component/$index',
                component: true,
              ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final theme = Theme.of(context);
    return AnimatedPadding(
      duration: const Duration(milliseconds: 150),
      padding: EdgeInsets.only(bottom: keyboard),
      child: SizedBox(
        height: (MediaQuery.sizeOf(context).height - keyboard) * .9,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Edit test result',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cancel editing',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Check this result against the original report.',
                      ),
                      const SizedBox(height: 16),
                      _fields(_draft, 'result'),
                      if (_error != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            _error!,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            SafeArea(
              top: false,
              minimum: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _save,
                      child: const Text('Save changes'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
