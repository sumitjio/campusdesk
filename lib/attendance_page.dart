import 'package:flutter/material.dart';

import 'design.dart';
import 'device_list.dart';
import 'erp.dart';
import 'internal_marks_page.dart';
import 'timetable.dart';
import 'weekly_attendance.dart';

class AttendanceState extends ChangeNotifier {
  AttendanceState(this.erp, {required this.demo})
    : _totals = demo || erp.accountId <= 0
          ? null
          : DeviceList<CourseAttendance>(
              'campus_desk_attendance_totals_${erp.accountId}',
              CourseAttendance.fromJson,
              (course) => {
                'name': course.name,
                'code': course.code,
                'id': course.id,
                'present': course.present,
                'total': course.total,
              },
            );
  final Erp erp;
  final bool demo;
  final DeviceList<CourseAttendance>? _totals;
  Attendance? data;
  List<AttendanceChange> changes = const [];
  DateTime? changesAt;
  DateTime? lastSyncedAt;
  String? error;
  bool loading = false;
  bool _closed = false;

  Future<void> refresh() async {
    if (loading || _closed) return;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final previous = data;
      final next = demo ? _sample : await erp.attendance();
      if (_closed) return;
      data = next;
      if (!demo) {
        lastSyncedAt = DateTime.now();
        if (next.courses.isNotEmpty) {
          final totals = _totals;
          if (totals != null) await totals.ready;
          if (_closed) return;
          final old = previous?.courses.isNotEmpty == true
              ? previous!.courses
              : totals?.items ?? const [];
          final updated = attendanceChanges(old, next.courses);
          if (updated.isNotEmpty) {
            changes = updated;
            changesAt = lastSyncedAt;
          } else {
            changes = changes
                .where(
                  (change) => next.courses.any(
                    (course) =>
                        _courseKey(course) == _courseKey(change.current) &&
                        course.present == change.current.present &&
                        course.total == change.current.total,
                  ),
                )
                .toList();
          }
          if (totals != null && !totals.failed) {
            try {
              await totals.update((_) => next.courses);
            } on Exception {
              // The previous in-memory result still supports comparisons.
            }
          }
        }
      }
    } on ErpError catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Could not load attendance from the AKGEC ERP.';
    } finally {
      loading = false;
      if (!_closed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _closed = true;
    _totals?.dispose();
    super.dispose();
  }
}

typedef AttendanceChange = ({
  CourseAttendance current,
  int absences,
  int attended,
});

String _courseKey(CourseAttendance course) {
  final code = course.code.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  if (code.isNotEmpty) return 'code:$code';
  if (course.id > 0) return 'id:${course.id}';
  return '';
}

List<AttendanceChange> attendanceChanges(
  List<CourseAttendance> previous,
  List<CourseAttendance> current,
) {
  final before = <String, List<CourseAttendance>>{};
  final after = <String, List<CourseAttendance>>{};
  for (final course in previous) {
    (before[_courseKey(course)] ??= []).add(course);
  }
  for (final course in current) {
    (after[_courseKey(course)] ??= []).add(course);
  }
  final result = <AttendanceChange>[];
  for (final entry in after.entries) {
    final last = before[entry.key];
    if (entry.key.isEmpty || last?.length != 1 || entry.value.length != 1) {
      continue;
    }
    final first = last!.single;
    final next = entry.value.single;
    if ((first.id > 0 && next.id > 0 && first.id != next.id) ||
        first.name.trim().toLowerCase() != next.name.trim().toLowerCase() ||
        (first.total > 0 && next.total == 0)) {
      continue;
    }
    final attended = next.present - first.present;
    final absences = (next.total - first.total) - attended;
    if (attended != 0 || absences != 0) {
      result.add((current: next, absences: absences, attended: attended));
    }
  }
  return result;
}

final _sample = Attendance.read({
  'overallPresent': 88,
  'overallLecture': 112,
  'stdSubAtdDetails': {
    'subjects': [
      {
        'name': 'Data Structures',
        'code': 'BCS301',
        'id': 1,
        'totalLeactures': 32,
        'presentLeactures': 27,
      },
      {
        'name': 'Computer Organization',
        'code': 'BCS302',
        'id': 2,
        'totalLeactures': 28,
        'presentLeactures': 19,
      },
      {
        'name': 'Discrete Mathematics',
        'code': 'BCS303',
        'id': 3,
        'totalLeactures': 27,
        'presentLeactures': 23,
      },
      {
        'name': 'Python Programming',
        'code': 'BCC302',
        'id': 4,
        'totalLeactures': 25,
        'presentLeactures': 19,
      },
    ],
  },
  'attendanceData': [
    {
      'subjectName': 'Data Structures',
      'subjectId': 1,
      'absentDate': '2026-11-27',
      'isAbsent': false,
    },
    {
      'subjectName': 'Data Structures',
      'subjectId': 1,
      'absentDate': '2026-11-26',
      'isAbsent': true,
    },
    {
      'subjectName': 'Data Structures',
      'subjectId': 1,
      'absentDate': '2026-11-24',
      'isAbsent': false,
    },
    {
      'subjectName': 'Computer Organization',
      'subjectId': 2,
      'absentDate': '2026-11-27',
      'isAbsent': true,
    },
    {
      'subjectName': 'Discrete Mathematics',
      'subjectId': 3,
      'absentDate': '2026-11-26',
      'isAbsent': false,
    },
    {
      'subjectName': 'Python Programming',
      'subjectId': 4,
      'absentDate': '2026-11-25',
      'isAbsent': false,
    },
  ],
}, []);

class AttendancePage extends StatelessWidget {
  const AttendancePage({
    super.key,
    required this.state,
    required this.timetable,
    required this.onSignInAgain,
  });
  final AttendanceState state;
  final DeviceList<ScheduledClass> timetable;
  final Future<void> Function() onSignInAgain;

  void _openSubject(
    BuildContext context,
    Attendance data,
    CourseAttendance course,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SubjectPage(
          course: course,
          records: data.records
              .where((record) => record.belongsTo(course))
              .toList(),
        ),
      ),
    );
  }

  String _details(AttendanceChange change) {
    final absences = change.absences;
    final attended = change.attended;
    final course = change.current;
    final needed = course.toTarget;
    String delta(int count, String label) =>
        '${count > 0 ? '+' : '−'}${count.abs()} $label';
    return [
      if (absences != 0)
        delta(absences, absences.abs() == 1 ? 'absence' : 'absences'),
      if (attended != 0) delta(attended, 'attended'),
      '${course.percent.toStringAsFixed(1)}%',
      needed == 0 ? '75% target met' : 'Attend $needed more to reach 75%',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) {
      final data = state.data;
      return StudyBody(
        onRefresh: state.refresh,
        children: [
          const Section('Attendance'),
          const SizedBox(height: 14),
          NextClassCard(
            timetable: timetable,
            courses: data?.courses ?? const [],
            syncedAt: state.lastSyncedAt,
            demo: state.demo,
          ),
          const SizedBox(height: 14),
          if (state.loading) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 14),
          ],
          if (state.error != null) ...[
            Notice(
              'Attendance unavailable',
              state.error!,
              action: 'Retry',
              onAction: state.refresh,
            ),
            const SizedBox(height: 14),
          ],
          if (data != null) ...[
            _OverallCard(course: data.overall),
            if (data.courses.isNotEmpty && state.changes.isNotEmpty) ...[
              const SizedBox(height: 16),
              Section(
                'Attendance changes',
                subtitle:
                    'Compared with the previous saved ERP totals · ${MaterialLocalizations.of(context).formatShortDate(state.changesAt!)}',
              ),
              const SizedBox(height: 9),
              for (final change in state.changes) ...[
                Tile(
                  icon: Icons.history,
                  title: change.current.name,
                  subtitle: _details(change),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _openSubject(context, data, change.current),
                ),
                const SizedBox(height: 9),
              ],
            ],
            if (data.partial) ...[
              const SizedBox(height: 12),
              const Notice(
                'Limited attendance details',
                'The ERP returned totals only. Pull to refresh for the daily records.',
              ),
            ],
            const SizedBox(height: 16),
            WeeklyAttendance(
              records: data.records,
              initialDate: state.demo ? _sample.records.first.date : null,
              onOpen: (records) => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => HistoryPage(
                    name: 'Weekly attendance',
                    records: records,
                    showSubjects: true,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Tile(
            icon: Icons.leaderboard_outlined,
            title: 'Internal marks',
            subtitle: 'Exam totals and subject scores',
            trailing: const Icon(Icons.chevron_right),
            onTap: () => InternalMarksPage.open(
              context,
              state.erp,
              demo: state.demo,
              onSignInAgain: onSignInAgain,
            ),
          ),
          if (data != null) ...[
            const SizedBox(height: 22),
            Text(
              'Subject-wise attendance',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 10),
            if (data.courses.isEmpty)
              const Notice(
                'No attendance yet',
                'Check back after your classes have been recorded.',
              ),
            for (final course in data.courses) ...[
              Tile(
                icon: Icons.school_outlined,
                title: course.name,
                subtitle: [
                  course.code,
                  '${course.present} of ${course.total} attended',
                ].where((item) => item.isNotEmpty).join(' · '),
                trailing: Pill(
                  '${course.percent.toStringAsFixed(1)}%',
                  fill: course.percent >= 75 ? mint : const Color(0xffffeee4),
                  color: course.percent >= 75 ? moss : const Color(0xff873f20),
                ),
                onTap: () => _openSubject(context, data, course),
              ),
              const SizedBox(height: 9),
            ],
          ],
        ],
      );
    },
  );
}

class _OverallCard extends StatelessWidget {
  const _OverallCard({required this.course});

  final CourseAttendance course;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final available = course.total > 0;
    final belowTarget = course.percent < 75;
    final status = available ? '${course.percent.toStringAsFixed(1)}%' : '—';
    final ringColor = belowTarget ? const Color(0xffffbd76) : lime;
    final progress = available ? (course.percent / 100).clamp(0.0, 1.0) : 0.0;
    final totals = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Overall attendance',
          style: theme.textTheme.titleMedium?.copyWith(color: heroMuted),
        ),
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(
            text: '${course.present}',
            children: [
              TextSpan(
                text: ' / ${course.total}',
                style: theme.textTheme.titleMedium?.copyWith(color: heroMuted),
              ),
            ],
          ),
          style: theme.textTheme.headlineLarge?.copyWith(color: heroText),
        ),
        Text(
          'Classes attended',
          style: theme.textTheme.bodySmall?.copyWith(color: heroMuted),
        ),
        if (course.extraTotal > 0) ...[
          const SizedBox(height: 4),
          Text(
            'Extra classes: ${course.extraPresent}/${course.extraTotal}',
            style: theme.textTheme.bodySmall?.copyWith(color: heroMuted),
          ),
        ],
      ],
    );

    return Spotlight(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, box) {
              final ringSize = (box.maxWidth * .42)
                  .clamp(88.0, 156.0)
                  .toDouble();
              final ring = SizedBox.square(
                dimension: ringSize,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: progress),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 650),
                      curve: Curves.easeOutCubic,
                      builder: (context, value, _) => ExcludeSemantics(
                        child: CircularProgressIndicator(
                          value: value,
                          color: ringColor,
                          backgroundColor: Colors.white.withValues(alpha: .16),
                          strokeWidth: 9,
                          strokeCap: StrokeCap.round,
                        ),
                      ),
                    ),
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            status,
                            style: theme.textTheme.headlineLarge?.copyWith(
                              color: heroText,
                              fontSize: 31,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
              if (box.maxWidth < 235 ||
                  MediaQuery.textScalerOf(context).scale(16) > 24) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [totals, const SizedBox(height: 16), ring],
                );
              }
              return Row(
                children: [
                  Expanded(child: totals),
                  const SizedBox(width: 12),
                  ring,
                ],
              );
            },
          ),
          const SizedBox(height: 17),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              if (available)
                Pill(
                  belowTarget
                      ? 'Attend ${course.toTarget} ${course.toTarget == 1 ? 'class' : 'classes'}'
                      : 'Can miss ${course.canMiss} ${course.canMiss == 1 ? 'class' : 'classes'}',
                  fill: belowTarget ? const Color(0xffffe9d9) : mint,
                  color: belowTarget ? const Color(0xff873f20) : moss,
                  icon: belowTarget
                      ? Icons.flag_outlined
                      : Icons.check_circle_outline,
                ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: lime,
                  foregroundColor: deep,
                ),
                onPressed: available
                    ? () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => Scaffold(
                            appBar: AppBar(
                              title: const Text('Attendance plan'),
                            ),
                            body: StudyBody(
                              children: [
                                const Section(
                                  'Overall attendance',
                                  subtitle:
                                      'Plan for the 75% attendance target.',
                                ),
                                const SizedBox(height: 16),
                                _AttendancePlanner(course: course),
                              ],
                            ),
                          ),
                        ),
                      )
                    : null,
                icon: const Icon(Icons.tune),
                label: const Text('Plan'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class SummaryCard extends StatelessWidget {
  const SummaryCard({super.key, required this.course, required this.heading});
  final CourseAttendance course;
  final String heading;
  @override
  Widget build(BuildContext context) {
    final value = course.percent;
    final available = course.total > 0;
    final status = available ? '${value.toStringAsFixed(1)}%' : '—';
    return Panel(
      color: deep,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runSpacing: 8,
            spacing: 12,
            children: [
              Text(
                heading,
                style: const TextStyle(
                  color: heroMuted,
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
              const Pill('75% target', fill: lime, icon: Icons.flag_outlined),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            status,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 47,
              height: 1,
              fontWeight: FontWeight.w800,
              letterSpacing: -2,
            ),
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (value / 100).clamp(0, 1),
              minHeight: 7,
              color: lime,
              backgroundColor: const Color(0xff406359),
              semanticsLabel: 'Attendance percentage',
              semanticsValue: status,
            ),
          ),
          const SizedBox(height: 13),
          Text(
            '${course.present} present  ·  ${course.total - course.present} absent  ·  ${course.total} total',
            style: const TextStyle(color: heroMuted, fontSize: 13),
          ),
          if (course.extraTotal > 0) ...[
            const SizedBox(height: 6),
            Text(
              'Extra classes: ${course.extraPresent} of ${course.extraTotal} attended',
              style: const TextStyle(color: heroMuted, fontSize: 13),
            ),
          ],
        ],
      ),
    );
  }
}

class SubjectPage extends StatelessWidget {
  const SubjectPage({super.key, required this.course, required this.records});
  final CourseAttendance course;
  final List<ClassRecord> records;
  @override
  Widget build(BuildContext context) {
    final subject = course;
    return Scaffold(
      appBar: AppBar(title: const Text('Subject attendance')),
      body: StudyBody(
        children: [
          Section(
            subject.name,
            subtitle: subject.code.isEmpty ? null : subject.code,
          ),
          const SizedBox(height: 17),
          SummaryCard(course: subject, heading: 'Current attendance'),
          const SizedBox(height: 12),
          Notice(
            subject.total == 0
                ? 'No classes recorded'
                : subject.percent >= 75
                ? 'At or above target'
                : 'Below target',
            subject.total == 0
                ? 'Your percentage will appear once a class is recorded.'
                : subject.percent >= 75
                ? 'You can miss ${subject.canMiss} more ${subject.canMiss == 1 ? 'class' : 'classes'} and stay at or above 75%.'
                : 'Attend the next ${subject.toTarget} ${subject.toTarget == 1 ? 'class' : 'classes'} to reach 75%.',
            icon: Icons.flag_outlined,
          ),
          const SizedBox(height: 14),
          Tile(
            icon: Icons.calendar_month_outlined,
            title: 'Daily attendance',
            subtitle: 'Regular and extra class records',
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    HistoryPage(name: subject.name, records: records),
              ),
            ),
          ),
          const SizedBox(height: 20),
          _AttendancePlanner(course: subject),
        ],
      ),
    );
  }
}

class _AttendancePlanner extends StatefulWidget {
  const _AttendancePlanner({required this.course});

  final CourseAttendance course;

  @override
  State<_AttendancePlanner> createState() => _AttendancePlannerState();
}

class _AttendancePlannerState extends State<_AttendancePlanner> {
  int present = 0;
  int absent = 0;

  @override
  Widget build(BuildContext context) {
    final projected = widget.course.forecast(present, absent);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Attendance predictor',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Panel(
          child: Column(
            children: [
              StepperRow(
                'Future classes attended',
                present,
                (value) => setState(() => present = value),
              ),
              const Divider(),
              StepperRow(
                'Future classes missed',
                absent,
                (value) => setState(() => absent = value),
              ),
              const Divider(),
              const SizedBox(height: 7),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Projected attendance',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Pill(
                    '${projected.toStringAsFixed(1)}%',
                    fill: projected >= 75 ? mint : mist,
                    color: projected >= 75 ? moss : deep,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class StepperRow extends StatelessWidget {
  const StepperRow(this.label, this.value, this.onChange, {super.key});
  final String label;
  final int value;
  final void Function(int) onChange;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(label)),
      IconButton(
        tooltip: 'Decrease $label',
        onPressed: value == 0 ? null : () => onChange(value - 1),
        icon: const Icon(Icons.remove_circle_outline),
      ),
      Text('$value', style: const TextStyle(fontWeight: FontWeight.w800)),
      IconButton(
        tooltip: 'Increase $label',
        onPressed: () => onChange(value + 1),
        icon: const Icon(Icons.add_circle_outline),
      ),
    ],
  );
}

class HistoryPage extends StatefulWidget {
  const HistoryPage({
    super.key,
    required this.name,
    required this.records,
    this.showSubjects = false,
  });
  final String name;
  final List<ClassRecord> records;
  final bool showSubjects;
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  bool extra = false;
  @override
  Widget build(BuildContext context) {
    final recs = widget.records.where((record) => record.extra == extra);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.showSubjects ? 'Week details' : 'Daily attendance'),
      ),
      body: StudyBody(
        children: [
          Section(widget.name),
          const SizedBox(height: 15),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Regular classes')),
              ButtonSegment(value: true, label: Text('Extra classes')),
            ],
            selected: {extra},
            onSelectionChanged: (value) => setState(() => extra = value.first),
          ),
          const SizedBox(height: 14),
          if (recs.isEmpty)
            const Notice(
              'No class records',
              'The ERP has no records for this view.',
            ),
          for (final record in recs) ...[
            Tile(
              icon: record.absent ? Icons.close : Icons.check,
              fill: record.absent ? const Color(0xffffeee4) : mint,
              tint: record.absent ? const Color(0xff873f20) : moss,
              title: record.date == null
                  ? 'Date unavailable'
                  : MaterialLocalizations.of(
                      context,
                    ).formatMediumDate(record.date!),
              subtitle: [
                record.absent ? 'Absent' : 'Present',
                if (widget.showSubjects && record.subject.isNotEmpty)
                  record.subject,
                if (record.note.isNotEmpty) record.note,
              ].join(' · '),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}
