import 'package:flutter/material.dart';

import '../../../../core/constants/app_dimensions.dart';
import '../../../../core/constants/app_spacing.dart';
import '../../../../core/responsive/responsive_layout.dart';
import '../../../../shared/widgets/app_bottom_navigation.dart';
import '../../../../shared/widgets/app_button.dart';
import '../../../../shared/widgets/app_text_field.dart';
import '../../domain/entities/health_record.dart';
import '../../domain/entities/record_review.dart';
import '../../domain/entities/record_upload.dart';
import '../../domain/repositories/record_review_repository.dart';
import '../../domain/repositories/records_repository.dart';

class ReviewExtractedDataScreen extends StatefulWidget {
  final RecordUploadDraft draft;
  final RecordReviewRepository reviewRepository;
  final RecordsRepository recordsRepository;

  const ReviewExtractedDataScreen({
    super.key,
    required this.draft,
    required this.reviewRepository,
    required this.recordsRepository,
  });

  @override
  State<ReviewExtractedDataScreen> createState() =>
      _ReviewExtractedDataScreenState();
}

class _ReviewExtractedDataScreenState extends State<ReviewExtractedDataScreen> {
  final _formKey = GlobalKey<FormState>();
  final _patientController = TextEditingController();
  final _hospitalController = TextEditingController();

  final _resultControllers = <TextEditingController>[];

  List<ExtractedTestResult> _results = [];
  DateTime? _reportDate;
  late RecordCategory _category;

  bool _loading = true;
  bool _saving = false;
  bool _savingOriginal = false;
  bool _loadFailed = false;

  String? _error;

  @override
  void initState() {
    super.initState();
    _category = widget.draft.category;
    _load();
  }

  @override
  void dispose() {
    _patientController.dispose();
    _hospitalController.dispose();

    for (final controller in _resultControllers) {
      controller.dispose();
    }

    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
      _error = null;
    });

    try {
      final data = await widget.reviewRepository.extract(widget.draft);

      if (!mounted) return;

      for (final controller in _resultControllers) {
        controller.dispose();
      }

      _resultControllers.clear();
      _resultControllers.addAll(
        data.results.map((result) => TextEditingController(text: result.value)),
      );

      setState(() {
        _patientController.text = data.patientName;
        _hospitalController.text = data.hospital;
        _reportDate = data.reportDate;
        _results = data.results;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _loadFailed = true;
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _chooseDate() async {
    if (_saving) return;

    final selected = await showDatePicker(
      context: context,
      initialDate: _reportDate ?? DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
    );

    if (!mounted || selected == null) return;

    setState(() {
      _reportDate = selected;
      _error = null;
    });
  }

  void _previewDocument() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Demo document'),
        content: Text(
          '${widget.draft.document.name}\n'
          '${widget.draft.document.fileType} · '
          '${widget.draft.document.sizeLabel}\n\n'
          'This is sample document metadata. '
          'An actual PDF or image is not attached.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _save({required bool originalOnly}) async {
    if (_saving) return;

    setState(() => _error = null);

    if (!originalOnly) {
      if (!_formKey.currentState!.validate()) return;

      if (_reportDate == null) {
        setState(() => _error = 'Please choose a report date.');
        return;
      }
    }

    FocusScope.of(context).unfocus();

    final review = RecordReviewSave(
      upload: widget.draft,
      patientName: originalOnly
          ? widget.draft.familyMember.label
          : _patientController.text.trim(),
      reportDate: originalOnly ? null : _reportDate,
      hospital: originalOnly
          ? widget.draft.hospital
          : _hospitalController.text.trim(),
      category: originalOnly ? widget.draft.category : _category,
      results: originalOnly
          ? const []
          : [
              for (var index = 0; index < _results.length; index++)
                ExtractedTestResult(
                  name: _results[index].name,
                  value: _resultControllers[index].text.trim(),
                  unit: _results[index].unit,
                ),
            ],
      originalOnly: originalOnly,
    );

    setState(() {
      _saving = true;
      _savingOriginal = originalOnly;
    });

    try {
      await widget.recordsRepository.saveRecord(review);

      if (!mounted) return;

      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _error = 'Unable to save the demo record. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Widget _section(List<Widget> children) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: _loading
            ? const Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Preparing sample extracted data',
                ),
              )
            : _loadFailed
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Unable to prepare sample data.'),
                    TextButton(
                      onPressed: _load,
                      child: const Text('Try again'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.maybePop(context),
                      child: const Text('Back'),
                    ),
                  ],
                ),
              )
            : _buildContent(),
      ),
      bottomNavigationBar: const AppBottomNavigation(
        selectedIndex: 1,
        isSubpage: true,
      ),
    );
  }

  Widget _buildContent() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.all(ResponsiveLayout.screenPadding(context)),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppDimensions.authMaxWidth,
          ),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _saving
                        ? null
                        : () => Navigator.maybePop(context),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Review Extracted Data'),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: colors.secondary,
                    borderRadius: BorderRadius.circular(
                      AppDimensions.radiusSmall,
                    ),
                  ),
                  child: Text(
                    'Sample extraction ready\n'
                    'Simulated values only. Review before saving.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                _section([
                  Text('Original document', style: theme.textTheme.titleSmall),
                  const SizedBox(height: AppSpacing.md),
                  const Icon(Icons.description_outlined),
                  const SizedBox(height: AppSpacing.sm),
                  Text(widget.draft.document.name, textAlign: TextAlign.center),
                  Text(
                    '${widget.draft.document.fileType} · '
                    '${widget.draft.document.sizeLabel}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
                  TextButton(
                    onPressed: _previewDocument,
                    child: const Text('View demo document details'),
                  ),
                ]),
                const SizedBox(height: AppSpacing.lg),
                _section([
                  Text(
                    'Extracted information',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Review required · '
                    '${widget.draft.familyMember.label}',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  AppTextField(
                    label: 'Patient name',
                    controller: _patientController,
                    enabled: !_saving,
                    suffixIcon: const Icon(Icons.edit_outlined),
                    validator: (value) {
                      return value == null || value.trim().isEmpty
                          ? 'Enter the patient name.'
                          : null;
                    },
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text('Report date', style: theme.textTheme.bodySmall),
                  TextButton.icon(
                    onPressed: _saving ? null : _chooseDate,
                    icon: const Icon(Icons.edit_calendar_outlined),
                    label: Text(
                      _reportDate == null
                          ? 'Choose report date'
                          : MaterialLocalizations.of(
                              context,
                            ).formatMediumDate(_reportDate!),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  AppTextField(
                    label: 'Hospital',
                    controller: _hospitalController,
                    enabled: !_saving,
                    suffixIcon: const Icon(Icons.edit_outlined),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text('Document type', style: theme.textTheme.bodySmall),
                  const SizedBox(height: AppSpacing.sm),
                  DropdownButtonFormField<RecordCategory>(
                    initialValue: _category,
                    isExpanded: true,
                    items: [
                      for (final category in RecordCategory.values)
                        DropdownMenuItem(
                          value: category,
                          child: Text(category.label),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() => _category = value);
                            }
                          },
                  ),
                ]),
                const SizedBox(height: AppSpacing.lg),
                _section([
                  Text(
                    'Extracted test results',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Illustrative values only',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  if (_results.isEmpty)
                    const Text(
                      'No structured results are available '
                      'for this demo document.',
                    )
                  else
                    _resultsTable(),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Tap a result to correct its value.',
                    style: theme.textTheme.bodySmall,
                  ),
                ]),
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.lg),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.error,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.xl),
                AppButton(
                  text: 'Confirm & Save Record',
                  isLoading: _saving && !_savingOriginal,
                  isDisabled: _saving,
                  onPressed: () => _save(originalOnly: false),
                ),
                const SizedBox(height: AppSpacing.md),
                AppButton(
                  text: 'Save original document only',
                  type: AppButtonType.outlined,
                  isLoading: _saving && _savingOriginal,
                  isDisabled: _saving,
                  onPressed: () => _save(originalOnly: true),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Demo records are kept in memory until '
                  'the app restarts. No actual AI service or '
                  'document upload is used.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _resultsTable() {
    final theme = Theme.of(context);

    Widget cell(String text) => Padding(
      padding: const EdgeInsets.all(AppSpacing.xs),
      child: Text(text, style: theme.textTheme.bodySmall),
    );

    return Table(
      columnWidths: const {
        0: FlexColumnWidth(3),
        1: FlexColumnWidth(2),
        2: FlexColumnWidth(2),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(children: [cell('Test'), cell('Result'), cell('Unit')]),
        for (var index = 0; index < _results.length; index++)
          TableRow(
            children: [
              cell(_results[index].name),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.xs),
                child: Semantics(
                  label: '${_results[index].name} result',
                  child: TextFormField(
                    controller: _resultControllers[index],
                    enabled: !_saving,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    style: theme.textTheme.bodySmall,
                    decoration: const InputDecoration(
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs,
                        vertical: AppSpacing.sm,
                      ),
                    ),
                    validator: (value) {
                      final text = value?.trim() ?? '';

                      if (text.isEmpty) return 'Required';

                      return double.tryParse(text.replaceAll(',', '')) == null
                          ? 'Use a number'
                          : null;
                    },
                  ),
                ),
              ),
              cell(_results[index].unit),
            ],
          ),
      ],
    );
  }
}
