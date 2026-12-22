import 'package:flutter/material.dart';

import '../../../../app/theme/dashboard_colors.dart';
import '../../../../core/constants/app_dimensions.dart';
import '../../../../core/constants/app_spacing.dart';
import '../../../../core/responsive/responsive_layout.dart';
import '../../../../shared/widgets/app_bottom_navigation.dart';
import '../../../records/data/repositories/lab_report_api_repository.dart';
import '../../../records/presentation/screens/report_assistant_screen.dart';
import '../../domain/entities/dashboard_data.dart';
import '../../domain/repositories/dashboard_repository.dart';

class FamilyDashboardScreen extends StatefulWidget {
  final DashboardRepository repository;
  final LabReportApiRepository? labReportsRepository;
  final bool showDemoNotice;

  const FamilyDashboardScreen({
    super.key,
    required this.repository,
    this.labReportsRepository,
    this.showDemoNotice = false,
  });

  @override
  State<FamilyDashboardScreen> createState() => _FamilyDashboardScreenState();
}

class _FamilyDashboardScreenState extends State<FamilyDashboardScreen> {
  bool _openingAssistant = false;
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

  Future<void> _openReportAssistant() async {
    final labRepo = widget.labReportsRepository;
    if (labRepo == null || _openingAssistant) return;
    setState(() => _openingAssistant = true);
    try {
      final patients = await labRepo.fetchPatients();
      if (!mounted) return;
      if (patients.isEmpty) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text(
                'Add a family member and upload a lab report first.',
              ),
            ),
          );
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ReportAssistantScreen(
            repository: labRepo,
            initialPatient: patients.first,
            patients: patients,
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(labErrorMessage(error))));
    } finally {
      if (mounted) {
        setState(() => _openingAssistant = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasAssistant = widget.labReportsRepository != null;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      floatingActionButtonLocation: keyboardOpen
          ? null
          : FloatingActionButtonLocation.centerDocked,
      floatingActionButton: keyboardOpen
          ? null
          : ReportAssistantDockButton(
              onPressed: hasAssistant
                  ? _openReportAssistant
                  : () {
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Sign in with the live backend to use AI Report Assistant.',
                            ),
                          ),
                        );
                    },
            ),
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
    final dark = theme.brightness == Brightness.dark;
    final peachBg = dark
        ? DashboardColors.darkPeachBackground
        : DashboardColors.lightPeachBackground;
    final peachIcon = dark
        ? DashboardColors.darkPeachIcon
        : DashboardColors.lightPeachIcon;
    final timeAccent = dark ? colors.primary : DashboardColors.lightPeachIcon;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header Row
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Good morning, ${data.userName}',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Your family’s care, in one place.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Tooltip(
              message: 'Open profile',
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => AppBottomNavigation.selectTab(context, 3),
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: dark ? colors.primary : colors.secondary,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    data.initials,
                    style: TextStyle(
                      color: dark ? colors.onPrimary : colors.onSurface,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (widget.showDemoNotice) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: colors.secondary,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: colors.onSurface,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Health readings and care reminders are sample data.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        // Care Profiles Card
        _surfaceCard(
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => AppBottomNavigation.selectTab(context, 3),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Row(
                children: [
                  Container(
                    width: 60,
                    height: 54,
                    decoration: BoxDecoration(
                      color: peachBg,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      Icons.groups_outlined,
                      size: 30,
                      color: peachIcon,
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 44,
                    margin: const EdgeInsets.symmetric(horizontal: 14),
                    color: colors.outlineVariant,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          data.familyProfile,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'View profiles →',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: dark ? colors.primary : colors.onSurface,
                            fontWeight: FontWeight.w600,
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
        // Health Overview Section Header
        Row(
          children: [
            Expanded(
              child: Text(
                'Health overview',
                style: theme.textTheme.titleLarge?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
            ),
            _samplePill('Sample data'),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        _vitals(data.vitals, peachBg: peachBg, peachIcon: peachIcon),
        const SizedBox(height: AppSpacing.lg),
        _trendCard(
          data.heartRateTrend,
          peachBg: peachBg,
          peachIcon: peachIcon,
        ),
        const SizedBox(height: AppSpacing.lg),
        _careCard(
          data.careTasks,
          peachBg: peachBg,
          peachIcon: peachIcon,
          timeAccent: timeAccent,
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(
          'Sample data only · No live device is connected.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.xxl),
      ],
    );
  }

  Widget _surfaceCard({required Widget child, EdgeInsetsGeometry? padding}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: dark
              ? colors.outlineVariant
              : colors.outlineVariant.withValues(alpha: 0.75),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.22 : 0.035),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  Widget _samplePill(String label) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: colors.secondary,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: colors.onSurface,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _vitals(
    List<VitalReading> readings, {
    required Color peachBg,
    required Color peachIcon,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;

        final columns = constraints.maxWidth >= 700
            ? 4
            : constraints.maxWidth < 300 || scale >= 1.5
            ? 1
            : 2;

        final width =
            (constraints.maxWidth - AppSpacing.md * (columns - 1)) / columns;

        return Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.md,
          children: [
            for (final reading in readings)
              SizedBox(
                width: width,
                child: _vitalCard(
                  reading,
                  peachBg: peachBg,
                  peachIcon: peachIcon,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _vitalCard(
    VitalReading reading, {
    required Color peachBg,
    required Color peachIcon,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final icon = switch (reading.kind) {
      VitalKind.heartRate => Icons.monitor_heart_outlined,
      VitalKind.bloodPressure => Icons.bloodtype_outlined,
      VitalKind.temperature => Icons.thermostat_outlined,
      VitalKind.oxygen => Icons.air_rounded,
    };

    return _surfaceCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: peachBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: peachIcon, size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      reading.label,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    _samplePill('Sample'),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    Text(
                      reading.value,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      reading.unit,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _trendCard(
    List<TrendReading> readings, {
    required Color peachBg,
    required Color peachIcon,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final maxBpm = readings.isEmpty
        ? 100
        : readings.map((r) => r.bpm).reduce((a, b) => a > b ? a : b);

    return _surfaceCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Health trends',
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              _samplePill('Sample data'),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: peachBg,
                ),
                child: Icon(
                  Icons.monitor_heart_outlined,
                  size: 16,
                  color: peachIcon,
                ),
              ),
              Text(
                'Heart rate',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Container(width: 1, height: 18, color: colors.outlineVariant),
              _samplePill('7 days'),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: colors.secondary.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: colors.primary.withValues(alpha: 0.25),
                  ),
                ),
                child: Text(
                  'Trend & readings are sample data',
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          if (readings.isEmpty)
            const Text('No sample trend available.')
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                final stack = constraints.maxWidth < 300 || scale >= 1.5;

                final latestLabel = Text(
                  '${readings.last.bpm} bpm',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w800,
                  ),
                );

                final bars = Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var index = 0; index < readings.length; index++)
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                            right: index == readings.length - 1 ? 0 : 8,
                          ),
                          child: Semantics(
                            label:
                                'Sample day ${index + 1}, '
                                '${readings[index].bpm} beats per minute',
                            child: ExcludeSemantics(
                              child: Column(
                                children: [
                                  SizedBox(
                                    height: 68,
                                    child: Align(
                                      alignment: Alignment.bottomCenter,
                                      child: FractionallySizedBox(
                                        widthFactor: 1,
                                        heightFactor: (readings[index].bpm /
                                                (maxBpm == 0 ? 100 : maxBpm))
                                            .clamp(0.28, 1.0),
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: readings[index].bpm >=
                                                    maxBpm * 0.92
                                                ? (dark
                                                      ? DashboardColors
                                                            .darkTrendPeak
                                                      : DashboardColors
                                                            .lightTrendPeak)
                                                : (dark
                                                      ? DashboardColors
                                                            .darkTrend
                                                      : DashboardColors
                                                            .lightTrend),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    readings[index].day,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: colors.onSurface,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );

                if (stack) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      latestLabel,
                      const SizedBox(height: AppSpacing.md),
                      bars,
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 18, right: 16),
                      child: latestLabel,
                    ),
                    Expanded(child: bars),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _careCard(
    List<CareTask> tasks, {
    required Color peachBg,
    required Color peachIcon,
    required Color timeAccent,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;

    return _surfaceCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Today’s care',
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              _samplePill('Sample data'),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          if (tasks.isEmpty)
            const Text('No care tasks available.')
          else
            for (var index = 0; index < tasks.length; index++) ...[
              if (index > 0) const SizedBox(height: 10),
              Material(
                color: dark
                    ? colors.surfaceContainerHighest
                    : colors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: colors.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _showPending(
                    '${tasks[index].title} (${tasks[index].status})',
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: peachBg,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            tasks[index].isMedication
                                ? Icons.medication_outlined
                                : Icons.calendar_today_outlined,
                            color: peachIcon,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tasks[index].title,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: colors.onSurface,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                tasks[index].time,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: timeAccent,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: colors.onSurface,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
        ],
      ),
    );
  }
}
