import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../shared/widgets/app_bottom_navigation.dart';
import '../../data/repositories/lab_report_api_repository.dart';
import '../../domain/entities/lab_report.dart';
import '../widgets/record_page_style.dart';
import '../widgets/lab_document_preview.dart';
import '../widgets/lab_result_editor.dart';

Future<LabPdf?> pickLabPdf() async {
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png'],
  );
  if (file == null) return null;
  if ((await file.length() ?? 0) > LabPdf.maxBytes) {
    throw const FormatException('The document must be 10 MB or smaller.');
  }
  final builder = BytesBuilder(copy: false);
  await for (final chunk in file.readAsByteStream()) {
    builder.add(chunk);
    if (builder.length > LabPdf.maxBytes) {
      throw const FormatException('The document must be 10 MB or smaller.');
    }
  }
  return LabPdf(name: file.name, bytes: builder.takeBytes());
}

class LiveLabReportScreen extends StatefulWidget {
  final LabReportApiRepository repository;
  final Future<LabPdf?> Function()? pickPdf;
  final Future<LabDocument?> Function()? pickCamera;
  final String? initialPatientId;
  final Widget Function(BuildContext, LabDocument)? previewBuilder;
  const LiveLabReportScreen({
    super.key,
    required this.repository,
    this.pickPdf,
    this.pickCamera,
    this.initialPatientId,
    this.previewBuilder,
  });

  @override
  State<LiveLabReportScreen> createState() => _LiveLabReportScreenState();
}

class _LiveLabReportScreenState extends State<LiveLabReportScreen> {
  final _form = GlobalKey<FormState>();
  final _scroll = ScrollController();
  List<PatientChoice> _patients = [];
  PatientChoice? _patient;
  LabPdf? _pdf;
  ExtractedLabReport? _report;
  LabSaveReceipt? _receipt;
  bool _loadingPatients = true;
  bool _busy = false;
  bool _extractFailed = false;
  DuplicateLabReportException? _duplicate;
  bool _originalTab = false;
  String _activity = '';
  bool _reviewed = false;
  bool _saveUncertain = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPatients();
    _recoverCamera();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<LabDocument> _readPhoto(XFile file) async {
    if (await file.length() > LabDocument.maxBytes) {
      throw const FormatException('The image must be 10 MB or smaller.');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in file.openRead()) {
      bytes.add(chunk);
      if (bytes.length > LabDocument.maxBytes) {
        throw const FormatException('The image must be 10 MB or smaller.');
      }
    }
    return LabDocument(name: file.name, bytes: bytes.takeBytes());
  }

  Future<void> _recoverCamera() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final data = await ImagePicker().retrieveLostData();
      if (data.files?.isNotEmpty != true) return;
      final photo = await _readPhoto(data.files!.first);
      if (mounted && _pdf == null && !_busy) {
        setState(() => _replaceDocument(photo));
      }
    } catch (_) {
      /* Manual selection remains available if no camera data can be recovered. */
    }
  }

  Future<void> _loadPatients({bool forceRefresh = false}) async {
    setState(() {
      _loadingPatients = true;
      _error = null;
    });
    try {
      final patients = await widget.repository.fetchPatients(
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _patients = patients;
        _patient =
            patients
                .where((p) => p.id == widget.initialPatientId)
                .firstOrNull ??
            (patients.length == 1 ? patients.first : null);
      });
    } catch (error) {
      if (mounted) setState(() => _error = labErrorMessage(error));
    } finally {
      if (mounted) setState(() => _loadingPatients = false);
    }
  }

  void _replaceDocument(LabDocument? document) {
    _originalTab = false;
    _pdf = document;
    _report = null;
    _receipt = null;
    _reviewed = false;
    _saveUncertain = false;
    _extractFailed = false;
    _duplicate = null;
    _error = null;
  }

  Future<void> _choosePdf({bool camera = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _activity = camera ? 'Opening camera…' : 'Choosing a document…';
    });
    try {
      LabDocument? pdf;
      if (camera) {
        if (widget.pickCamera != null) {
          pdf = await widget.pickCamera!();
        } else {
          final file = await ImagePicker().pickImage(
            source: ImageSource.camera,
            requestFullMetadata: false,
          );
          if (file != null) pdf = await _readPhoto(file);
        }
      } else {
        pdf = await (widget.pickPdf ?? pickLabPdf)();
      }
      if (!mounted || pdf == null) return;
      setState(() => _replaceDocument(pdf));
    } catch (error) {
      if (mounted) setState(() => _error = labErrorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _extract() async {
    if (_busy || _duplicate != null || _patient == null || _pdf == null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _extractFailed = false;
      _activity = 'Processing your document…';
    });
    try {
      final report = await widget.repository.extract(_patient!, _pdf!);
      if (mounted) {
        setState(() {
          _originalTab = false;
          _report = report;
          _reviewed = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
        });
      }
    } on DuplicateLabReportException catch (error) {
      if (mounted) setState(() => _duplicate = error);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = labErrorMessage(error);
          _extractFailed = true;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy ||
        _duplicate != null ||
        _saveUncertain ||
        !_reviewed ||
        !_form.currentState!.validate()) {
      return;
    }
    final report = _report!;
    try {
      report.validateForSave();
    } on FormatException catch (error) {
      setState(() => _error = error.message);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _activity = 'Saving your record…';
    });
    try {
      final receipt = await widget.repository.confirm(_patient!, _pdf!, report);
      if (mounted) {
        setState(() {
          _receipt = receipt;
          _pdf = null;
          _report = null;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
        });
      }
    } on DuplicateLabReportException catch (error) {
      if (mounted) setState(() => _duplicate = error);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saveUncertain = error is LabRequestException && error.saveUncertain;
          _error = _saveUncertain
              ? 'Save status is uncertain. The report may already be saved. Do not upload it again until its status is checked.'
              : labErrorMessage(error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _section(String title, List<Widget> children) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );

  Widget _metadataRow(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        Material(
          color: Theme.of(context).scaffoldBackgroundColor,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Text(value, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ),
      ],
    ),
  );

  Future<void> _editReportField(
    String key,
    String label, {
    bool date = false,
  }) async {
    final report = _report;
    if (report == null || _busy) return;
    var fieldValue = report.data[key]?.toString() ?? '';
    final form = GlobalKey<FormState>();
    final edited = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Edit $label'),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: fieldValue,
            onChanged: (value) => fieldValue = value,
            autofocus: true,
            decoration: InputDecoration(
              labelText: label,
              helperText: date ? 'YYYY-MM-DD' : null,
            ),
            validator: (value) {
              final text = value?.trim() ?? '';
              if (key == 'report_name' && text.isEmpty) {
                return 'Enter a report name.';
              }
              if (text.length > 200) return 'Use 200 characters or fewer.';
              if (date && text.isNotEmpty) {
                final parsed = DateTime.tryParse(text);
                if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text) ||
                    parsed == null ||
                    parsed.toIso8601String().split('T').first != text) {
                  return 'Enter a valid date as YYYY-MM-DD.';
                }
              }
              return null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(dialog, fieldValue.trim());
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (!mounted || edited == null) return;
    setState(() {
      report.data[key] = edited.isEmpty ? null : edited;
      _reviewed = false;
      _error = null;
    });
  }

  Future<void> _editReportType() async {
    final report = _report;
    if (report == null || _busy) return;
    final selected = await showDialog<String>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('Document type'),
        children: [
          for (final type in const [
            'blood',
            'urine',
            'stool',
            'culture',
            'serology',
            'hormone',
            'coagulation',
            'other',
            'unknown',
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, type),
              child: Text(type),
            ),
        ],
      ),
    );
    if (!mounted || selected == null) return;
    setState(() {
      report.data['report_type'] = selected;
      _reviewed = false;
    });
  }

  Future<void> _editResult(int index) async {
    final report = _report;
    if (report == null || _busy) return;
    final edited = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => LabResultEditor(result: report.parameters[index]),
    );
    if (!mounted || edited == null) return;
    setState(() {
      report.parameters[index] = edited;
      _reviewed = false;
      _error = null;
    });
  }

  Widget _editableMetadataRow(String label, String key, {bool date = false}) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label, style: Theme.of(context).textTheme.bodySmall),
        subtitle: Text(_report!.data[key]?.toString() ?? 'Not provided'),
        trailing: const Icon(Icons.edit_outlined),
        onTap: _busy ? null : () => _editReportField(key, label, date: date),
      );
  Widget _documentPreview() =>
      widget.previewBuilder?.call(context, _pdf!) ??
      LabDocumentPreview(key: ObjectKey(_pdf), document: _pdf!);

  void _preview() {
    if (_pdf == null) return;
    showDialog<void>(
      context: context,
      useSafeArea: true,
      builder: (dialog) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            title: Text(_pdf!.isImage ? 'Original image' : 'Original PDF'),
            leading: IconButton(
              tooltip: 'Close preview',
              onPressed: () => Navigator.pop(dialog),
              icon: const Icon(Icons.close),
            ),
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text(
                    _pdf!.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 12),
                  Expanded(child: _documentPreview()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _notice(String title, String message) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.auto_awesome_outlined, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              Text(message, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canCamera =
        widget.pickCamera != null ||
        kIsWeb ||
        [
          TargetPlatform.android,
          TargetPlatform.iOS,
        ].contains(defaultTargetPlatform);
    final review = _report != null;
    final analysing = _busy && _activity == 'Processing your document…';
    return RecordPageStyle(
      child: PopScope(
        canPop: !_busy,
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              _receipt != null
                  ? 'Report saved'
                  : analysing
                  ? 'Analysing document'
                  : review
                  ? 'Review Extracted Data'
                  : 'Upload Record',
            ),
          ),
          bottomNavigationBar: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!_loadingPatients &&
                    _patients.isNotEmpty &&
                    _receipt == null)
                  Material(
                    color: theme.colorScheme.surface,
                    child: SafeArea(
                      top: false,
                      bottom:
                          _busy || MediaQuery.viewInsetsOf(context).bottom > 0,
                      child: Center(
                        heightFactor: 1,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 640),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_busy) ...[
                                  const LinearProgressIndicator(),
                                  const SizedBox(height: 8),
                                  Semantics(
                                    liveRegion: true,
                                    child: Text(
                                      _activity,
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                  if (_activity == 'Processing your document…')
                                    const Text(
                                      'Keep this screen open. Processing can take several minutes.',
                                      textAlign: TextAlign.center,
                                    ),
                                  const SizedBox(height: 8),
                                ],
                                if (_duplicate case final duplicate?)
                                  Semantics(
                                    liveRegion: true,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: theme
                                            .colorScheme
                                            .secondaryContainer,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: Row(
                                          children: [
                                            Icon(
                                              Icons.info_outline,
                                              color: theme
                                                  .colorScheme
                                                  .onSecondaryContainer,
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                duplicate.message,
                                                style: TextStyle(
                                                  color: theme
                                                      .colorScheme
                                                      .onSecondaryContainer,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  )
                                else if (!review) ...[
                                  FilledButton(
                                    onPressed:
                                        _busy ||
                                            _patient == null ||
                                            _pdf == null
                                        ? null
                                        : _extract,
                                    child: Text(
                                      _extractFailed
                                          ? 'Retry extraction'
                                          : 'Upload & Continue',
                                    ),
                                  ),
                                ] else ...[
                                  FilledButton(
                                    onPressed:
                                        _busy || !_reviewed || _saveUncertain
                                        ? null
                                        : () => _save(),
                                    child: const Text('Confirm & Save Record'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (!_busy && MediaQuery.viewInsetsOf(context).bottom == 0)
                  const AppBottomNavigation(selectedIndex: 1, isSubpage: true),
              ],
            ),
          ),
          body: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        LabUploadSteps(
                          current: _receipt != null
                              ? 3
                              : analysing
                              ? 1
                              : review
                              ? 2
                              : 0,
                        ),
                        if (_error != null) ...[
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              _error!,
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                          ),
                          if (_extractFailed) ...[
                            const SizedBox(height: 8),
                            const Text(
                              'Your document is still selected. Retry extraction or choose another file.',
                            ),
                          ],
                          const SizedBox(height: 16),
                        ],
                        if (_receipt != null) ...[
                          const Icon(Icons.check_circle_outline, size: 56),
                          const SizedBox(height: 16),
                          Text(
                            'Report saved successfully',
                            style: theme.textTheme.headlineSmall,
                          ),
                          _section(_receipt!.reportName, [
                            Text('Patient: ${_patient!.name}'),
                            Text('Results saved: ${_receipt!.resultsSaved}'),
                            const SizedBox(height: 8),
                            const Text('Record ID'),
                            SelectableText(_receipt!.id),
                          ]),
                          FilledButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('Back to Records'),
                          ),
                          TextButton(
                            onPressed: () => setState(() {
                              _receipt = null;
                              _reviewed = false;
                              _saveUncertain = false;
                              _error = null;
                            }),
                            child: const Text('Upload another report'),
                          ),
                        ] else if (_loadingPatients) ...[
                          const Center(child: CircularProgressIndicator()),
                          const SizedBox(height: 16),
                          const Text(
                            'Loading your patient profiles…',
                            textAlign: TextAlign.center,
                          ),
                        ] else if (_patients.isEmpty) ...[
                          const Text('No patient profiles available.'),
                          const SizedBox(height: 8),
                          const Text(
                            'A patient profile from your account is required before uploading a report.',
                          ),
                          OutlinedButton(
                            onPressed: () => _loadPatients(forceRefresh: true),
                            child: const Text('Reload profiles'),
                          ),
                        ] else if (analysing) ...[
                          Text(
                            _pdf!.isImage
                                ? 'Analysing your image'
                                : 'Analysing your PDF',
                            style: theme.textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _pdf!.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            height: MediaQuery.sizeOf(context).height * .42,
                            child: LabDocumentScan(preview: _documentPreview()),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Reading your report. Scans and complex layouts may take longer. Nothing is saved until you confirm.',
                          ),
                        ] else if (!review) ...[
                          Text(
                            'Add a health document',
                            style: theme.textTheme.titleLarge,
                          ),
                          Text(
                            'Upload a medical document to keep your family’s health history organized.',
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surface,
                              border: Border.all(
                                color: theme.colorScheme.primary.withValues(
                                  alpha: .35,
                                ),
                              ),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  _pdf == null
                                      ? Icons.cloud_upload_outlined
                                      : _pdf!.isImage
                                      ? Icons.image_outlined
                                      : Icons.picture_as_pdf_outlined,
                                  size: 36,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  _pdf?.name ?? 'Choose your document',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _pdf == null
                                      ? 'PDF, JPG, JPEG or PNG · Maximum 10 MB'
                                      : '${_pdf!.fileType} · ${(_pdf!.bytes.length / 1024).toStringAsFixed(0)} KB',
                                  style: theme.textTheme.bodySmall,
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    if (canCamera) ...[
                                      Expanded(
                                        child: FilledButton(
                                          style: FilledButton.styleFrom(
                                            textStyle: const TextStyle(
                                              fontFamily: 'Roboto',
                                              fontSize: 12,
                                            ),
                                          ),
                                          onPressed: _busy
                                              ? null
                                              : () => _choosePdf(camera: true),
                                          child: const Text('Scan with Camera'),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                    ],
                                    Expanded(
                                      child: FilledButton(
                                        style: FilledButton.styleFrom(
                                          textStyle: const TextStyle(
                                            fontFamily: 'Roboto',
                                            fontSize: 12,
                                          ),
                                        ),
                                        onPressed: _busy
                                            ? null
                                            : () => _choosePdf(),
                                        child: const Text('Browse Files'),
                                      ),
                                    ),
                                  ],
                                ),
                                if (_pdf != null)
                                  Wrap(
                                    spacing: 12,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      TextButton(
                                        onPressed: _busy ? null : _preview,
                                        child: Text(
                                          _pdf!.isImage
                                              ? 'Preview image'
                                              : 'Preview PDF',
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => setState(
                                                () => _replaceDocument(null),
                                              ),
                                        child: const Text('Remove document'),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          Text(
                            'Who does this record belong to?',
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String>(
                            initialValue: _patient?.id,
                            isExpanded: true,
                            hint: const Text('Select patient'),
                            items: [
                              for (final patient in _patients)
                                DropdownMenuItem(
                                  value: patient.id,
                                  child: Text(
                                    patient.label,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: _busy
                                ? null
                                : (id) => setState(() {
                                    if (id == _patient?.id) return;
                                    _patient = _patients.firstWhere(
                                      (p) => p.id == id,
                                    );
                                    _duplicate = null;
                                  }),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Record category',
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 8),
                          const InputDecorator(
                            decoration: InputDecoration(isDense: true),
                            child: Text('Lab Reports'),
                          ),
                          const SizedBox(height: 16),
                          _notice(
                            'Report extraction',
                            'We’ll extract information from your document for your review before saving.',
                          ),
                        ] else ...[
                          _notice(
                            'Report ready for review',
                            'Check every value against the original document. Tap a field or test to correct it before saving.',
                          ),
                          SegmentedButton<bool>(
                            segments: const [
                              ButtonSegment(
                                value: false,
                                label: Text('Extracted Results'),
                              ),
                              ButtonSegment(
                                value: true,
                                label: Text('Original Document'),
                              ),
                            ],
                            selected: {_originalTab},
                            showSelectedIcon: false,
                            onSelectionChanged: _busy
                                ? null
                                : (selection) => setState(
                                    () => _originalTab = selection.first,
                                  ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _pdf!.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: 12),
                          if (_originalTab) ...[
                            const SizedBox(height: 8),
                            SizedBox(
                              height: MediaQuery.sizeOf(context).height * .5,
                              child: _documentPreview(),
                            ),
                            TextButton.icon(
                              onPressed: _preview,
                              icon: const Icon(Icons.fullscreen),
                              label: const Text('Open full screen'),
                            ),
                          ] else ...[
                            _section('Extracted information', [
                              Align(
                                alignment: Alignment.centerRight,
                                child: Chip(
                                  label: const Text('Review required'),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                              _metadataRow('Patient name', _patient!.name),
                              _editableMetadataRow(
                                'Report name',
                                'report_name',
                              ),
                              _editableMetadataRow(
                                'Report date',
                                'report_date',
                                date: true,
                              ),
                              _editableMetadataRow(
                                'Hospital',
                                'laboratory_name',
                              ),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  'Document type',
                                  style: theme.textTheme.bodySmall,
                                ),
                                subtitle: Text(
                                  '${_report!.data['report_type']}',
                                ),
                                trailing: const Icon(Icons.edit_outlined),
                                onTap: _busy ? null : _editReportType,
                              ),
                              _editableMetadataRow('Specimen', 'specimen'),
                            ]),
                            _section('Extracted test results', [
                              Text(
                                'Review against the original document',
                                style: theme.textTheme.bodySmall,
                              ),
                              const SizedBox(height: 10),
                              for (
                                var index = 0;
                                index < _report!.parameters.length;
                                index++
                              )
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Material(
                                    color: theme
                                        .colorScheme
                                        .surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(10),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: _busy
                                          ? null
                                          : () => _editResult(index),
                                      child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    '${_report!.parameters[index]['test_name']}',
                                                    style: theme
                                                        .textTheme
                                                        .titleSmall,
                                                  ),
                                                ),
                                                const Icon(
                                                  Icons.edit_outlined,
                                                  size: 20,
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              '${_report!.parameters[index]['value_numeric'] ?? _report!.parameters[index]['value_text'] ?? '—'} ${_report!.parameters[index]['unit'] ?? ''}',
                                              style: theme.textTheme.bodyLarge,
                                            ),
                                            Text(
                                              _report!.parameters[index]['standardization_status'] ==
                                                          'matched' &&
                                                      _report!.parameters[index]['standard_test_name']
                                                          is String
                                                  ? 'Matched test: ${_report!.parameters[index]['standard_test_name']}'
                                                  : 'No confirmed catalog match.',
                                              style: theme.textTheme.bodySmall,
                                            ),
                                            if (_report!
                                                    .parameters[index]['reference_ranges']
                                                is List)
                                              for (final range
                                                  in _report!
                                                          .parameters[index]['reference_ranges']
                                                      as List)
                                                if (range is Map &&
                                                    range['text'] != null)
                                                  Text(
                                                    'Reference: ${range['text']}',
                                                    style: theme
                                                        .textTheme
                                                        .bodySmall,
                                                  ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              if (_report!.parameters.isEmpty)
                                const Text('No test results were extracted.'),
                              const SizedBox(height: 8),
                              Text(
                                'Tap a test to correct its values. Check every change against the original document.',
                                style: theme.textTheme.bodySmall,
                              ),
                            ]),
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'I checked the extraction and my corrections against the original document.',
                              ),
                              subtitle: const Text(
                                'The reviewed values shown above will be saved.',
                              ),
                              value: _reviewed,
                              onChanged: _busy || _saveUncertain
                                  ? null
                                  : (v) =>
                                        setState(() => _reviewed = v ?? false),
                            ),
                          ],
                          TextButton(
                            onPressed: _busy || _saveUncertain
                                ? null
                                : () => setState(() {
                                    _report = null;
                                    _reviewed = false;
                                    _error = null;
                                  }),
                            child: const Text('Back to document selection'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
