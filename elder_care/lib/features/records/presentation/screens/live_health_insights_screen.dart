import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/dashboard_colors.dart';
import '../../../../core/constants/app_dimensions.dart';
import '../../../../core/constants/app_spacing.dart';
import '../../../../shared/widgets/app_bottom_navigation.dart';
import '../../data/repositories/lab_report_api_repository.dart';
import '../../domain/entities/hybrid_health_report.dart';
import '../../domain/entities/lab_report.dart';
import '../widgets/hybrid_parameter_card.dart';
import '../widgets/record_page_style.dart';
import 'report_assistant_screen.dart';

enum _SummaryDateWindow { all, days90, days180 }

class LiveHealthInsightsScreen extends StatefulWidget {
  final LabReportApiRepository repository;
  final PatientChoice patient;
  final bool initialPocMode;

  const LiveHealthInsightsScreen({
    super.key,
    required this.repository,
    required this.patient,
    this.initialPocMode = false,
  });

  @override
  State<LiveHealthInsightsScreen> createState() =>
      _LiveHealthInsightsScreenState();
}

class _LiveHealthInsightsScreenState extends State<LiveHealthInsightsScreen> {
  _SummaryDateWindow _dateWindow = _SummaryDateWindow.all;
  bool _pocMode = false;
  bool _loading = true;
  String? _error;
  HybridSummaryReport? _summaryReport;
  HybridAnalysisReport? _analysisReport;
  int _loadRevision = 0;

  @override
  void initState() {
    super.initState();
    _pocMode = widget.initialPocMode;
    _load();
  }

  (String?, String?) _dateBounds() {
    if (_dateWindow == _SummaryDateWindow.all) return (null, null);
    final now = DateTime.now();
    final days = _dateWindow == _SummaryDateWindow.days90 ? 90 : 180;
    final start = now.subtract(Duration(days: days));
    return (_isoDate(start), _isoDate(now));
  }

  String _isoDate(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-'
      '${dt.month.toString().padLeft(2, '0')}-'
      '${dt.day.toString().padLeft(2, '0')}';

  Future<void> _load() async {
    final revision = ++_loadRevision;
    final (startDate, endDate) = _dateBounds();
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final summary = await widget.repository.fetchHybridSummary(
        widget.patient.id,
        startDate: startDate,
        endDate: endDate,
        poc: _pocMode,
        includeAnalysis: true,
      );
      if (!mounted || revision != _loadRevision) return;
      // Older servers may omit the optional trend data.
      final analysis = summary.analysis ??
          (summary.isBlocked
              ? null
              : await widget.repository
                    .fetchHybridAnalysis(
                      widget.patient.id,
                      startDate: startDate,
                      endDate: endDate,
                      poc: _pocMode,
                    )
                    .then<HybridAnalysisReport?>((v) => v, onError: (_) => null));
      if (!mounted || revision != _loadRevision) return;
      setState(() {
        _summaryReport = summary;
        _analysisReport = analysis;
      });
    } catch (error) {
      if (!mounted || revision != _loadRevision) return;
      setState(() => _error = labErrorMessage(error));
    } finally {
      if (mounted && revision == _loadRevision) {
        setState(() => _loading = false);
      }
    }
  }

  void _copyText(String label, String content) {
    Clipboard.setData(ClipboardData(text: content));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$label copied to clipboard.')));
  }

  void _openAssistant() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReportAssistantScreen(
          repository: widget.repository,
          initialPatient: widget.patient,
          initialPocMode: _pocMode,
          starterQuestions:
              _summaryReport?.summary?.questionsForDoctor ?? const [],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return RecordPageStyle(
      child: Scaffold(
        appBar: AppBar(
          title: Text('${widget.patient.name} · Health Summary'),
          actions: [
            IconButton(
              tooltip: 'Refresh summary',
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
        floatingActionButton: ReportAssistantDockButton(
          onPressed: _openAssistant,
        ),
        bottomNavigationBar: const AppBottomNavigation(
          selectedIndex: 1,
          isSubpage: true,
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  children: [
                    _FilterToolbar(
                      patient: widget.patient,
                      dateWindow: _dateWindow,
                      pocMode: _pocMode,
                      busy: _loading,
                      onDateWindowChanged: (window) {
                        if (window == _dateWindow) return;
                        setState(() => _dateWindow = window);
                        _load();
                      },
                      onPocChanged: (value) {
                        setState(() => _pocMode = value);
                        _load();
                      },
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (_loading) _LoadingCard(patientName: widget.patient.name),
                    if (!_loading && _error != null)
                      _ErrorStateCard(message: _error!, onRetry: _load),
                    if (!_loading && _error == null && _summaryReport != null)
                      ..._buildReportBody(
                        theme,
                        _summaryReport!,
                        _analysisReport,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildReportBody(
    ThemeData theme,
    HybridSummaryReport report,
    HybridAnalysisReport? analysis,
  ) {
    final summary = report.summary;
    if (report.isBlocked || summary == null) {
      return [
        _BlockedStateCard(
          report: report,
          pocMode: _pocMode,
          onRetry: _load,
          onEnablePoc: _pocMode
              ? null
              : () {
                  setState(() => _pocMode = true);
                  _load();
                },
        ),
      ];
    }

    return [
      if (report.isSynthetic == true ||
          report.summaryStatus == 'synthetic_test_only') ...[
        _SyntheticNoticeBanner(
          readyForPatientFacing: report.readyForPatientFacingLlm,
        ),
        const SizedBox(height: AppSpacing.md),
      ],
      _OverviewHeroCard(
        summary: summary,
        report: report,
        analysis: analysis,
      ),
      const SizedBox(height: AppSpacing.xl),
      if (summary.needFocus.isNotEmpty) ...[
        _SectionHeader(
          icon: Icons.priority_high_rounded,
          title: 'Needs Focus (${summary.needFocus.length})',
          subtitle:
              'These readings are outside the general reference limits and are worth discussing at your next visit.',
          accent: theme.brightness == Brightness.dark
              ? DashboardColors.darkUpcomingText
              : DashboardColors.lightUpcomingText,
        ),
        const SizedBox(height: AppSpacing.sm),
        for (final item in summary.needFocus)
          HybridParameterCard(
            item: item,
            needsAttention: true,
            trend: analysis?.findParameter(item.parameter),
          ),
        const SizedBox(height: AppSpacing.lg),
      ],
      if (summary.normal.isNotEmpty) ...[
        _SectionHeader(
          icon: Icons.check_circle_outline_rounded,
          title: 'Within Normal Range (${summary.normal.length})',
          subtitle:
              'These readings currently fall within their general reference limits.',
          accent: theme.brightness == Brightness.dark
              ? DashboardColors.darkTakenText
              : DashboardColors.lightTakenText,
        ),
        const SizedBox(height: AppSpacing.sm),
        for (final item in summary.normal)
          HybridParameterCard(
            item: item,
            needsAttention: false,
            trend: analysis?.findParameter(item.parameter),
          ),
        const SizedBox(height: AppSpacing.lg),
      ],
      if (!summary.combinedFindings.isEmpty) ...[
        _SectionHeader(
          icon: Icons.layers_outlined,
          title: 'What Your Readings Show Together',
          subtitle:
              'Patterns observed across multiple cholesterol readings over time.',
          accent: theme.colorScheme.primary,
        ),
        const SizedBox(height: AppSpacing.sm),
        _CombinedFindingsCard(findings: summary.combinedFindings),
        const SizedBox(height: AppSpacing.lg),
      ],
      if (summary.questionsForDoctor.isNotEmpty) ...[
        _QuestionsCard(
          questions: summary.questionsForDoctor,
          onCopyAll: () => _copyText(
            'Doctor questions',
            summary.questionsForDoctor.map((q) => '• $q').join('\n'),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
      ],
      _NotesAndSourcesSection(
        warnings: report.warnings,
        dataGapsAndLimitations: summary.dataGapsAndLimitations,
        referenceSources: summary.referenceSources,
        disclaimer: summary.disclaimer,
        onCopySource: (url) => _copyText('Reference source', url),
      ),
      const SizedBox(height: AppSpacing.xl),
    ];
  }
}

class _FilterToolbar extends StatelessWidget {
  final PatientChoice patient;
  final _SummaryDateWindow dateWindow;
  final bool pocMode;
  final bool busy;
  final ValueChanged<_SummaryDateWindow> onDateWindowChanged;
  final ValueChanged<bool> onPocChanged;

  const _FilterToolbar({
    required this.patient,
    required this.dateWindow,
    required this.pocMode,
    required this.busy,
    required this.onDateWindowChanged,
    required this.onPocChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.cardRadius),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: colors.primaryContainer,
                  foregroundColor: colors.onPrimaryContainer,
                  child: Text(
                    patient.name.isEmpty ? '?' : patient.name[0].toUpperCase(),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        patient.name,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        patient.relationship.replaceAll('_', ' '),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                FilterChip(
                  label: const Text('POC Mode'),
                  selected: pocMode,
                  onSelected: busy ? null : onPocChanged,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                ChoiceChip(
                  label: const Text('All reports'),
                  selected: dateWindow == _SummaryDateWindow.all,
                  onSelected: busy
                      ? null
                      : (_) => onDateWindowChanged(_SummaryDateWindow.all),
                ),
                ChoiceChip(
                  label: const Text('Last 3 months'),
                  selected: dateWindow == _SummaryDateWindow.days90,
                  onSelected: busy
                      ? null
                      : (_) => onDateWindowChanged(_SummaryDateWindow.days90),
                ),
                ChoiceChip(
                  label: const Text('Last 6 months'),
                  selected: dateWindow == _SummaryDateWindow.days180,
                  onSelected: busy
                      ? null
                      : (_) => onDateWindowChanged(_SummaryDateWindow.days180),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadingCard extends StatelessWidget {
  final String patientName;

  const _LoadingCard({required this.patientName});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          children: [
            const CircularProgressIndicator(
              semanticsLabel: 'Generating plain-English health summary',
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Preparing $patientName’s summary…',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Reviewing laboratory history, trends, and reference limits to create an easy-to-read explanation.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorStateCard extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorStateCard({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.error_outline, color: theme.colorScheme.error),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Unable to load summary',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton(
              onPressed: onRetry,
              child: const Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }
}

class _BlockedStateCard extends StatelessWidget {
  final HybridSummaryReport report;
  final bool pocMode;
  final VoidCallback onRetry;
  final VoidCallback? onEnablePoc;

  const _BlockedStateCard({
    required this.report,
    required this.pocMode,
    required this.onRetry,
    this.onEnablePoc,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final notConfigured = report.summaryStatus == 'not_configured';

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.cardRadius),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  notConfigured
                      ? Icons.build_circle_outlined
                      : Icons.verified_user_outlined,
                  color: colors.primary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    notConfigured
                        ? 'Panel Not Configured Yet'
                        : 'Summary Waiting for Verified Data',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              report.blockedReason ??
                  'At least one verified laboratory report with approved parameters is needed before generating a summary.',
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
            ),
            if (report.warnings.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              for (final w in report.warnings)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('• '),
                      Expanded(
                        child: Text(
                          w,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                FilledButton(onPressed: onRetry, child: const Text('Refresh')),
                if (!pocMode && onEnablePoc != null)
                  OutlinedButton(
                    onPressed: onEnablePoc,
                    child: const Text('Retry in POC Mode'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SyntheticNoticeBanner extends StatelessWidget {
  final bool readyForPatientFacing;

  const _SyntheticNoticeBanner({required this.readyForPatientFacing});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = isDark
        ? DashboardColors.darkUpcomingBackground
        : DashboardColors.lightUpcomingBackground;
    final fg = isDark
        ? DashboardColors.darkUpcomingText
        : DashboardColors.lightUpcomingText;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMedium),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.science_outlined, size: 20, color: fg),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              readyForPatientFacing
                  ? 'Synthetic software-testing summary preview.'
                  : 'Synthetic testing mode only — not approved for clinical or patient-facing use.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OverviewHeroCard extends StatelessWidget {
  final HybridSummaryContent summary;
  final HybridSummaryReport report;
  final HybridAnalysisReport? analysis;

  const _OverviewHeroCard({
    required this.summary,
    required this.report,
    this.analysis,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final inRangeCount = summary.normal.length;
    final focusCount = summary.needFocus.length;
    final reportCount = analysis?.reportsAnalyzed;
    final spanText =
        (analysis?.startDate != null && analysis?.endDate != null)
        ? '${formatReadableIsoDate(analysis!.startDate)} – ${formatReadableIsoDate(analysis!.endDate)}'
        : (summary.latestReportDate != null
              ? 'Latest report: ${formatReadableIsoDate(summary.latestReportDate)}'
              : null);

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.cardRadius),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.summarize_outlined, color: colors.primary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    summary.headline,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
            if (spanText != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                reportCount != null && reportCount > 0
                    ? '$reportCount reports reviewed · $spanText'
                    : spanText,
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                _KpiPill(
                  label: '$inRangeCount within range',
                  background: isDark
                      ? DashboardColors.darkTakenBackground
                      : DashboardColors.lightTakenBackground,
                  foreground: isDark
                      ? DashboardColors.darkTakenText
                      : DashboardColors.lightTakenText,
                ),
                _KpiPill(
                  label: '$focusCount need focus',
                  background: isDark
                      ? DashboardColors.darkUpcomingBackground
                      : DashboardColors.lightUpcomingBackground,
                  foreground: isDark
                      ? DashboardColors.darkUpcomingText
                      : DashboardColors.lightUpcomingText,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              summary.overallOverview,
              style: theme.textTheme.bodyLarge?.copyWith(
                height: 1.55,
                fontSize: 16,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KpiPill extends StatelessWidget {
  final String label;
  final Color background;
  final Color foreground;

  const _KpiPill({
    required this.label,
    required this.background,
    required this.foreground,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: foreground,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;

  const _SectionHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 20, color: accent),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
        ),
      ],
    );
  }
}

class _CombinedFindingsCard extends StatelessWidget {
  final CombinedFindingsSummary findings;

  const _CombinedFindingsCard({required this.findings});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.cardRadius),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (findings.persistentFindings.isNotEmpty)
              _FindingGroup(
                title: 'Continuing Across Reports',
                items: findings.persistentFindings,
                accent: isDark
                    ? DashboardColors.darkUpcomingText
                    : DashboardColors.lightUpcomingText,
              ),
            if (findings.latestReportFindings.isNotEmpty) ...[
              if (findings.persistentFindings.isNotEmpty)
                const Divider(height: AppSpacing.xl),
              _FindingGroup(
                title: 'Seen in Latest Report',
                items: findings.latestReportFindings,
                accent: colors.primary,
              ),
            ],
            if (findings.earlierResolvedFindings.isNotEmpty) ...[
              if (findings.persistentFindings.isNotEmpty ||
                  findings.latestReportFindings.isNotEmpty)
                const Divider(height: AppSpacing.xl),
              _FindingGroup(
                title: 'Earlier Combinations Changed in Latest Report',
                items: findings.earlierResolvedFindings,
                accent: isDark
                    ? DashboardColors.darkTakenText
                    : DashboardColors.lightTakenText,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FindingGroup extends StatelessWidget {
  final String title;
  final List<String> items;
  final Color accent;

  const _FindingGroup({
    required this.title,
    required this.items,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            color: accent,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        for (var i = 0; i < items.length; i++)
          Padding(
            padding: EdgeInsets.only(
              bottom: i == items.length - 1 ? 0 : AppSpacing.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '•  ',
                  style: theme.textTheme.bodyLarge?.copyWith(color: accent),
                ),
                Expanded(
                  child: Text(
                    items[i],
                    style: theme.textTheme.bodyLarge?.copyWith(
                      height: 1.5,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _QuestionsCard extends StatelessWidget {
  final List<String> questions;
  final VoidCallback onCopyAll;

  const _QuestionsCard({
    required this.questions,
    required this.onCopyAll,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.cardRadius),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.help_outline, color: colors.primary),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Questions for Your Doctor',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: onCopyAll,
                  icon: const Icon(Icons.copy_all_outlined, size: 18),
                  label: const Text('Copy'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            for (var i = 0; i < questions.length; i++)
              Padding(
                padding: EdgeInsets.only(
                  bottom: i == questions.length - 1 ? 0 : AppSpacing.sm,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${i + 1}. ',
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.primary,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        questions[i],
                        style: theme.textTheme.bodyLarge?.copyWith(
                          height: 1.5,
                          fontSize: 15,
                        ),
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

class _NotesAndSourcesSection extends StatelessWidget {
  final List<String> warnings;
  final List<String> dataGapsAndLimitations;
  final List<String> referenceSources;
  final String disclaimer;
  final ValueChanged<String> onCopySource;

  const _NotesAndSourcesSection({
    required this.warnings,
    required this.dataGapsAndLimitations,
    required this.referenceSources,
    required this.disclaimer,
    required this.onCopySource,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.cardRadius),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (referenceSources.isNotEmpty) ...[
              Text(
                'Reference Sources',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              for (final source in referenceSources)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: SelectableText(
                          source,
                          style: theme.textTheme.bodySmall?.copyWith(
                            height: 1.45,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy source',
                        onPressed: () => onCopySource(source),
                        icon: const Icon(Icons.content_copy, size: 16),
                      ),
                    ],
                  ),
                ),
              const Divider(height: AppSpacing.lg),
            ],
            if (warnings.isNotEmpty || dataGapsAndLimitations.isNotEmpty) ...[
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: AppSpacing.sm),
                title: Text(
                  'Data Gaps, Warnings & Limitations',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                children: [
                  for (final item in {...warnings, ...dataGapsAndLimitations})
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('• '),
                          Expanded(
                            child: Text(
                              item,
                              style: theme.textTheme.bodySmall?.copyWith(
                                height: 1.45,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const Divider(height: AppSpacing.md),
            ],
            Text(
              disclaimer,
              style: theme.textTheme.bodySmall?.copyWith(
                height: 1.45,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
