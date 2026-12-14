import 'package:flutter/material.dart';

import '../../../../core/constants/app_dimensions.dart';
import '../../../../core/constants/app_spacing.dart';
import '../../../../core/responsive/responsive_layout.dart';
import '../../../../shared/widgets/app_bottom_navigation.dart';
import '../../domain/entities/health_record_details.dart';
import '../../domain/entities/record_review.dart';
import '../../domain/repositories/records_repository.dart';
import '../widgets/edit_record_metadata_dialog.dart';

class RecordDetailsScreen extends StatefulWidget {
  final String recordId;
  final RecordsRepository repository;

  const RecordDetailsScreen({
    super.key,
    required this.recordId,
    required this.repository,
  });

  @override
  State<RecordDetailsScreen> createState() => _RecordDetailsScreenState();
}

class _RecordDetailsScreenState extends State<RecordDetailsScreen> {
  late Future<HealthRecordDetails?> _detailsFuture;

  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _detailsFuture = widget.repository.fetchRecordDetails(widget.recordId);
  }

  void _reload() {
    setState(() {
      _detailsFuture = widget.repository.fetchRecordDetails(widget.recordId);
    });
  }

  void _showDocumentInfo(HealthRecordDetails details) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Demo document'),
        content: Text(
          '${details.document.name}\n'
          '${details.document.fileType} · '
          '${details.document.sizeLabel}\n\n'
          'No actual document is attached to this demo. '
          'Viewing and downloading will be connected '
          'when real file handling is implemented.',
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

  Future<void> _edit(HealthRecordDetails details) async {
    if (_busy) return;

    final edit = await showDialog<RecordMetadataEdit>(
      context: context,
      builder: (_) => EditRecordMetadataDialog(details: details),
    );

    if (!mounted || edit == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      await widget.repository.updateRecordMetadata(
        widget.recordId,
        title: edit.title,
        hospital: edit.hospital,
        reportDate: edit.reportDate,
      );

      if (!mounted) return;

      _reload();
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _error = 'Unable to update the record. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _delete(HealthRecordDetails details) async {
    if (_busy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete demo record?'),
        content: Text(
          'Remove "${details.summary.title}" from '
          '${details.summary.familyMember.label}’s demo records?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      await widget.repository.deleteRecord(widget.recordId);

      if (!mounted) return;

      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _error = 'Unable to delete the record. Please try again.';
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: FutureBuilder<HealthRecordDetails?>(
          future: _detailsFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Loading record details',
                ),
              );
            }

            if (snapshot.hasError) {
              return _messageState(
                'Unable to load record details.',
                retry: true,
              );
            }

            final details = snapshot.data;

            if (details == null) {
              return _messageState('Record not found.');
            }

            return _buildContent(details);
          },
        ),
      ),
      bottomNavigationBar: const AppBottomNavigation(
        selectedIndex: 1,
        isSubpage: true,
      ),
    );
  }

  Widget _messageState(String message, {bool retry = false}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            if (retry)
              TextButton(onPressed: _reload, child: const Text('Try again')),
            TextButton(
              onPressed: () => Navigator.maybePop(context),
              child: const Text('Back'),
            ),
          ],
        ),
      ),
    );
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

  Widget _metadata(String label, String value) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(HealthRecordDetails details) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final localizations = MaterialLocalizations.of(context);
    final record = details.summary;

    final status = details.isReviewed
        ? 'Reviewed & saved'
        : details.isSampleRecord
        ? 'Demo record'
        : 'Original document only';

    return SingleChildScrollView(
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
                  onPressed: _busy ? null : () => Navigator.maybePop(context),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Record Details'),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              _section([
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: colors.secondary,
                      foregroundColor: colors.onSecondary,
                      child: const Icon(Icons.description_outlined),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            record.title,
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            '${record.category.label} · '
                            '${record.fileType}',
                            style: theme.textTheme.bodySmall,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text(status, style: theme.textTheme.labelSmall),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                const Divider(),
                _metadata('Patient', details.patientName),
                _metadata('Family member', record.familyMember.label),
                _metadata(
                  'Report date',
                  record.reportDate == null
                      ? 'Not provided'
                      : localizations.formatMediumDate(record.reportDate!),
                ),
                _metadata(
                  'Hospital',
                  record.hospital.isEmpty ? 'Not provided' : record.hospital,
                ),
                _metadata(
                  'Uploaded on',
                  localizations.formatMediumDate(details.uploadedAt),
                ),
              ]),
              const SizedBox(height: AppSpacing.lg),
              _section([
                Text('Original document', style: theme.textTheme.titleSmall),
                const SizedBox(height: AppSpacing.lg),
                const Icon(Icons.description_outlined),
                const SizedBox(height: AppSpacing.sm),
                Text(details.document.name, textAlign: TextAlign.center),
                Text(
                  '${details.document.fileType} · '
                  '${details.document.sizeLabel}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
                TextButton(
                  onPressed: _busy ? null : () => _showDocumentInfo(details),
                  child: const Text('Open document information'),
                ),
              ]),
              const SizedBox(height: AppSpacing.lg),
              _section([
                Text(
                  'Extracted medical data',
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  details.isReviewed
                      ? 'User confirmed · Demo values'
                      : 'Sample values · Not user reviewed',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.lg),
                if (details.results.isEmpty)
                  const Text(
                    'No reviewed test results are available '
                    'for this record.',
                  )
                else
                  _resultsTable(details.results),
              ]),
              if (details.notes.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                _section([
                  Text('Additional notes', style: theme.textTheme.titleSmall),
                  const SizedBox(height: AppSpacing.sm),
                  Text(details.notes),
                ]),
              ],
              const SizedBox(height: AppSpacing.lg),
              _section([
                Text('Record actions', style: theme.textTheme.titleSmall),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  enabled: !_busy,
                  leading: const Icon(Icons.download_outlined),
                  title: const Text('Download original document'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _showDocumentInfo(details),
                ),
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  enabled: !_busy,
                  leading: const Icon(Icons.edit_outlined),
                  title: const Text('Edit record details'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _edit(details),
                ),
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  enabled: !_busy,
                  iconColor: colors.error,
                  textColor: colors.error,
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('Delete record'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _delete(details),
                ),
              ]),
              if (_busy) ...[
                const SizedBox(height: AppSpacing.lg),
                const LinearProgressIndicator(
                  semanticsLabel: 'Updating demo record',
                ),
              ],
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
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Demo records only. Changes remain in memory '
                'until the app restarts. No actual file is attached.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _resultsTable(List<ExtractedTestResult> results) {
    Widget cell(String value) => Padding(
      padding: const EdgeInsets.all(AppSpacing.xs),
      child: Text(value, style: Theme.of(context).textTheme.bodySmall),
    );

    return Table(
      columnWidths: const {
        0: FlexColumnWidth(3),
        1: FlexColumnWidth(2),
        2: FlexColumnWidth(2),
      },
      children: [
        TableRow(children: [cell('Test'), cell('Result'), cell('Unit')]),
        for (final result in results)
          TableRow(
            children: [
              cell(result.name),
              cell(result.value),
              cell(result.unit),
            ],
          ),
      ],
    );
  }
}
