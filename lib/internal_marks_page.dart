import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'design.dart';
import 'device_list.dart';
import 'entered_marks.dart';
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
  DeviceList<ExamMarks>? _entered;
  bool _savingMarks = false;

  void _marksChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _enterMarks(ExamMarks exam, ExamMarks? saved) async {
    final entered = _entered;
    if (entered == null || _savingMarks) return;
    final result = await Navigator.of(context).push<ExamMarks>(
      MaterialPageRoute(
        builder: (_) => EnteredMarksPage(exam: exam, saved: saved),
      ),
    );
    if (!mounted || result == null) return;
    setState(() => _savingMarks = true);
    try {
      await entered.update(
        (items) => [
          for (final item in items)
            if (item.identity != exam.identity) item,
          if (result.subjects.isNotEmpty)
            ExamMarks.fromJson(encodeEnteredMarks(result)),
        ],
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save marks on this device.')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingMarks = false);
    }
  }

  void _openPortal() {
    Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => const _OfficialMarksPage()));
  }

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
    if (!widget.demo && widget.erp.isSignedIn) {
      final semester =
          widget.erp.student?.value(['semester', 'selectedSemester']) ?? '';
      _entered = DeviceList(
        'campus_entered_marks_${widget.erp.accountId}_$semester',
        ExamMarks.fromJson,
        encodeEnteredMarks,
      )..addListener(_marksChanged);
    }
    _refresh();
  }

  @override
  void dispose() {
    _entered?.dispose();
    super.dispose();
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
      final previous = _exams.isEmpty ? null : _exams[_selected].identity;
      final samePosition =
          _selected < exams.length && exams[_selected].identity == previous;
      final matching = samePosition
          ? _selected
          : exams.indexWhere((exam) => exam.identity == previous);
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
              ? 'AKGEC ERP refused the marks request (HTTP 403). Open the official dashboard here and sign in there if prompted.'
              : error.message;
        });
      }
    } on Exception {
      if (mounted) setState(() => _error = 'Could not reach the AKGEC ERP.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _tabLabel(int index) {
    final exam = _exams[index];
    final label = _examTabLabel(exam.name);
    final similar = _exams.where((other) => _examTabLabel(other.name) == label);
    if (similar.length == 1) return label;
    final semester = exam.semester;
    if (semester.isNotEmpty &&
        similar.where((e) => e.semester == semester).length == 1) {
      return '$label · $semester';
    }
    final position = similar.takeWhile((e) => !identical(e, exam)).length + 1;
    return '$label ($position)';
  }

  @override
  Widget build(BuildContext context) {
    final exam = _exams.isEmpty ? null : _exams[_selected];
    final entered = _entered;
    final saved = exam?.hasInvalidScores == true
        ? entered?.items
              .where((item) => item.identity == exam?.identity)
              .firstOrNull
        : null;
    final displayed = saved ?? exam;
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
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < _exams.length; i++)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        tooltip: _exams[i].name,
                        label: Text(_tabLabel(i)),
                        selected: _selected == i,
                        onSelected: (_) => setState(() => _selected = i),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (exam.hasInvalidScores && saved == null)
              Notice(
                'Scores need verification',
                'The ERP returned inconsistent scores. You can enter the scores from your exam record.',
                action: entered == null ? null : 'Enter marks',
                onAction: entered == null || entered.loading || _savingMarks
                    ? null
                    : () => _enterMarks(exam, saved),
              )
            else if (displayed != null)
              _ExamSummary(exam: displayed),
            if (saved != null) ...[
              const SizedBox(height: 12),
              const Text('Entered by you · Saved on this device'),
              TextButton(
                onPressed: _savingMarks ? null : () => _enterMarks(exam, saved),
                child: const Text('Edit entered marks'),
              ),
            ],
            if (displayed != null && !displayed.hasInvalidScores) ...[
              const SizedBox(height: 20),
              Text(
                'Subjects',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 9),
              if (displayed.subjects.isEmpty)
                const Notice(
                  'No subject marks',
                  'The ERP has only published the exam summary.',
                ),
              for (final subject in displayed.subjects) ...[
                _MarkRow(subject: subject),
                const SizedBox(height: 8),
              ],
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
              icon: const Icon(Icons.school_outlined, size: 17),
              label: const Text('Open official ERP'),
            ),
        ],
      ),
    );
  }
}

class _OfficialMarksPage extends StatefulWidget {
  const _OfficialMarksPage();

  @override
  State<_OfficialMarksPage> createState() => _OfficialMarksPageState();
}

class _OfficialMarksPageState extends State<_OfficialMarksPage> {
  final _controller = WebViewController();
  final _cookies = WebViewCookieManager();
  bool _loading = true;
  bool _failed = false;
  bool _closing = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _clearSession() async {
    await _cookies.clearCookies();
    await _controller.clearLocalStorage();
    await _controller.clearCache();
  }

  Future<void> _open() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      if (!_ready) {
        await _clearSession();
        await _controller.setJavaScriptMode(JavaScriptMode.unrestricted);
        await _controller.setNavigationDelegate(
          NavigationDelegate(
            onNavigationRequest: (request) {
              final uri = Uri.tryParse(request.url);
              return uri != null &&
                      uri.scheme == 'https' &&
                      uri.host == 'erp.akgec.ac.in' &&
                      uri.port == 443 &&
                      uri.userInfo.isEmpty
                  ? NavigationDecision.navigate
                  : NavigationDecision.prevent;
            },
            onPageStarted: (_) {
              if (mounted) setState(() => _loading = true);
            },
            onPageFinished: (_) {
              if (mounted) setState(() => _loading = false);
            },
            onWebResourceError: (error) {
              if (mounted && error.isForMainFrame == true) {
                setState(() {
                  _failed = true;
                  _loading = false;
                });
              }
            },
          ),
        );
        _ready = true;
      }
      if (mounted && !_closing) {
        await _controller.loadRequest(Uri.parse(Erp.examReportUrl));
      }
    } on Exception {
      if (mounted) {
        setState(() {
          _failed = true;
          _loading = false;
        });
      }
    }
  }

  Future<void> _close() async {
    if (_closing) return;
    setState(() => _closing = true);
    try {
      await _controller.loadHtmlString('');
      await _clearSession();
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not clear the ERP browser session.'),
          ),
        );
      }
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _close();
    },
    child: Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: _close),
        title: const Text('AKGEC ERP'),
        actions: [
          IconButton(
            tooltip: 'Open marks dashboard',
            onPressed: _loading || _closing ? null : _open,
            icon: const Icon(Icons.assessment_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            const Text('erp.akgec.ac.in'),
            if (_loading || _closing) const LinearProgressIndicator(),
            Expanded(
              child: _closing
                  ? const SizedBox.shrink()
                  : _failed
                  ? StudyBody(
                      children: [
                        Notice(
                          'ERP page unavailable',
                          'Check your connection and try again.',
                          action: 'Retry',
                          onAction: _open,
                        ),
                        TextButton(
                          onPressed: () => openExternal(
                            context,
                            Uri.parse(Erp.examReportUrl),
                          ),
                          child: const Text('Open in browser'),
                        ),
                      ],
                    )
                  : WebViewWidget(controller: _controller),
            ),
          ],
        ),
      ),
    ),
  );
}

String _mark(double? value) {
  if (value == null) return '—';
  return value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toStringAsFixed(6).replaceFirst(RegExp(r'0+$'), '');
}

String _examTabLabel(String name) => switch (name.trim().toLowerCase()) {
  'sessional test 1' || 'st-1' => 'ST1',
  'sessional test 2' || 'st-2' => 'ST2',
  'pre-university test' || 'pre university test' => 'PUT',
  _ => name,
};

class _ExamSummary extends StatelessWidget {
  const _ExamSummary({required this.exam});

  final ExamMarks exam;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final percent = exam.percent;
    final subjectCount = exam.subjects.length;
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
            subjectCount == 0
                ? 'Exam total'
                : 'Total across $subjectCount ${subjectCount == 1 ? 'subject' : 'subjects'}',
            style: text.bodyMedium?.copyWith(color: heroMuted),
          ),
          if (exam.differsFromErp) ...[
            const SizedBox(height: 8),
            Text(
              'ERP summary ${_mark(exam.erpTotal)} / ${_mark(exam.erpMaximum)}',
              style: text.bodyMedium?.copyWith(color: heroMuted),
            ),
          ],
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasStatus = subject.score == null && subject.status.isNotEmpty;
    final mark = hasStatus ? subject.status : _mark(subject.score);
    final details = [
      if (subject.code.isNotEmpty) subject.code,
      if (subject.score != null && subject.status.isNotEmpty) subject.status,
    ].join(' · ');
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(subject.name, style: theme.textTheme.titleSmall),
                if (details.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    details,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            flex: 2,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(
                subject.maximum == null
                    ? mark
                    : '$mark / ${_mark(subject.maximum)}',
                textAlign: TextAlign.end,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: hasStatus ? colors.error : colors.primary,
                ),
              ),
            ),
          ),
        ],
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
