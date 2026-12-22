import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../core/constants/app_dimensions.dart';
import '../../../../core/constants/app_spacing.dart';
import '../../../../core/responsive/responsive_layout.dart';
import '../../../../shared/widgets/app_bottom_navigation.dart';
import '../../../../shared/widgets/app_button.dart';
import '../../../../shared/widgets/app_text_field.dart';
import '../../domain/entities/health_record.dart';
import '../../domain/repositories/records_repository.dart';
import '../../../../app/routes/app_routes.dart';

enum RecordOrder {
  all('All'),
  recent('Recent'),
  oldest('Oldest');

  final String label;

  const RecordOrder(this.label);
}

class HealthRecordsScreen extends StatefulWidget {
  final RecordsRepository repository;

  const HealthRecordsScreen({super.key, required this.repository});

  @override
  State<HealthRecordsScreen> createState() => _HealthRecordsScreenState();
}

class _HealthRecordsScreenState extends State<HealthRecordsScreen> {
  late Future<List<HealthRecord>> _recordsFuture;

  FamilyMember _selectedMember = FamilyMember.father;
  RecordCategory? _selectedCategory;
  RecordOrder _order = RecordOrder.all;

  String _query = '';

  @override
  void initState() {
    super.initState();
    _recordsFuture = widget.repository.fetchRecords();
  }

  void _retry() {
    setState(() {
      _recordsFuture = widget.repository.fetchRecords();
    });
  }

  List<HealthRecord> _filteredRecords(List<HealthRecord> records) {
    final query = _query.trim().toLowerCase();

    final result = records.where((record) {
      if (record.familyMember != _selectedMember) {
        return false;
      }

      if (_selectedCategory != null && record.category != _selectedCategory) {
        return false;
      }

      if (query.isEmpty) return true;

      final searchableText = [
        record.title,
        record.hospital,
        record.category.label,
        record.fileType,
      ].join(' ').toLowerCase();

      return searchableText.contains(query);
    }).toList();

    if (_order != RecordOrder.all) {
      result.sort((first, second) {
        final firstDate = first.reportDate;
        final secondDate = second.reportDate;
        if (firstDate == null) return secondDate == null ? 0 : 1;
        if (secondDate == null) return -1;
        return _order == RecordOrder.oldest
            ? firstDate.compareTo(secondDate)
            : secondDate.compareTo(firstDate);
      });
    }

    return result;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: FutureBuilder<List<HealthRecord>>(
          future: _recordsFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Loading health records',
                ),
              );
            }

            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Unable to load health records.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      TextButton(
                        onPressed: _retry,
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                ),
              );
            }

            return _buildContent(snapshot.data ?? []);
          },
        ),
      ),
      bottomNavigationBar: const AppBottomNavigation(selectedIndex: 1),
    );
  }

  Widget _buildContent(List<HealthRecord> records) {
    final theme = Theme.of(context);
    final visibleRecords = _filteredRecords(records);

    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.all(ResponsiveLayout.screenPadding(context)),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppDimensions.contentMaxWidth,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Health overview', style: theme.textTheme.headlineSmall),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Manage your family’s medical documents.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.lg),
              Semantics(
                label: 'Search health records',
                child: AppTextField(
                  hint: 'Search records or hospitals...',
                  prefixIcon: const Icon(Icons.search),
                  textInputAction: TextInputAction.search,
                  onChanged: (value) {
                    setState(() => _query = value);
                  },
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              Text('Family member', style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final member in FamilyMember.values)
                    ChoiceChip(
                      label: Text(member.label),
                      selected: member == _selectedMember,
                      onSelected: (_) {
                        setState(() {
                          _selectedMember = member;
                          _selectedCategory = null;
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Record categories',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() => _selectedCategory = null);
                    },
                    child: const Text('View all →'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              _categoryGrid(records),
              const SizedBox(height: AppSpacing.xl),
              Text('All records', style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final order in RecordOrder.values)
                    ChoiceChip(
                      label: Text(order.label),
                      selected: order == _order,
                      onSelected: (_) {
                        setState(() => _order = order);
                      },
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              if (visibleRecords.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                  child: Text(
                    'No records match the selected member and filters.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                )
              else
                _recordsList(visibleRecords),
              const SizedBox(height: AppSpacing.xl),
              AppButton(
                text: 'Add New Health record',
                onPressed: () async {
                  final saved = await Navigator.of(context).pushNamed(
                    AppRoutes.uploadRecord,
                    arguments: _selectedMember,
                  );
                  if (!mounted) return;
                  if (saved == true) _retry();
                },
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'Demo records only. Document selections are simulated '
                'and saved records remain in memory.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _categoryGrid(List<HealthRecord> records) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;

        final columns = constraints.maxWidth >= 700
            ? 4
            : constraints.maxWidth < 280 || textScale >= 1.5
            ? 1
            : 2;

        final width =
            (constraints.maxWidth - AppSpacing.md * (columns - 1)) / columns;

        return Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.md,
          children: [
            for (final category in RecordCategory.values)
              SizedBox(
                width: width,
                child: Semantics(
                  selected: _selectedCategory == category,
                  child: Card(
                    margin: EdgeInsets.zero,
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        AppDimensions.cardRadius,
                      ),
                      side: BorderSide(
                        color: _selectedCategory == category
                            ? colors.primary
                            : colors.outline,
                      ),
                    ),
                    child: InkWell(
                      onTap: () {
                        setState(() {
                          _selectedCategory = _selectedCategory == category
                              ? null
                              : category;
                        });
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              _categoryIcon(category),
                              color: theme.brightness == Brightness.dark
                                  ? colors.primary
                                  : AppColors.peachAccent,
                              size: 26,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              category.label,
                              style: theme.textTheme.titleSmall,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              _categoryCount(records, category),
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  String _categoryCount(List<HealthRecord> records, RecordCategory category) {
    final count = records.where((record) {
      return record.familyMember == _selectedMember &&
          record.category == category;
    }).length;

    return '$count ${count == 1 ? 'record' : 'records'}';
  }

  IconData _categoryIcon(RecordCategory category) {
    return switch (category) {
      RecordCategory.labReports => Icons.science_outlined,
      RecordCategory.prescriptions => Icons.medication_outlined,
      RecordCategory.scans => Icons.document_scanner_outlined,
      RecordCategory.other => Icons.folder_outlined,
    };
  }

  Widget _recordsList(List<HealthRecord> records) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final localizations = MaterialLocalizations.of(context);

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var index = 0; index < records.length; index++) ...[
            if (index > 0)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: Divider(height: 1),
              ),
            ListTile(
              key: ValueKey('record-${records[index].id}'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              leading: CircleAvatar(
                backgroundColor: colors.secondary,
                foregroundColor: colors.onSecondary,
                child: Icon(_categoryIcon(records[index].category)),
              ),
              title: Text(
                records[index].title,
                style: theme.textTheme.titleSmall,
              ),
              trailing: Icon(Icons.chevron_right, color: colors.primary),
              subtitle: Text(
                '${records[index].hospital}\n'
                '${records[index].reportDate == null ? 'Report date not provided' : localizations.formatMediumDate(records[index].reportDate!)}'
                ' · ${records[index].fileType}',
                style: theme.textTheme.bodySmall,
              ),
              onTap: () async {
                await Navigator.of(context).pushNamed(
                  AppRoutes.recordDetails,
                  arguments: records[index].id,
                );
                if (!mounted) return;
                _retry();
              },
            ),
          ],
        ],
      ),
    );
  }
}
