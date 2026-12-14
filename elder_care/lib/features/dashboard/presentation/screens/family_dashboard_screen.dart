import 'package:flutter/material.dart';

import '../../../../app/theme/dashboard_colors.dart';
import '../../../../core/constants/app_dimensions.dart';
import '../../../../core/constants/app_spacing.dart';
import '../../../../core/responsive/responsive_layout.dart';
import '../../../../shared/widgets/app_bottom_navigation.dart';
import '../../domain/entities/dashboard_data.dart';
import '../../domain/repositories/dashboard_repository.dart';

class FamilyDashboardScreen extends StatefulWidget {
  final DashboardRepository repository;
  final bool showDemoNotice;

  const FamilyDashboardScreen({
    super.key,
    required this.repository,
    this.showDemoNotice = false,
  });

  @override
  State<FamilyDashboardScreen> createState() => _FamilyDashboardScreenState();
}

class _FamilyDashboardScreenState extends State<FamilyDashboardScreen> {
  late Future<DashboardData> _dashboardFuture;

  @override
  void initState() {
    super.initState();
    _dashboardFuture = widget.repository.fetchDashboard();
  }

  void _retry() {
    setState(() {
      _dashboardFuture = widget.repository.fetchDashboard();
    });
  }

  void _showPending(String feature) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('$feature screen will be added later.')),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: FutureBuilder<DashboardData>(
          future: _dashboardFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(
                child: CircularProgressIndicator(
                  semanticsLabel: 'Loading family dashboard',
                ),
              );
            }

            if (snapshot.hasError) {
              return _messageState('Unable to load the dashboard.');
            }

            final data = snapshot.data;

            if (data == null || data.isEmpty) {
              return _messageState('No dashboard information available.');
            }

            return SingleChildScrollView(
              padding: EdgeInsets.all(ResponsiveLayout.screenPadding(context)),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppDimensions.contentMaxWidth,
                  ),
                  child: _buildContent(data),
                ),
              ),
            );
          },
        ),
      ),
      bottomNavigationBar: const AppBottomNavigation(selectedIndex: 0),
    );
  }

  Widget _messageState(String message) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.lg),
            TextButton(onPressed: _retry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(DashboardData data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Good morning, ${data.userName}',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Your family’s care, in one place.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            IconButton(
              tooltip: 'Open profile',
              onPressed: () => AppBottomNavigation.selectTab(context, 3),
              icon: CircleAvatar(
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
                child: Text(data.initials),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        if (widget.showDemoNotice) ...[
          Text(
            'Health readings and care reminders are sample data.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        Text('YOUR FAMILY', style: theme.textTheme.labelMedium),
        const SizedBox(height: AppSpacing.sm),
        Card(
          margin: EdgeInsets.zero,
          color: colors.primary,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _showPending('Family profile'),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: colors.onPrimary.withValues(alpha: 0.18),
                    foregroundColor: colors.onPrimary,
                    child: Text(
                      data.familyProfile.isEmpty
                          ? '?'
                          : data.familyProfile[0].toUpperCase(),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          data.familyProfile,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.onPrimary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Health profile',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onPrimary,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          'View profile →',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _sectionHeader('Health overview', 'Health overview'),
        const SizedBox(height: AppSpacing.sm),
        _vitals(data.vitals),
        const SizedBox(height: AppSpacing.lg),
        _trendCard(data.heartRateTrend),
        const SizedBox(height: AppSpacing.lg),
        _sectionHeader('Today’s care', 'Care'),
        const SizedBox(height: AppSpacing.sm),
        _careCard(data.careTasks),
        const SizedBox(height: AppSpacing.lg),
        Text(
          'Sample data only · No live device is connected.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _sectionHeader(String title, String feature) {
    return Row(
      children: [
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleSmall),
        ),
        TextButton(
          onPressed: () => _showPending(feature),
          child: const Text('View all →'),
        ),
      ],
    );
  }

  Widget _vitals(List<VitalReading> readings) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;

        final columns = constraints.maxWidth >= 700
            ? 4
            : constraints.maxWidth < 280 || scale >= 1.5
            ? 1
            : 2;

        final width =
            (constraints.maxWidth - AppSpacing.md * (columns - 1)) / columns;

        return Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.md,
          children: [
            for (final reading in readings)
              SizedBox(width: width, child: _vitalCard(reading)),
          ],
        );
      },
    );
  }

  Widget _vitalCard(VitalReading reading) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final icon = switch (reading.kind) {
      VitalKind.heartRate => Icons.monitor_heart_outlined,
      VitalKind.bloodPressure => Icons.bloodtype_outlined,
      VitalKind.temperature => Icons.thermostat_outlined,
      VitalKind.oxygen => Icons.air,
    };

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(icon, color: colors.primary),
                Text(
                  'SAMPLE',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Wrap(
              spacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                Text(reading.value, style: theme.textTheme.headlineSmall),
                Text(reading.unit, style: theme.textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(reading.label, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  Widget _trendCard(List<TrendReading> readings) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Health trends',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                Text('7 days', style: theme.textTheme.labelSmall),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                const Expanded(child: Text('Heart rate')),
                if (readings.isNotEmpty)
                  Text(
                    '${readings.last.bpm} bpm',
                    style: theme.textTheme.labelLarge,
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            if (readings.isEmpty)
              const Text('No sample trend available.')
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var index = 0; index < readings.length; index++)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: index == readings.length - 1
                              ? 0
                              : AppSpacing.xs,
                        ),
                        child: Semantics(
                          label:
                              'Sample day ${index + 1}, '
                              '${readings[index].bpm} beats per minute',
                          child: ExcludeSemantics(
                            child: Column(
                              children: [
                                SizedBox(
                                  height: AppSpacing.huge + AppSpacing.xxxl,
                                  child: Align(
                                    alignment: Alignment.bottomCenter,
                                    child: FractionallySizedBox(
                                      widthFactor: 1,
                                      heightFactor: (readings[index].bpm / 100)
                                          .clamp(0.0, 1.0),
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: index == readings.length - 1
                                              ? colors.primary
                                              : dark
                                              ? DashboardColors.darkTrend
                                              : DashboardColors.lightTrend,
                                          borderRadius: BorderRadius.circular(
                                            AppDimensions.radiusSmall,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                Text(
                                  readings[index].day,
                                  style: theme.textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _careCard(List<CareTask> tasks) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          children: [
            if (tasks.isEmpty) const Text('No care tasks available.'),
            for (var index = 0; index < tasks.length; index++) ...[
              if (index > 0)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
                  child: Divider(),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    backgroundColor: colors.secondary,
                    foregroundColor: colors.onSecondary,
                    child: Icon(
                      tasks[index].isMedication
                          ? Icons.medication_outlined
                          : Icons.calendar_month_outlined,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tasks[index].title,
                          style: theme.textTheme.titleSmall,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          tasks[index].description,
                          style: theme.textTheme.bodySmall,
                        ),
                        Text(
                          tasks[index].time,
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: AppSpacing.xs,
                          ),
                          decoration: BoxDecoration(
                            color: tasks[index].isMedication
                                ? dark
                                      ? DashboardColors.darkTakenBackground
                                      : DashboardColors.lightTakenBackground
                                : dark
                                ? DashboardColors.darkUpcomingBackground
                                : DashboardColors.lightUpcomingBackground,
                            borderRadius: BorderRadius.circular(
                              AppDimensions.radiusSmall,
                            ),
                          ),
                          child: Text(
                            tasks[index].status,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: tasks[index].isMedication
                                  ? dark
                                        ? DashboardColors.darkTakenText
                                        : DashboardColors.lightTakenText
                                  : dark
                                  ? DashboardColors.darkUpcomingText
                                  : DashboardColors.lightUpcomingText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
