import 'package:flutter/material.dart';

import '../../../../app/routes/app_routes.dart';
import '../../../../core/constants/app_dimensions.dart';
import '../../../../core/constants/app_spacing.dart';
import '../../../../core/responsive/responsive_layout.dart';
import '../../../../shared/widgets/app_bottom_navigation.dart';
import '../../../../shared/widgets/app_button.dart';
import '../../../../shared/widgets/app_text_field.dart';
import '../../domain/entities/health_record.dart';
import '../../domain/entities/record_upload.dart';
import '../../domain/repositories/record_upload_repository.dart';

class UploadRecordScreen extends StatefulWidget {
  final RecordUploadRepository repository;
  final FamilyMember initialMember;

  const UploadRecordScreen({
    super.key,
    required this.repository,
    this.initialMember = FamilyMember.father,
  });

  @override
  State<UploadRecordScreen> createState() => _UploadRecordScreenState();
}

class _UploadRecordScreenState extends State<UploadRecordScreen> {
  final _formKey = GlobalKey<FormState>();

  final _titleController = TextEditingController();
  final _hospitalController = TextEditingController();
  final _notesController = TextEditingController();

  late FamilyMember _familyMember;
  RecordCategory? _category;
  RecordDocument? _document;

  bool _submitted = false;
  bool _isLoading = false;
  bool _hasError = false;

  String? _message;

  @override
  void initState() {
    super.initState();
    _familyMember = widget.initialMember;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _hospitalController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _clearMessage() {
    if (_message == null) return;

    setState(() {
      _message = null;
      _hasError = false;
    });
  }

  Future<void> _chooseDocument({required bool camera}) async {
    if (_isLoading) return;

    final documents = widget.repository.demoDocuments
        .where((document) => !camera || document.fileType != 'PDF')
        .toList();

    final selected = await showModalBottomSheet<RecordDocument>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);

        return SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                camera ? 'Demo camera capture' : 'Choose a demo file',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Select a sample document. '
                'Your camera and local files are not accessed.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.lg),
              if (documents.isEmpty) const Text('No demo documents available.'),
              for (final document in documents)
                ListTile(
                  leading: Icon(
                    document.fileType == 'PDF'
                        ? Icons.picture_as_pdf_outlined
                        : Icons.image_outlined,
                  ),
                  title: Text(document.name),
                  subtitle: Text(
                    '${document.fileType} · ${document.sizeLabel}',
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop(document);
                  },
                ),
            ],
          ),
        );
      },
    );

    if (!mounted || selected == null) return;

    setState(() {
      _document = selected;
      _message = null;
      _hasError = false;
    });
  }

  Future<void> _upload() async {
    if (_isLoading) return;

    setState(() {
      _submitted = true;
      _message = null;
      _hasError = false;
    });

    final validForm = _formKey.currentState!.validate();

    if (!validForm || _document == null) return;

    FocusScope.of(context).unfocus();

    final enteredTitle = _titleController.text.trim();

    final draft = RecordUploadDraft(
      document: _document!,
      familyMember: _familyMember,
      category: _category!,
      title: enteredTitle.isEmpty ? _document!.name : enteredTitle,
      hospital: _hospitalController.text.trim(),
      notes: _notesController.text.trim(),
    );

    setState(() => _isLoading = true);

    try {
      await widget.repository.prepareUpload(draft);

      if (!mounted) return;

      final saved = await Navigator.of(
        context,
      ).pushNamed(AppRoutes.reviewExtractedData, arguments: draft);

      if (!mounted) return;
      if (saved == true) {
        Navigator.of(context).pop(true);
      }
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _hasError = true;
        _message = 'Unable to prepare the document. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.all(ResponsiveLayout.screenPadding(context)),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppDimensions.authMaxWidth,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(Icons.arrow_back),
                      label: const Text('Upload Record'),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    'Add a health document',
                    style: theme.textTheme.headlineSmall,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Upload a medical document to keep '
                    'your family’s health history organized.',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      border: Border.all(color: colors.outline),
                      borderRadius: BorderRadius.circular(
                        AppDimensions.cardRadius,
                      ),
                    ),
                    child: Column(
                      children: [
                        CircleAvatar(
                          backgroundColor: colors.secondary,
                          foregroundColor: colors.onSecondary,
                          child: const Icon(Icons.cloud_upload_outlined),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          _document?.name ?? 'Choose your document',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          _document == null
                              ? 'PDF, JPG or PNG · Demo documents'
                              : '${_document!.fileType} · '
                                    '${_document!.sizeLabel}',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall,
                        ),
                        if (_document != null)
                          TextButton(
                            onPressed: _isLoading
                                ? null
                                : () {
                                    setState(() {
                                      _document = null;
                                      _message = null;
                                    });
                                  },
                            child: const Text('Remove document'),
                          ),
                        const SizedBox(height: AppSpacing.lg),
                        _documentButtons(),
                      ],
                    ),
                  ),
                  if (_submitted && _document == null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        'Please choose a document.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.error,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.xl),
                  Form(
                    key: _formKey,
                    autovalidateMode: _submitted
                        ? AutovalidateMode.onUserInteraction
                        : AutovalidateMode.disabled,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Who does this record belong to?',
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        DropdownButtonFormField<FamilyMember>(
                          initialValue: _familyMember,
                          isExpanded: true,
                          items: [
                            for (final member in FamilyMember.values)
                              DropdownMenuItem(
                                value: member,
                                child: Text(member.label),
                              ),
                          ],
                          onChanged: _isLoading
                              ? null
                              : (value) {
                                  if (value == null) return;

                                  setState(() {
                                    _familyMember = value;
                                    _message = null;
                                  });
                                },
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Text(
                          'Record category',
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        DropdownButtonFormField<RecordCategory>(
                          initialValue: _category,
                          isExpanded: true,
                          hint: const Text('Select category'),
                          items: [
                            for (final category in RecordCategory.values)
                              DropdownMenuItem(
                                value: category,
                                child: Text(category.label),
                              ),
                          ],
                          validator: (value) {
                            return value == null
                                ? 'Please select a record category.'
                                : null;
                          },
                          onChanged: _isLoading
                              ? null
                              : (value) {
                                  setState(() {
                                    _category = value;
                                    _message = null;
                                  });
                                },
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        AppTextField(
                          label: 'Document title (optional)',
                          hint: 'e.g. Complete Blood Count Report',
                          controller: _titleController,
                          enabled: !_isLoading,
                          textInputAction: TextInputAction.next,
                          onChanged: (_) => _clearMessage(),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        AppTextField(
                          label: 'Hospital / Clinic (optional)',
                          hint: 'Enter hospital or clinic name',
                          controller: _hospitalController,
                          enabled: !_isLoading,
                          textInputAction: TextInputAction.next,
                          onChanged: (_) => _clearMessage(),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        AppTextField(
                          label: 'Additional notes (optional)',
                          hint: 'Add any relevant information...',
                          controller: _notesController,
                          enabled: !_isLoading,
                          maxLines: 3,
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.newline,
                          onChanged: (_) => _clearMessage(),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    decoration: BoxDecoration(
                      color: colors.secondary,
                      borderRadius: BorderRadius.circular(
                        AppDimensions.radiusMedium,
                      ),
                    ),
                    child: Text(
                      'AI-powered extraction preview\n'
                      'Extraction will be simulated in the next step. '
                      'You will review the information before saving.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  AppButton(
                    text: 'Upload & Continue',
                    isLoading: _isLoading,
                    onPressed: _upload,
                  ),
                  if (_message != null) ...[
                    const SizedBox(height: AppSpacing.lg),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _message!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: _hasError ? colors.error : colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    'Demo selection only. No camera or local files '
                    'are accessed.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: const AppBottomNavigation(
        selectedIndex: 1,
        isSubpage: true,
      ),
    );
  }

  Widget _documentButtons() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 360;
        final width = stacked
            ? constraints.maxWidth
            : (constraints.maxWidth - AppSpacing.md) / 2;

        return Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.md,
          children: [
            SizedBox(
              width: width,
              child: AppButton(
                text: 'Scan with Camera',
                type: AppButtonType.secondary,
                isDisabled: _isLoading,
                onPressed: () => _chooseDocument(camera: true),
              ),
            ),
            SizedBox(
              width: width,
              child: AppButton(
                text: 'Browse Files',
                isDisabled: _isLoading,
                onPressed: () => _chooseDocument(camera: false),
              ),
            ),
          ],
        );
      },
    );
  }
}
