import 'package:flutter/material.dart';

import 'design.dart';
import 'erp.dart';
import 'library.dart';

class InternalMarksPage extends StatefulWidget {
  const InternalMarksPage({
    super.key,
    required this.erp,
    required this.demo,
    required this.onSignInAgain,
  });

  static void open(
    BuildContext context,
    Erp erp, {
    required bool demo,
    required Future<void> Function() onSignInAgain,
  }) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => InternalMarksPage(
          erp: erp,
          demo: demo,
          onSignInAgain: onSignInAgain,
        ),
      ),
    );
  }

  final Erp erp;
  final bool demo;
  final Future<void> Function() onSignInAgain;

  @override
  State<InternalMarksPage> createState() => _InternalMarksPageState();
}

class _InternalMarksPageState extends State<InternalMarksPage> {
  List<ExamMarks> _exams = [];
  int _selected = 0;
  bool _loading = false;
  String? _error;
  int? _accessStatus;

  void _openPortal() => openExternal(context, Uri.parse(Erp.examReportUrl));

  Future<void> _signInAgain() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      await widget.onSignInAgain();
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not clear the saved session. Try signing in again.';
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
      _accessStatus = null;
    });
    try {
      final exams = widget.demo ? _sampleExams : await widget.erp.examMarks();
      if (!mounted) return;
      final previousName = _exams.isEmpty ? null : _exams[_selected].name;
      final matching = exams.indexWhere((exam) => exam.name == previousName);
      setState(() {
        _exams = exams;
        _selected = matching < 0 ? 0 : matching;
      });
    } on ErpError catch (error) {
      if (mounted) {
        setState(() {
          if (error.isAccessDenied) {
            _accessStatus = error.status;
            _exams = [];
          }
          _error = error.status == 403
              ? 'AKGEC ERP refused the marks request (HTTP 403). Check your marks on the official dashboard, or sign in again to renew your CampusDesk session.'
              : error.message;
        });
      }
    } on Exception {
      if (mounted) setState(() => _error = 'Could not reach the AKGEC ERP.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final exam = _exams.isEmpty ? null : _exams[_selected];
    final denied = _accessStatus != null;
    final forbidden = _accessStatus == 403;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Internal marks'),
        actions: [
          IconButton(
            tooltip: 'Refresh marks',
            onPressed: _loading || denied ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: StudyBody(
        onRefresh: denied ? null : _refresh,
        children: [
          if (widget.demo) ...[
            const Align(
              alignment: Alignment.centerLeft,
              child: Pill('Sample marks'),
            ),
            const SizedBox(height: 12),
          ],
          if (_loading) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 12),
          ],
          if (_error != null && !_loading) ...[
            Notice(
              'Marks unavailable',
              _error!,
              action: forbidden
                  ? 'Open official ERP'
                  : denied
                  ? 'Sign in again'
                  : 'Retry',
              onAction: forbidden
                  ? _openPortal
                  : denied
                  ? _signInAgain
                  : _refresh,
            ),
            const SizedBox(height: 8),
          ],
          if (exam == null && !_loading && _error == null)
            const Notice(
              'No exam results yet',
              'Published marks will appear here when they are available in the ERP.',
            ),
          if (exam != null) ...[
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (var i = 0; i < _exams.length; i++)
                  ChoiceChip(
                    label: Text(_exams[i].name),
                    selected: _selected == i,
                    onSelected: (_) => setState(() => _selected = i),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            _ExamSummary(exam: exam),
            const SizedBox(height: 20),
            Text('Subjects', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 9),
            if (exam.subjects.isEmpty)
              const Notice(
                'No subject marks',
                'The ERP has only published the exam summary.',
              ),
            for (final subject in exam.subjects) ...[
              _MarkRow(subject: subject),
              const SizedBox(height: 8),
            ],
          ],
          if (forbidden && !_loading)
            TextButton.icon(
              onPressed: _signInAgain,
              icon: const Icon(Icons.login, size: 17),
              label: const Text('Sign in again'),
            ),
          if (!widget.demo && !_loading && !forbidden)
            TextButton.icon(
              onPressed: _openPortal,
              icon: const Icon(Icons.open_in_new, size: 17),
              label: const Text('Open official ERP'),
            ),
        ],
      ),
    );
  }
}

String _mark(double? value) {
  if (value == null) return '—';
  return value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(6).replaceFirst(RegExp(r'0+$'), '');
}

class _ExamSummary extends StatelessWidget {
  const _ExamSummary({required this.exam});

  final ExamMarks exam;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final percent = exam.percent;
    return Spotlight(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Text(
                exam.name,
                style: text.titleMedium?.copyWith(color: heroMuted),
              ),
              if (percent != null)
                Pill('${percent.toStringAsFixed(1)}%', fill: lime),
            ],
          ),
          const SizedBox(height: 14),
          Text.rich(
            TextSpan(
              text: _mark(exam.total),
              children: [
                if (exam.maximum != null)
                  TextSpan(
                    text: ' / ${_mark(exam.maximum)}',
                    style: text.headlineSmall?.copyWith(color: heroMuted),
                  ),
              ],
            ),
            style: text.headlineLarge?.copyWith(color: heroText, fontSize: 42),
          ),
          const SizedBox(height: 5),
          Text(
            'Exam total',
            style: text.bodyMedium?.copyWith(color: heroMuted),
          ),
          if (percent != null) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: (percent / 100).clamp(0.0, 1.0),
                minHeight: 5,
                color: lime,
                backgroundColor: Colors.white24,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MarkRow extends StatelessWidget {
  const _MarkRow({required this.subject});

  final SubjectMark subject;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hasStatus = subject.score == null && subject.status.isNotEmpty;
    final mark = hasStatus ? subject.status : _mark(subject.score);
    return Tile(
      icon: Icons.menu_book_outlined,
      title: subject.name,
      subtitle: [
        if (subject.code.isNotEmpty) subject.code,
        if (subject.score != null && subject.status.isNotEmpty) subject.status,
      ].join(' · '),
      trailing: Pill(
        subject.maximum == null ? mark : '$mark / ${_mark(subject.maximum)}',
        fill: hasStatus ? const Color(0xffffe9d9) : colors.secondaryContainer,
        color: hasStatus
            ? const Color(0xff873f20)
            : colors.onSecondaryContainer,
      ),
    );
  }
}

const _sampleExams = [
  ExamMarks(
    'Sessional Test 1',
    [
      SubjectMark('Data Structures', 'BCS301', 18, 25),
      SubjectMark('Computer Organization', 'BCS302', 21, 25),
      SubjectMark('Discrete Mathematics', 'BCS303', null, 25, status: 'Absent'),
    ],
    total: 39,
    maximum: 75,
  ),
  ExamMarks(
    'Sessional Test 2',
    [
      SubjectMark('Data Structures', 'BCS301', 22, 25),
      SubjectMark('Computer Organization', 'BCS302', 20, 25),
      SubjectMark('Discrete Mathematics', 'BCS303', 19, 25),
    ],
    total: 61,
    maximum: 75,
  ),
  ExamMarks(
    'Pre-University Test',
    [
      SubjectMark('Data Structures', 'BCS301', 54, 70),
      SubjectMark('Computer Organization', 'BCS302', 59, 70),
      SubjectMark('Discrete Mathematics', 'BCS303', 51, 70),
    ],
    total: 164,
    maximum: 210,
  ),
];
