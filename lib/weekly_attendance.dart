import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'design.dart';
import 'erp.dart';

class WeeklyAttendance extends StatefulWidget {
  const WeeklyAttendance({
    super.key,
    required this.records,
    required this.onOpen,
    this.initialDate,
  });

  final List<ClassRecord> records;
  final ValueChanged<List<ClassRecord>> onOpen;
  final DateTime? initialDate;

  @override
  State<WeeklyAttendance> createState() => _WeeklyAttendanceState();
}

class _WeeklyAttendanceState extends State<WeeklyAttendance> {
  static const _labels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  late DateTime _week = _monday(widget.initialDate ?? DateTime.now());

  DateTime _dayFrom(DateTime base, int days) =>
      DateTime(base.year, base.month, base.day + days);

  DateTime _monday(DateTime date) =>
      _dayFrom(date, DateTime.monday - date.weekday);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final localizations = MaterialLocalizations.of(context);
    final nextWeek = _dayFrom(_week, 7);
    final dates = List.generate(7, (i) => _dayFrom(_week, i));
    final totals = List.generate(7, (_) => (present: 0, absent: 0));
    final weekRecords = <ClassRecord>[];
    final regular = widget.records.where((record) => !record.extra);
    var peak = 1;
    for (final record in widget.records) {
      final date = record.date;
      if (date == null) continue;
      final day = DateUtils.dateOnly(date);
      if (day.isBefore(_week) || !day.isBefore(nextWeek)) continue;
      weekRecords.add(record);
      if (record.extra) continue;
      final index = day.weekday - 1;
      final count = totals[index];
      totals[index] = record.absent
          ? (present: count.present, absent: count.absent + 1)
          : (present: count.present + 1, absent: count.absent);
      peak = math.max(
        peak,
        math.max(totals[index].present, totals[index].absent),
      );
    }
    final hasRegularRecords = totals.any((day) => day.present + day.absent > 0);
    final presentColor = scheme.primary;
    const absentColor = Color(0xffe79951);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 280);

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Weekly attendance',
                  style: theme.textTheme.headlineSmall,
                ),
              ),
              IconButton.filledTonal(
                tooltip: 'View week details',
                onPressed: () => widget.onOpen(weekRecords),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          const SizedBox(height: 7),
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Previous week',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => setState(() => _week = _dayFrom(_week, -7)),
                ),
                Expanded(
                  child: Text(
                    '${localizations.formatShortDate(_week)} – ${localizations.formatShortDate(dates.last)}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Next week',
                  icon: const Icon(Icons.chevron_right),
                  onPressed:
                      _week.isBefore(
                        _monday(widget.initialDate ?? DateTime.now()),
                      )
                      ? () => setState(() => _week = nextWeek)
                      : null,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (hasRegularRecords)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Pill(
                  'Present',
                  icon: Icons.circle,
                  fill: scheme.secondaryContainer,
                  color: scheme.onSecondaryContainer,
                ),
                const Pill(
                  'Absent',
                  icon: Icons.circle,
                  fill: Color(0xffffe9d9),
                  color: Color(0xff873f20),
                ),
              ],
            )
          else
            Text(
              regular.isEmpty
                  ? 'No regular class records available.'
                  : 'No regular classes recorded this week.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < dates.length; i++)
                Expanded(
                  child: Semantics(
                    label:
                        '${localizations.formatMediumDate(dates[i])}, ${totals[i].present} present, ${totals[i].absent} absent',
                    excludeSemantics: true,
                    child: Column(
                      children: [
                        SizedBox(
                          height: hasRegularRecords ? 64 : 15,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              _bar(
                                totals[i].present / peak,
                                presentColor,
                                scheme.outlineVariant,
                                duration,
                              ),
                              const SizedBox(width: 3),
                              _bar(
                                totals[i].absent / peak,
                                absentColor,
                                scheme.outlineVariant,
                                duration,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _labels[i],
                            style: theme.textTheme.labelLarge,
                          ),
                        ),
                        Text(
                          '${dates[i].day}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bar(double ratio, Color color, Color track, Duration duration) =>
      AnimatedContainer(
        duration: duration,
        curve: Curves.easeOutCubic,
        width: 7,
        height: ratio == 0 ? 3 : math.max(5, ratio * 64),
        decoration: BoxDecoration(
          color: ratio == 0 ? track : color,
          borderRadius: BorderRadius.circular(4),
        ),
      );
}
