import 'package:flutter/material.dart';

import 'circular.dart';
import 'circular_reminders.dart';
import 'design.dart';

Future<Circular?> takeSemesterCircular() async {
  try {
    final data = await CircularReminders.channel
        .invokeMapMethod<String, String>('takeSemesterCircular');
    if (data == null) return null;
    final uri = Uri.tryParse(data['url'] ?? '');
    if (uri == null ||
        !((uri.scheme == 'https' && uri.host == 'erp.aktu.ac.in') ||
            (const ['http', 'https'].contains(uri.scheme) &&
                uri.host == 'fms.aktu.ac.in')) ||
        uri.userInfo.isNotEmpty ||
        uri.hasPort ||
        uri.hasQuery ||
        uri.hasFragment ||
        !RegExp(
          r'^/Resources/Attachments/Circular/[A-Za-z0-9._-]+\.pdf$',
          caseSensitive: false,
        ).hasMatch(uri.path)) {
      return null;
    }
    return Circular.fromJson(data);
  } on Exception {
    return null;
  }
}

class SemesterAlertsPage extends StatefulWidget {
  const SemesterAlertsPage({super.key});

  @override
  State<SemesterAlertsPage> createState() => _SemesterAlertsPageState();
}

class _SemesterAlertsPageState extends State<SemesterAlertsPage> {
  static const _branches = {
    'all': 'General B.Tech notices',
    'CSE': 'Computer Science and Engineering',
    'CSIT': 'Computer Science and Information Technology',
    'IT': 'Information Technology',
    'ECE': 'Electronics and Communication Engineering',
    'EEE': 'Electrical and Electronics Engineering',
    'ME': 'Mechanical Engineering',
    'CE': 'Civil Engineering',
    'AIML': 'Artificial Intelligence and Machine Learning',
    'DS': 'Data Science',
  };
  int _semester = 1;
  String _branch = 'all';
  bool _enabled = false;
  bool _busy = true;
  bool _loaded = false;
  DateTime? _lastChecked;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final saved = await CircularReminders.channel
          .invokeMapMethod<String, Object?>('semesterConfig');
      if (!mounted || saved == null) return;
      _semester = saved['semester'] as int;
      _branch = saved['branch'] as String;
      _enabled = saved['enabled'] == true;
      final checked = saved['lastChecked'] as int? ?? 0;
      _lastChecked = checked > 0
          ? DateTime.fromMillisecondsSinceEpoch(checked)
          : null;
      _loaded = true;
      if (saved['available'] == false) {
        _message =
            'Allow Semester circulars in Android notification settings to receive alerts.';
      }
    } on Exception {
      _message = 'Could not load automatic alerts.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(bool enabled) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final saved = await CircularReminders.channel.invokeMethod<bool>(
        'setSemesterConfig',
        {'enabled': enabled, 'semester': _semester, 'branch': _branch},
      );
      if (!mounted) return;
      if (saved == true) {
        _enabled = enabled;
        _lastChecked = null;
        _message = enabled
            ? 'Semester alerts are on.'
            : 'Semester alerts are off.';
      } else {
        _message =
            'Could not enable alerts. Check Android notification permissions and try again.';
      }
    } on Exception {
      _message = 'Could not save automatic alerts. Try again.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Semester alerts')),
    body: StudyBody(
      children: [
        const Section(
          'Follow your semester',
          subtitle:
              'Android checks the public AKTU feed in the background. Alerts include notices that name your B.Tech semester in the title.',
        ),
        const SizedBox(height: 14),
        if (_loaded) ...[
          DropdownButtonFormField<int>(
            initialValue: _semester,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'B.Tech semester'),
            items: [
              for (var n = 1; n <= 8; n++)
                DropdownMenuItem(value: n, child: Text('Semester $n')),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() => _semester = value!),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _branch,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Branch'),
            items: [
              for (final branch in _branches.entries)
                DropdownMenuItem(
                  value: branch.key,
                  child: Text(branch.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() => _branch = value!),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _busy ? null : () => _save(true),
            icon: const Icon(Icons.notifications_active_outlined),
            label: Text(_enabled ? 'Save alert settings' : 'Enable alerts'),
          ),
          if (_enabled)
            TextButton(
              onPressed: _busy ? null : () => _save(false),
              child: const Text('Turn off alerts'),
            ),
          const SizedBox(height: 10),
          const Text(
            'Only new matches after the first check trigger an alert. Open the PDF to confirm dates and instructions.',
          ),
          if (_lastChecked case final date?)
            Text(
              'Last checked ${MaterialLocalizations.of(context).formatMediumDate(date)} at ${TimeOfDay.fromDateTime(date).format(context)}',
            ),
        ],
        if (_busy) const LinearProgressIndicator(),
        if (_message case final message?) ...[
          const SizedBox(height: 12),
          Text(message),
        ],
      ],
    ),
  );
}
