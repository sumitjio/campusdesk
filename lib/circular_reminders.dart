import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'circular.dart';
import 'design.dart';
import 'device_list.dart';
import 'erp.dart';

class CircularReminder {
  const CircularReminder({
    required this.id,
    required this.circular,
    required this.deadline,
    required this.leadMinutes,
    this.scheduled = false,
  });

  factory CircularReminder.fromJson(Json row) => CircularReminder(
    id: row['id'] as String,
    circular: Circular.fromJson(object(row['circular'])),
    deadline: DateTime.fromMillisecondsSinceEpoch(row['deadline'] as int),
    leadMinutes: row['leadMinutes'] as int,
    scheduled: row['scheduled'] == true,
  );

  final String id;
  final Circular circular;
  final DateTime deadline;
  final int leadMinutes;
  final bool scheduled;

  DateTime get alertAt => deadline.subtract(Duration(minutes: leadMinutes));

  Json toJson() => {
    'id': id,
    'circular': circular.toJson(),
    'deadline': deadline.millisecondsSinceEpoch,
    'leadMinutes': leadMinutes,
    'scheduled': scheduled,
  };

  CircularReminder withAlert() => CircularReminder(
    id: id,
    circular: circular,
    deadline: deadline,
    leadMinutes: leadMinutes,
    scheduled: true,
  );
}

class CircularReminders extends DeviceList<CircularReminder> {
  CircularReminders()
    : super(
        'campus_desk_circular_reminders',
        CircularReminder.fromJson,
        (reminder) => reminder.toJson(),
      );

  static const channel = MethodChannel('app.campusdesk/reminders');

  Future<bool> save(CircularReminder reminder) async {
    await ready;
    if (failed) throw StateError('Could not read reminders.');
    final replacesAlert = items.any(
      (item) => item.id == reminder.id && item.scheduled,
    );
    Future<void> keep(CircularReminder value) => update(
      (items) => [...items.where((item) => item.id != value.id), value],
    );
    await keep(reminder);
    try {
      if (replacesAlert) {
        await channel.invokeMethod<void>('cancel', reminder.id);
      }
      final enabled = await channel.invokeMethod<bool>('schedule', {
        'id': reminder.id,
        'title': reminder.circular.title,
        'deadline': reminder.deadline.millisecondsSinceEpoch,
        'at': reminder.alertAt.millisecondsSinceEpoch,
      });
      if (enabled != true) return false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
    try {
      await keep(reminder.withAlert());
    } catch (_) {
      await channel.invokeMethod<void>('cancel', reminder.id);
      rethrow;
    }
    return true;
  }

  Future<void> remove(CircularReminder reminder) async {
    if (reminder.scheduled) {
      await channel.invokeMethod<void>('cancel', reminder.id);
    }
    await update(
      (items) => items.where((item) => item.id != reminder.id).toList(),
    );
  }

  Future<String?> takeOpened() async {
    try {
      return await channel.invokeMethod<String>('takeOpened');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

String _formatMoment(BuildContext context, DateTime date) =>
    '${MaterialLocalizations.of(context).formatFullDate(date)} · ${TimeOfDay.fromDateTime(date).format(context)}';

Future<void> editCircularReminder(
  BuildContext context,
  CircularReminders reminders,
  Circular circular, {
  CircularReminder? existing,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ReminderEditor(
      reminders: reminders,
      circular: circular,
      existing: existing,
    ),
  );
}

class _ReminderEditor extends StatefulWidget {
  const _ReminderEditor({
    required this.reminders,
    required this.circular,
    this.existing,
  });
  final CircularReminders reminders;
  final Circular circular;
  final CircularReminder? existing;
  @override
  State<_ReminderEditor> createState() => _ReminderEditorState();
}

class _ReminderEditorState extends State<_ReminderEditor> {
  late DateTime? day = widget.existing?.deadline;
  late TimeOfDay time = widget.existing == null
      ? const TimeOfDay(hour: 17, minute: 0)
      : TimeOfDay.fromDateTime(widget.existing!.deadline);
  late int lead = widget.existing?.leadMinutes ?? 60;
  bool saving = false;
  String? error;

  Future<void> _save() async {
    final picked = day;
    if (picked == null) {
      setState(() => error = 'Choose the deadline date from the circular.');
      return;
    }
    final entry = CircularReminder(
      id:
          widget.existing?.id ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      circular: widget.circular,
      deadline: DateTime(
        picked.year,
        picked.month,
        picked.day,
        time.hour,
        time.minute,
      ),
      leadMinutes: lead,
    );
    if (!entry.alertAt.isAfter(DateTime.now())) {
      setState(() => error = 'Choose an alert time in the future.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final scheduled = await widget.reminders.save(entry);
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            scheduled
                ? 'Reminder saved.'
                : 'Reminder saved without an alert. Check CampusDesk notification permissions, then edit the reminder to retry.',
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          error = 'Could not save the reminder. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: Text(
        widget.existing == null ? 'Add circular reminder' : 'Edit reminder',
      ),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.circular.title),
            const SizedBox(height: 8),
            const Text(
              'Confirm the deadline in the circular, then choose when to be alerted.',
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              icon: const Icon(Icons.event_outlined),
              label: Text(
                day == null
                    ? 'Choose deadline date'
                    : MaterialLocalizations.of(context).formatMediumDate(day!),
              ),
              onPressed: saving
                  ? null
                  : () async {
                      final now = DateUtils.dateOnly(DateTime.now());
                      final selected = await showDatePicker(
                        context: context,
                        firstDate: now,
                        lastDate: DateTime(now.year + 5, now.month, now.day),
                        initialDate: day != null && !day!.isBefore(now)
                            ? day
                            : now,
                      );
                      if (mounted && selected != null) {
                        setState(() => day = selected);
                      }
                    },
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.schedule),
              label: Text('Deadline time · ${time.format(context)}'),
              onPressed: saving
                  ? null
                  : () async {
                      final selected = await showTimePicker(
                        context: context,
                        initialTime: time,
                      );
                      if (mounted && selected != null) {
                        setState(() => time = selected);
                      }
                    },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              initialValue: lead,
              decoration: const InputDecoration(labelText: 'Alert me'),
              items: const [
                DropdownMenuItem(value: 1440, child: Text('1 day before')),
                DropdownMenuItem(value: 60, child: Text('1 hour before')),
                DropdownMenuItem(value: 0, child: Text('At the deadline')),
              ],
              onChanged: saving ? null : (value) => lead = value!,
            ),
            if (error != null) ...[
              const SizedBox(height: 10),
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: saving ? null : _save,
          child: Text(saving ? 'Saving…' : 'Save reminder'),
        ),
      ],
    ),
  );
}

class CircularRemindersPage extends StatelessWidget {
  const CircularRemindersPage({
    super.key,
    required this.reminders,
    required this.openDocument,
  });
  final CircularReminders reminders;
  final void Function(BuildContext, Circular) openDocument;

  Future<void> _remove(BuildContext context, CircularReminder reminder) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Remove reminder?'),
        content: Text(reminder.circular.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await reminders.remove(reminder);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not remove the reminder.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Circular reminders')),
    body: ListenableBuilder(
      listenable: reminders,
      builder: (context, _) {
        final items = [...reminders.items]
          ..sort((a, b) => a.deadline.compareTo(b.deadline));
        final now = DateTime.now();
        return StudyBody(
          children: [
            if (reminders.loading) const LinearProgressIndicator(),
            if (reminders.failed)
              const Notice(
                'Reminders unavailable',
                'Could not read the saved reminders.',
              )
            else if (!reminders.loading && items.isEmpty)
              const Notice(
                'No reminders yet',
                'Open a circular document and tap Set reminder to save its deadline.',
              ),
            for (final item in items) ...[
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.circular.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text('Due ${_formatMoment(context, item.deadline)}'),
                    const SizedBox(height: 4),
                    Text(
                      item.alertAt.isBefore(now)
                          ? 'Alert time has passed'
                          : item.scheduled
                          ? 'Alert planned for ${_formatMoment(context, item.alertAt)}'
                          : 'No device alert scheduled',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Wrap(
                      spacing: 6,
                      children: [
                        TextButton.icon(
                          onPressed: () => openDocument(context, item.circular),
                          icon: const Icon(Icons.picture_as_pdf_outlined),
                          label: const Text('Open circular'),
                        ),
                        IconButton(
                          tooltip: 'Edit reminder',
                          onPressed: () => editCircularReminder(
                            context,
                            reminders,
                            item.circular,
                            existing: item,
                          ),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        IconButton(
                          tooltip: 'Remove reminder',
                          onPressed: () => _remove(context, item),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ],
                    ),
                  ],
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
