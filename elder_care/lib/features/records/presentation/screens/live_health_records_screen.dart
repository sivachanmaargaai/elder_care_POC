import 'package:flutter/material.dart';
import '../../../../shared/widgets/app_bottom_navigation.dart';
import '../../data/repositories/lab_report_api_repository.dart';
import '../../domain/entities/lab_report.dart';
import 'live_health_insights_screen.dart';
import 'live_lab_report_screen.dart';
import '../widgets/record_page_style.dart';

String recordDate(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';

class LiveHealthRecordsScreen extends StatefulWidget {
  final LabReportApiRepository repository;
  const LiveHealthRecordsScreen({super.key, required this.repository});
  @override
  State<LiveHealthRecordsScreen> createState() =>
      _LiveHealthRecordsScreenState();
}

class _LiveHealthRecordsScreenState extends State<LiveHealthRecordsScreen> {
  final _searchController = TextEditingController();
  List<PatientChoice> _patients = [];
  List<SavedLabRecord> _records = [];
  String? _patientId;
  String? _category;
  String _order = 'All';
  String _search = '';
  String? _error;
  bool _loading = true;
  int _revision = 0;
  bool _loadedOnce = false;
  bool _openingUpload = false;
  Future<void>? _pendingLoad;

  PatientChoice? get _selectedPatient {
    for (final patient in _patients) {
      if (patient.id == _patientId) return patient;
    }
    return null;
  }

  void _openInsights(PatientChoice patient) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LiveHealthInsightsScreen(
          repository: widget.repository,
          patient: patient,
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({bool forceRefresh = false}) {
    final pending = _pendingLoad;
    if (pending != null) return pending;
    late final Future<void> operation;
    operation = _loadData(forceRefresh: forceRefresh).whenComplete(() {
      if (identical(_pendingLoad, operation)) _pendingLoad = null;
    });
    _pendingLoad = operation;
    return operation;
  }

  Future<void> _loadData({required bool forceRefresh}) async {
    final revision = ++_revision;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<Object>([
        widget.repository.fetchPatients(forceRefresh: forceRefresh),
        widget.repository.fetchRecords(),
      ], eagerError: true);
      final patients = results[0] as List<PatientChoice>;
      final records = results[1] as List<SavedLabRecord>;
      if (!mounted || revision != _revision) return;
      setState(() {
        _patients = patients;
        _records = records;
        _loadedOnce = true;
        if (!patients.any((p) => p.id == _patientId)) {
          _patientId = patients.firstOrNull?.id;
        }
      });
    } catch (error) {
      if (mounted && revision == _revision) {
        setState(() => _error = labErrorMessage(error));
      }
    } finally {
      if (mounted && revision == _revision) setState(() => _loading = false);
    }
  }

  Future<void> _upload() async {
    if (_openingUpload) return;
    final revision = widget.repository.recordsRevision;
    setState(() => _openingUpload = true);
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LiveLabReportScreen(
            repository: widget.repository,
            initialPatientId: _patientId,
          ),
        ),
      );
      if (mounted && revision != widget.repository.recordsRevision) {
        // A refresh started before the save may contain an older snapshot.
        // Let it finish, then read the saved state rather than reusing it.
        await _pendingLoad;
        if (mounted) await _load();
      }
    } finally {
      if (mounted) setState(() => _openingUpload = false);
    }
  }

  void _showRecord(SavedLabRecord record) {
    final tests = widget.repository.fetchReportTests(record.id);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .8,
        maxChildSize: .95,
        builder: (_, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Record details',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Text(
              record.title,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 12),
            Text('Patient: ${record.patientName}'),
            if (record.notes?.isNotEmpty == true)
              Text('Notes: ${record.notes}'),
            Text(
              'Hospital: ${record.hospital.isEmpty ? 'Not provided' : record.hospital}',
            ),
            Text(
              'Report date: ${record.reportDate == null ? 'Not provided' : recordDate(record.reportDate!)}',
            ),
            Text('Uploaded: ${recordDate(record.createdAt.toLocal())}'),
            const SizedBox(height: 16),
            Card(
              child: ListTile(
                leading: Icon(
                  record.mimeType == 'application/pdf'
                      ? Icons.picture_as_pdf_outlined
                      : Icons.image_outlined,
                ),
                title: Text(record.filename),
                subtitle: const Text('Original document saved'),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Confirmed medical data',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: tests,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Text(labErrorMessage(snapshot.error!));
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final results = snapshot.data!;
                if (results.isEmpty) {
                  return const Text(
                    'Original document only; no extracted results saved.',
                  );
                }
                return Column(
                  children: [
                    for (final result in results)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(result['test_name'] as String),
                        subtitle: Text(
                          [
                            result['value_numeric'],
                            result['value_text'],
                            result['unit'],
                          ].where((v) => v != null).join(' · '),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _recordCard(SavedLabRecord record) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Icon(
              record.mimeType == 'application/pdf'
                  ? Icons.description_outlined
                  : Icons.image_outlined,
              size: 20,
            ),
          ),
        ),
        title: Text(record.title, style: theme.textTheme.titleSmall),
        subtitle: Text(
          '${record.hospital}\n${record.reportDate == null ? 'Uploaded ${recordDate(record.createdAt.toLocal())}' : recordDate(record.reportDate!)} · ${record.mimeType == 'application/pdf' ? 'PDF' : 'Image'}',
        ),
        onTap: () => _showRecord(record),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final memberRecords = _records
        .where((r) => _patientId == null || r.patientId == _patientId)
        .toList();
    final query = _search.toLowerCase().trim();
    final filtered =
        memberRecords.where((r) {
          if (_category != null && _category != 'Lab Reports') return false;
          final text = '${r.title} ${r.hospital} ${r.patientName}'
              .toLowerCase();
          return text.contains(query);
        }).toList()..sort(
          (a, b) => _order == 'Oldest'
              ? a.createdAt.compareTo(b.createdAt)
              : b.createdAt.compareTo(a.createdAt),
        );
    return RecordPageStyle(
      child: Scaffold(
        bottomNavigationBar: const AppBottomNavigation(selectedIndex: 1),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: RefreshIndicator(
                onRefresh: () => _load(forceRefresh: true),
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(20),
                  itemCount: filtered.length + 2,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Health overview',
                            style: theme.textTheme.titleLarge,
                          ),
                          const Text('Manage your family’s medical documents'),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _searchController,
                            decoration: const InputDecoration(
                              hintText: 'Search records, hospitals, patients…',
                              prefixIcon: Icon(Icons.search),
                              isDense: true,
                            ),
                            onChanged: (v) => setState(() => _search = v),
                          ),
                          const SizedBox(height: 20),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              Text(
                                'Family member',
                                style: theme.textTheme.titleSmall,
                              ),
                              if (_selectedPatient != null)
                                FilledButton.tonalIcon(
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 34),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                  ),
                                  onPressed: () =>
                                      _openInsights(_selectedPatient!),
                                  icon: const Icon(
                                    Icons.auto_graph_outlined,
                                    size: 16,
                                  ),
                                  label: const Text('View Health Summary'),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final patient in _patients)
                                ChoiceChip(
                                  label: Text(patient.name),
                                  tooltip: patient.label,
                                  selected: _patientId == patient.id,
                                  onSelected: (_) =>
                                      setState(() => _patientId = patient.id),
                                ),
                            ],
                          ),
                          if (_loading && _loadedOnce)
                            const LinearProgressIndicator(),
                          if (_loading && !_loadedOnce)
                            const Padding(
                              padding: EdgeInsets.all(20),
                              child: Center(child: CircularProgressIndicator()),
                            ),
                          if (_error != null) ...[
                            if (_loadedOnce)
                              const Text(
                                'Unable to refresh. Showing previously loaded records.',
                              ),
                            Text(
                              _error!,
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                            TextButton(
                              onPressed: _loading
                                  ? null
                                  : () => _load(forceRefresh: true),
                              child: const Text('Retry loading records'),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Record categories',
                                  style: theme.textTheme.titleSmall,
                                ),
                              ),
                              TextButton(
                                onPressed: () =>
                                    setState(() => _category = null),
                                child: const Text('View all'),
                              ),
                            ],
                          ),
                          LayoutBuilder(
                            builder: (context, constraints) => Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                for (final category in [
                                  'Lab Reports',
                                  'Prescriptions',
                                  'Scans & X-rays',
                                  'Other Records',
                                ])
                                  SizedBox(
                                    width: (constraints.maxWidth - 12) / 2,
                                    child: Card(
                                      margin: EdgeInsets.zero,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        side: BorderSide(
                                          color: _category == category
                                              ? theme.colorScheme.primary
                                              : Colors.transparent,
                                        ),
                                      ),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(10),
                                        onTap: () => setState(
                                          () =>
                                              _category = _category == category
                                              ? null
                                              : category,
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.all(14),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Icon(
                                                category == 'Lab Reports'
                                                    ? Icons.science_outlined
                                                    : category ==
                                                          'Prescriptions'
                                                    ? Icons.medication_outlined
                                                    : category ==
                                                          'Scans & X-rays'
                                                    ? Icons
                                                          .document_scanner_outlined
                                                    : Icons.folder_outlined,
                                                size: 22,
                                              ),
                                              const SizedBox(height: 8),
                                              Text(
                                                category,
                                                style:
                                                    theme.textTheme.bodyMedium,
                                              ),
                                              Text(
                                                _loading && !_loadedOnce
                                                    ? 'Loading…'
                                                    : '${category == 'Lab Reports' ? memberRecords.length : 0} ${category == 'Lab Reports' && memberRecords.length == 1 ? 'record' : 'records'}',
                                                style:
                                                    theme.textTheme.bodySmall,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 24),
                          Text(
                            'All records',
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final order in ['All', 'Recent', 'Oldest'])
                                ChoiceChip(
                                  label: Text(order),
                                  selected: _order == order,
                                  onSelected: (_) =>
                                      setState(() => _order = order),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (!_loading && _error == null && filtered.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 24),
                              child: Text(
                                'No records found. Add a laboratory report to get started.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                        ],
                      );
                    }
                    if (index == filtered.length + 1) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_records.length == 100)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text('Showing the latest 100 reports.'),
                            ),
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed:
                                _openingUpload || (_loading && !_loadedOnce)
                                ? null
                                : _upload,
                            child: const Text('Add New Health record'),
                          ),
                        ],
                      );
                    }
                    return _recordCard(filtered[index - 1]);
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
