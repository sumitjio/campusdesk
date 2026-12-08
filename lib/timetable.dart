import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'design.dart';
import 'device_list.dart';
import 'erp.dart';

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

String _percent(double value) => '${value.toStringAsFixed(1)}%';

class ScheduledClass {
  const ScheduledClass({
    required this.id,
    required this.subject,
    required this.code,
    required this.day,
    required this.minute,
    required this.room,
  });

  factory ScheduledClass.fromJson(Json row) => ScheduledClass(
    id: row['id'] as String,
    subject: row['subject'] as String,
    code: row['code'] as String,
    day: row['day'] as int,
    minute: row['minute'] as int,
    room: row['room'] as String,
  );

  final String id;
  final String subject;
  final String code;
  final int day;
  final int minute;
  final String room;

  Json toJson() => {
    'id': id,
    'subject': subject,
    'code': code,
    'day': day,
    'minute': minute,
    'room': room,
  };

  TimeOfDay get time => TimeOfDay(hour: minute ~/ 60, minute: minute % 60);

  DateTime nextStart(DateTime now) {
    final offset = (day - now.weekday) % 7;
    DateTime start(int days) =>
        DateTime(now.year, now.month, now.day + days, time.hour, time.minute);
    final upcoming = start(offset);
    return upcoming.isBefore(now) ? start(offset + 7) : upcoming;
  }

  CourseAttendance? matchingCourse(List<CourseAttendance> courses) {
    String normalize(String text) =>
        text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final key = normalize(code.isEmpty ? subject : code);
    if (key.isEmpty) return null;
    final matches = courses.where(
      (course) => normalize(code.isEmpty ? course.name : course.code) == key,
    );
    return matches.length == 1 ? matches.single : null;
  }

  ({double current, double attended, double missed})? forecastFor(
    List<CourseAttendance> courses,
  ) {
    final course = matchingCourse(courses);
    if (course == null || course.total == 0) return null;
    return (
      current: course.percent,
      attended: course.forecast(1, 0),
      missed: course.forecast(0, 1),
    );
  }
}

DeviceList<ScheduledClass> openTimetable(String scope) => DeviceList(
  'campus_desk_timetable_$scope',
  ScheduledClass.fromJson,
  (slot) => slot.toJson(),
);

const _invitePrefix = 'campusdesk://timetable/v1/';
const _maxInviteLength = 36000;
const _maxSharedClasses = 80;

String timetableInvite(List<ScheduledClass> slots) {
  if (slots.isEmpty || slots.length > _maxSharedClasses) {
    throw const FormatException('Share between 1 and 80 classes at a time.');
  }
  final data = [for (final slot in slots) slot.toJson()..remove('id')];
  final invite =
      '$_invitePrefix${base64Url.encode(utf8.encode(jsonEncode(data)))}';
  readTimetableInvite(invite);
  return invite;
}

List<ScheduledClass> readTimetableInvite(String text) {
  const invalid = FormatException('Paste a valid CampusDesk timetable invite.');
  if (text.length > _maxInviteLength) throw invalid;
  final encoded = RegExp(
    '$_invitePrefix([A-Za-z0-9_=-]+)',
  ).firstMatch(text)?.group(1);
  if (encoded == null) throw invalid;
  final data = jsonDecode(utf8.decode(base64Url.decode(encoded)));
  if (data is! List || data.isEmpty || data.length > _maxSharedClasses) {
    throw invalid;
  }
  return [
    for (final (index, item) in data.indexed)
      switch (item) {
        {
          'subject': String subject,
          'code': String code,
          'room': String room,
          'day': int day,
          'minute': int minute,
        }
            when subject.trim().isNotEmpty &&
                subject.length <= 120 &&
                code.length <= 40 &&
                room.length <= 80 &&
                day >= 1 &&
                day <= 7 &&
                minute >= 0 &&
                minute < 1440 =>
          ScheduledClass(
            id: 'preview-$index',
            subject: subject.trim(),
            code: code.trim(),
            day: day,
            minute: minute,
            room: room.trim(),
          ),
        _ => throw invalid,
      },
  ];
}

List<ScheduledClass> mergeTimetables(
  List<ScheduledClass> saved,
  List<ScheduledClass> imported,
) {
  Object key(ScheduledClass slot) => (
    slot.day,
    slot.minute,
    (slot.code.isEmpty ? slot.subject : slot.code).toLowerCase().replaceAll(
      RegExp(r'[^\p{L}\p{N}]', unicode: true),
      '',
    ),
  );
  final keys = saved.map(key).toSet();
  final stamp = DateTime.now().microsecondsSinceEpoch;
  return [
    ...saved,
    for (final (index, slot) in imported.indexed)
      if (keys.add(key(slot)))
        ScheduledClass(
          id: 'import-$stamp-$index',
          subject: slot.subject,
          code: slot.code,
          day: slot.day,
          minute: slot.minute,
          room: slot.room,
        ),
  ];
}

({ScheduledClass slot, DateTime start})? nextScheduledClass(
  List<ScheduledClass> slots,
  DateTime now,
) {
  ({ScheduledClass slot, DateTime start})? next;
  for (final slot in slots) {
    final start = slot.nextStart(now);
    if (next == null || start.isBefore(next.start)) {
      next = (slot: slot, start: start);
    }
  }
  return next;
}

class NextClassCard extends StatefulWidget {
  const NextClassCard({
    super.key,
    required this.timetable,
    required this.courses,
    required this.syncedAt,
    required this.demo,
  });

  final DeviceList<ScheduledClass> timetable;
  final List<CourseAttendance> courses;
  final DateTime? syncedAt;
  final bool demo;

  @override
  State<NextClassCard> createState() => _NextClassCardState();
}

class _NextClassCardState extends State<NextClassCard>
    with WidgetsBindingObserver {
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock.cancel();
    super.dispose();
  }

  void _openTimetable() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            TimetablePage(timetable: widget.timetable, courses: widget.courses),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.timetable,
    builder: (context, _) {
      final next = nextScheduledClass(widget.timetable.items, DateTime.now());
      if (next == null) {
        return Tile(
          icon: Icons.event_outlined,
          title: 'Timetable',
          subtitle: widget.timetable.loading
              ? 'Loading weekly classes…'
              : 'Add weekly classes to see what’s next',
          trailing: const Icon(Icons.chevron_right),
          onTap: _openTimetable,
        );
      }
      final forecast = next.slot.forecastFor(widget.courses);
      final labels = MaterialLocalizations.of(context);
      final theme = Theme.of(context);
      final synced = widget.syncedAt;
      final syncLabel = synced == null
          ? ''
          : ' · ERP updated ${labels.formatShortDate(synced)} ${TimeOfDay.fromDateTime(synced).format(context)}';
      return Panel(
        onTap: _openTimetable,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.event_available_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                const Expanded(child: Text('Next class')),
                const Icon(Icons.chevron_right),
              ],
            ),
            const SizedBox(height: 10),
            Text(next.slot.subject, style: theme.textTheme.titleLarge),
            Text(
              [
                labels.formatMediumDate(next.start),
                next.slot.time.format(context),
                if (next.slot.room.isNotEmpty) next.slot.room,
              ].join(' · '),
            ),
            const SizedBox(height: 10),
            if (forecast != null) ...[
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Pill('${_percent(forecast.current)} now'),
                  Pill('${_percent(forecast.attended)} if attended'),
                  Pill(
                    '${_percent(forecast.missed)} if missed',
                    fill: forecast.missed < 75
                        ? theme.colorScheme.errorContainer
                        : theme.colorScheme.secondaryContainer,
                    color: forecast.missed < 75
                        ? theme.colorScheme.onErrorContainer
                        : theme.colorScheme.onSecondaryContainer,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                widget.demo
                    ? 'Sample attendance'
                    : 'Forecast for one class$syncLabel',
                style: theme.textTheme.bodySmall,
              ),
            ] else
              Text(
                'Forecast appears when this subject has attendance data.',
                style: theme.textTheme.bodySmall,
              ),
          ],
        ),
      );
    },
  );
}

class TimetablePage extends StatelessWidget {
  const TimetablePage({
    super.key,
    required this.timetable,
    required this.courses,
  });
  final DeviceList<ScheduledClass> timetable;
  final List<CourseAttendance> courses;

  Future<void> _share(BuildContext context) async {
    try {
      final invite = timetableInvite(timetable.items);
      final text =
          'CampusDesk timetable\nPaste this invite in Timetable → Import.\n$invite';
      await const MethodChannel('app.campusdesk/documents').invokeMethod<void>(
        'share',
        {'title': 'CampusDesk timetable', 'text': text},
      );
    } on FormatException catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
    } on Exception {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the share menu.')),
        );
      }
    }
  }

  Future<void> _edit(BuildContext context, [ScheduledClass? slot]) async {
    final updated = await showDialog<ScheduledClass>(
      context: context,
      builder: (_) => _ClassEditor(slot: slot, courses: courses),
    );
    if (updated == null || !context.mounted) return;
    await _save(
      context,
      (items) => [...items.where((s) => s.id != updated.id), updated],
    );
  }

  Future<void> _remove(BuildContext context, ScheduledClass slot) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this class?'),
        content: Text(slot.subject),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (remove == true && context.mounted) {
      await _save(
        context,
        (items) => items.where((s) => s.id != slot.id).toList(),
      );
    }
  }

  Future<void> _save(
    BuildContext context,
    List<ScheduledClass> Function(List<ScheduledClass>) update,
  ) async {
    try {
      await timetable.update(update);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save the timetable.')),
        );
      }
    }
  }

  String _classDetails(BuildContext context, ScheduledClass slot) {
    final schedule = [
      _weekdays[slot.day - 1],
      slot.time.format(context),
      if (slot.room.isNotEmpty) slot.room,
    ].join(' · ');
    final forecast = slot.forecastFor(courses);
    if (forecast == null) return schedule;
    return '$schedule\n${_percent(forecast.attended)} if attended · '
        '${_percent(forecast.missed)} if missed';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Timetable')),
    body: ListenableBuilder(
      listenable: timetable,
      builder: (context, _) {
        final slots = [...timetable.items]
          ..sort(
            (a, b) =>
                (a.day * 1440 + a.minute).compareTo(b.day * 1440 + b.minute),
          );
        return StudyBody(
          children: [
            const Section(
              'Weekly classes',
              subtitle:
                  'Link an ERP subject for a one-class forecast based on its current attendance.',
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: timetable.loading || timetable.failed
                      ? null
                      : () => _edit(context),
                  icon: const Icon(Icons.add),
                  label: const Text('Add class'),
                ),
                OutlinedButton.icon(
                  onPressed: slots.isEmpty ? null : () => _share(context),
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Share'),
                ),
                OutlinedButton.icon(
                  onPressed: timetable.loading || timetable.failed
                      ? null
                      : () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                _TimetableImport(timetable: timetable),
                          ),
                        ),
                  icon: const Icon(Icons.content_paste),
                  label: const Text('Import'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (timetable.loading) const LinearProgressIndicator(),
            if (timetable.failed)
              const Notice(
                'Timetable unavailable',
                'Could not read your saved classes.',
              )
            else if (!timetable.loading && slots.isEmpty)
              const Notice(
                'No classes saved',
                'Add a class to start your weekly timetable.',
              ),
            for (final slot in slots) ...[
              Tile(
                icon: Icons.school_outlined,
                title: slot.subject,
                subtitle: _classDetails(context, slot),
                onTap: () => _edit(context, slot),
                trailing: IconButton(
                  tooltip: 'Remove ${slot.subject}',
                  onPressed: () => _remove(context, slot),
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
              const SizedBox(height: 9),
            ],
          ],
        );
      },
    ),
  );
}

class _TimetableImport extends StatefulWidget {
  const _TimetableImport({required this.timetable});
  final DeviceList<ScheduledClass> timetable;

  @override
  State<_TimetableImport> createState() => _TimetableImportState();
}

class _TimetableImportState extends State<_TimetableImport> {
  final _code = TextEditingController();
  List<ScheduledClass>? _preview;
  String? _error;
  bool _saving = false;

  void _read() {
    try {
      final slots = readTimetableInvite(_code.text);
      setState(() {
        _preview = slots;
        _error = null;
      });
    } on FormatException {
      setState(() {
        _preview = null;
        _error = 'Paste a valid CampusDesk timetable invite.';
      });
    }
  }

  Future<void> _save() async {
    final slots = _preview;
    if (slots == null) return;
    setState(() => _saving = true);
    try {
      var added = 0;
      await widget.timetable.update((saved) {
        final next = mergeTimetables(saved, slots);
        added = next.length - saved.length;
        return next;
      });
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(switch (added) {
            0 => 'These classes are already saved.',
            1 => 'Added one class.',
            _ => 'Added $added classes.',
          }),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save the timetable. Try again.';
        });
      }
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Import timetable')),
    body: StudyBody(
      children: [
        TextField(
          controller: _code,
          maxLines: 3,
          readOnly: _saving,
          onChanged: (_) => setState(() {
            _preview = null;
            _error = null;
          }),
          decoration: const InputDecoration(labelText: 'Paste the invite'),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _saving ? null : _read,
          child: const Text('Preview classes'),
        ),
        if (_error case final message?)
          Text(
            message,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (_preview case final slots?) ...[
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: const Text('Add to my timetable'),
          ),
          const SizedBox(height: 12),
          for (final slot in slots)
            ListTile(
              title: Text(slot.subject),
              subtitle: Text(
                [
                  _weekdays[slot.day - 1],
                  slot.time.format(context),
                  if (slot.room.isNotEmpty) slot.room,
                  if (slot.code.isNotEmpty) slot.code,
                ].join(' · '),
              ),
            ),
        ],
      ],
    ),
  );
}

class _ClassEditor extends StatefulWidget {
  const _ClassEditor({required this.slot, required this.courses});
  final ScheduledClass? slot;
  final List<CourseAttendance> courses;
  @override
  State<_ClassEditor> createState() => _ClassEditorState();
}

class _ClassEditorState extends State<_ClassEditor> {
  final form = GlobalKey<FormState>();
  late final subject = TextEditingController(text: widget.slot?.subject);
  late final room = TextEditingController(text: widget.slot?.room);
  late CourseAttendance? linked = widget.slot?.matchingCourse(widget.courses);
  late String code = widget.slot?.code ?? '';
  late int day = widget.slot?.day ?? DateTime.now().weekday;
  late TimeOfDay time =
      widget.slot?.time ?? const TimeOfDay(hour: 9, minute: 0);

  @override
  void dispose() {
    subject.dispose();
    room.dispose();
    super.dispose();
  }

  void _submit() {
    if (!form.currentState!.validate()) return;
    Navigator.pop(
      context,
      ScheduledClass(
        id: widget.slot?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        subject: subject.text.trim(),
        code: code,
        day: day,
        minute: time.hour * 60 + time.minute,
        room: room.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.slot == null ? 'Add class' : 'Edit class'),
    content: SingleChildScrollView(
      child: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.courses.isNotEmpty) ...[
              DropdownButtonFormField<int>(
                initialValue: linked == null
                    ? -1
                    : widget.courses.indexOf(linked!),
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'ERP subject'),
                items: [
                  const DropdownMenuItem(
                    value: -1,
                    child: Text('Enter manually'),
                  ),
                  for (final (index, course) in widget.courses.indexed)
                    DropdownMenuItem(
                      value: index,
                      child: Text(course.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (index) => setState(() {
                  linked = index == null || index < 0
                      ? null
                      : widget.courses[index];
                  code = linked?.code ?? '';
                  if (linked != null) subject.text = linked!.name;
                }),
              ),
              const SizedBox(height: 12),
            ],
            TextFormField(
              controller: subject,
              readOnly: linked != null,
              maxLength: 80,
              decoration: const InputDecoration(
                labelText: 'Subject name',
                counterText: '',
              ),
              validator: (value) =>
                  value!.trim().isEmpty ? 'Enter a subject' : null,
              onChanged: (_) => code = '',
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: day,
              decoration: const InputDecoration(labelText: 'Day'),
              items: [
                for (final (index, name) in _weekdays.indexed)
                  DropdownMenuItem(value: index + 1, child: Text(name)),
              ],
              onChanged: (value) => day = value!,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: room,
              maxLength: 40,
              decoration: const InputDecoration(
                labelText: 'Room (optional)',
                counterText: '',
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.schedule),
              onPressed: () async {
                final picked = await showTimePicker(
                  context: context,
                  initialTime: time,
                );
                if (picked != null && mounted) setState(() => time = picked);
              },
              label: Text('Starts at ${time.format(context)}'),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Save class')),
    ],
  );
}
