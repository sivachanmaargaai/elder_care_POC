import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../app/theme/dashboard_colors.dart';
import '../../../../core/constants/app_dimensions.dart';
import '../../../../core/constants/app_spacing.dart';
import '../../domain/entities/hybrid_health_report.dart';

String formatReadableIsoDate(String? isoDate) {
  if (isoDate == null || isoDate.isEmpty) return 'Not available';
  final parsed = DateTime.tryParse(isoDate);
  if (parsed == null) return isoDate;
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[parsed.month - 1]} ${parsed.day}, ${parsed.year}';
}

String formatTrendNumber(double? value) {
  if (value == null) return '—';
  if ((value - value.roundToDouble()).abs() < 1e-6) {
    return value.round().toString();
  }
  return value.toStringAsFixed(1);
}

class HybridParameterCard extends StatefulWidget {
  final ParameterSummaryPoint item;
  final HybridParameterTrend? trend;
  final bool needsAttention;

  const HybridParameterCard({
    super.key,
    required this.item,
    required this.needsAttention,
    this.trend,
  });

  @override
  State<HybridParameterCard> createState() => _HybridParameterCardState();
}

class _HybridParameterCardState extends State<HybridParameterCard> {
  bool _expandedHistory = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final statusBg = widget.needsAttention
        ? (isDark
              ? DashboardColors.darkUpcomingBackground
              : DashboardColors.lightUpcomingBackground)
        : (isDark
              ? DashboardColors.darkTakenBackground
              : DashboardColors.lightTakenBackground);
    final statusFg = widget.needsAttention
        ? (isDark
              ? DashboardColors.darkUpcomingText
              : DashboardColors.lightUpcomingText)
        : (isDark
              ? DashboardColors.darkTakenText
              : DashboardColors.lightTakenText);

    final history = widget.trend?.historicalReadings ?? const [];
    final hasTimeline = history.length > 1;

    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.cardRadius),
        side: BorderSide(
          color: widget.needsAttention
              ? statusFg.withValues(alpha: 0.35)
              : colors.outlineVariant,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.start,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.item.displayName,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (widget.item.latestReportDate != null) ...[
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        'Latest test: ${formatReadableIsoDate(widget.item.latestReportDate)}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
                _StatusBadge(
                  label:
                      widget.item.currentClassification ??
                      (widget.needsAttention ? 'Needs Focus' : 'Within Range'),
                  background: statusBg,
                  foreground: statusFg,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  widget.item.latestValue,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (widget.item.referenceRange != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: Text(
                      'General ref: ${widget.item.referenceRange!}',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            _ComparisonMetricsStrip(
              item: widget.item,
              trend: widget.trend,
              accentColor: statusFg,
            ),
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(AppDimensions.radiusMedium),
              ),
              child: Text(
                widget.item.point,
                style: theme.textTheme.bodyLarge?.copyWith(
                  height: 1.5,
                  fontSize: 15.5,
                ),
              ),
            ),
            if (widget.item.ratioContextNote != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: colors.secondaryContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(
                    AppDimensions.radiusSmall,
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 18,
                      color: colors.onSecondaryContainer,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        widget.item.ratioContextNote!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSecondaryContainer,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (hasTimeline) ...[
              const SizedBox(height: AppSpacing.sm),
              InkWell(
                borderRadius: BorderRadius.circular(AppDimensions.radiusSmall),
                onTap: () =>
                    setState(() => _expandedHistory = !_expandedHistory),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: AppSpacing.xs,
                    horizontal: AppSpacing.xxs,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.show_chart,
                        size: 18,
                        color: colors.primary,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          _expandedHistory
                              ? 'Hide ${history.length}-report history & trend'
                              : 'View ${history.length}-report history & trend',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colors.primary,
                          ),
                        ),
                      ),
                      Icon(
                        _expandedHistory
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        color: colors.primary,
                      ),
                    ],
                  ),
                ),
              ),
              if (_expandedHistory) ...[
                const SizedBox(height: AppSpacing.sm),
                _HistoricalTimelineView(
                  readings: history,
                  lineColor: statusFg,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String label;
  final Color background;
  final Color foreground;

  const _StatusBadge({
    required this.label,
    required this.background,
    required this.foreground,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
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

class _ComparisonMetricsStrip extends StatelessWidget {
  final ParameterSummaryPoint item;
  final HybridParameterTrend? trend;
  final Color accentColor;

  const _ComparisonMetricsStrip({
    required this.item,
    required this.accentColor,
    this.trend,
  });

  IconData _trendIcon() {
    final dir = (trend?.overallDirection ?? '').toLowerCase();
    if (dir.contains('decreas')) return Icons.trending_down_rounded;
    if (dir.contains('increas')) return Icons.trending_up_rounded;
    return Icons.trending_flat_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMedium),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (item.firstValue != null || item.previousValue != null) ...[
            Wrap(
              spacing: AppSpacing.xl,
              runSpacing: AppSpacing.sm,
              children: [
                if (item.firstValue != null)
                  _MetricCell(label: 'First test', value: item.firstValue!),
                if (item.previousValue != null)
                  _MetricCell(
                    label: 'Previous test',
                    value: item.previousValue!,
                  ),
              ],
            ),
            const Divider(height: AppSpacing.lg),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(_trendIcon(), size: 18, color: accentColor),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.changeSummary,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (item.overallChangeSummary != null) ...[
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        item.overallChangeSummary!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  final String label;
  final String value;

  const _MetricCell({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: theme.textTheme.bodySmall),
        const SizedBox(height: 2),
        Text(
          value,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _HistoricalTimelineView extends StatelessWidget {
  final List<HistoricalReading> readings;
  final Color lineColor;

  const _HistoricalTimelineView({
    required this.readings,
    required this.lineColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final values = readings
        .map((r) => r.value)
        .whereType<double>()
        .toList(growable: false);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(AppDimensions.radiusMedium),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (values.length >= 2) ...[
            SizedBox(
              height: 76,
              child: CustomPaint(
                painter: _TrendSparklinePainter(
                  values: values,
                  lineColor: lineColor,
                  gridColor: colors.outlineVariant,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          for (var i = 0; i < readings.length; i++) ...[
            if (i > 0) const Divider(height: AppSpacing.md),
            _HistoricalReadingRow(reading: readings[i]),
          ],
        ],
      ),
    );
  }
}

class _HistoricalReadingRow extends StatelessWidget {
  final HistoricalReading reading;

  const _HistoricalReadingRow({required this.reading});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final unitText = reading.unit != null && reading.unit != 'Ratio'
        ? ' ${reading.unit}'
        : '';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                formatReadableIsoDate(reading.date),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (reading.laboratoryName != null)
                Text(
                  reading.laboratoryName!,
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '${formatTrendNumber(reading.value)}$unitText',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (reading.classification != null)
              Text(
                reading.classification!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: reading.requiresAttention == true
                      ? colors.error
                      : colors.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _TrendSparklinePainter extends CustomPainter {
  final List<double> values;
  final Color lineColor;
  final Color gridColor;

  const _TrendSparklinePainter({
    required this.values,
    required this.lineColor,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final minVal = values.reduce(math.min);
    final maxVal = values.reduce(math.max);
    final span = (maxVal - minVal).abs();
    const padX = 10.0;
    const padY = 12.0;
    final chartW = math.max(1.0, size.width - padX * 2);
    final chartH = math.max(1.0, size.height - padY * 2);

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(padX, size.height - padY),
      Offset(size.width - padX, size.height - padY),
      gridPaint,
    );

    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final dx = padX + (chartW * i / (values.length - 1));
      final normalizedY = span < 1e-6 ? 0.5 : (values[i] - minVal) / span;
      final dy = padY + chartH * (1 - normalizedY);
      points.add(Offset(dx, dy));
    }

    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }

    final linePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, linePaint);

    final fillPaint = Paint()
      ..color = lineColor.withValues(alpha: 0.14)
      ..style = PaintingStyle.fill;
    final dotPaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.fill;

    for (var i = 0; i < points.length; i++) {
      if (i == points.length - 1) {
        canvas.drawCircle(points[i], 7, fillPaint);
        canvas.drawCircle(points[i], 4.2, dotPaint);
      } else {
        canvas.drawCircle(points[i], 3.0, dotPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TrendSparklinePainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.gridColor != gridColor;
}
