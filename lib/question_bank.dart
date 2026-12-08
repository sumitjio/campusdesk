import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'design.dart';
import 'device_list.dart';
import 'erp.dart';
import 'exam_plan.dart';

class _Question {
  _Question(Json question, Json paper)
    : id = '${question['paper']}-${question['ref']}',
      subject = paper['subject'] as String,
      code = paper['code'] as String,
      session = paper['session'] as String,
      unit = question['unit'] as int,
      reference = question['ref'] as String,
      topic = question['topic'] as String,
      prompt = question['prompt'] as String,
      source = Uri.parse(
        paper['url'] as String,
      ).replace(fragment: 'page=${question['page']}');

  final String id, subject, code, session, reference, topic, prompt;
  final int unit;
  final Uri source;
}

class QuestionBankPage extends StatefulWidget {
  const QuestionBankPage({super.key, required this.openPaper});
  final Future<void> Function(BuildContext, Uri) openPaper;

  @override
  State<QuestionBankPage> createState() => _QuestionBankPageState();
}

class _QuestionBankPageState extends State<QuestionBankPage> {
  final solved = DeviceList<String>(
    'campus_desk_solved_questions',
    (row) => row['id'] as String,
    (id) => {'id': id},
  );
  final plans = DeviceList<ExamPlan>(
    'campus_desk_exam_plans',
    ExamPlan.fromJson,
    (plan) => plan.toJson(),
  );
  late final Future<List<_Question>> catalog = _load();
  String? subject;
  int? unit;
  bool unsolvedOnly = false;

  static Future<List<_Question>> _load() async {
    final data = object(
      jsonDecode(await rootBundle.loadString('assets/topic-questions.json')),
    );
    final papers = object(data['papers']);
    return rows(
      data['questions'],
    ).map((row) => _Question(row, object(papers[row['paper']]))).toList();
  }

  Future<void> _change(String id, bool checked) async {
    try {
      await solved.update(
        (items) => [...items.where((item) => item != id), if (checked) id],
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save your progress.')),
        );
      }
    }
  }

  @override
  void dispose() {
    plans.dispose();
    solved.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Topic-wise past questions')),
    body: FutureBuilder(
      future: catalog,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const StudyBody(
            children: [
              Notice(
                'Questions unavailable',
                'Could not open the bundled question index.',
              ),
            ],
          );
        }
        final questions = snapshot.data;
        if (questions == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (questions.isEmpty) {
          return const StudyBody(
            children: [
              Notice('No indexed questions', 'The topic index is empty.'),
            ],
          );
        }
        final subjects = {
          for (final question in questions) question.code: question.subject,
        };
        final active = subject ?? subjects.keys.first;
        final available = questions
            .where((item) => item.code == active)
            .toList();
        final units = available.map((item) => item.unit).toSet().toList()
          ..sort();
        return ListenableBuilder(
          listenable: solved,
          builder: (context, _) {
            final solvedIds = solved.items.toSet();
            final progress = available
                .where((q) => solvedIds.contains(q.id))
                .length;
            final visible = available
                .where(
                  (q) =>
                      (unit == null || q.unit == unit) &&
                      (!unsolvedOnly || !solvedIds.contains(q.id)),
                )
                .toList();
            return StudyBody(
              children: [
                Section(
                  subjects[active]!,
                  subtitle:
                      '$active · $progress of ${available.length} indexed questions solved',
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => _ExamPlanPage(
                          subject: active,
                          questions: available,
                          solved: solved,
                          plans: plans,
                          openPaper: widget.openPaper,
                          change: _change,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: const Text('Exam practice plan'),
                  ),
                ),
                const SizedBox(height: 12),
                if (subjects.length > 1) ...[
                  DropdownButtonFormField<String>(
                    initialValue: active,
                    decoration: const InputDecoration(labelText: 'Subject'),
                    items: [
                      for (final entry in subjects.entries)
                        DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ),
                    ],
                    onChanged: (value) => setState(() {
                      subject = value;
                      unit = null;
                    }),
                  ),
                  const SizedBox(height: 10),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('All units'),
                      selected: unit == null,
                      onSelected: (_) => setState(() => unit = null),
                    ),
                    for (final number in units)
                      ChoiceChip(
                        label: Text('Unit $number'),
                        selected: unit == number,
                        onSelected: (_) => setState(() => unit = number),
                      ),
                    FilterChip(
                      label: const Text('Unsolved only'),
                      selected: unsolvedOnly,
                      onSelected: (value) =>
                          setState(() => unsolvedOnly = value),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (solved.failed)
                  const Notice(
                    'Progress unavailable',
                    'You can still browse the question index and open exam papers.',
                  ),
                if (visible.isEmpty)
                  const Notice(
                    'No matching questions',
                    'Try another unit or show completed questions.',
                  ),
                for (final question in visible) ...[
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          question.topic,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Unit ${question.unit} · ${question.session} · Question ${question.reference}',
                        ),
                        const SizedBox(height: 8),
                        Text(question.prompt),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 10,
                          runSpacing: 4,
                          children: [
                            TextButton.icon(
                              onPressed: () =>
                                  widget.openPaper(context, question.source),
                              icon: const Icon(Icons.open_in_new, size: 17),
                              label: const Text('Open exam paper'),
                            ),
                            FilterChip(
                              label: const Text('Solved'),
                              selected: solvedIds.contains(question.id),
                              onSelected: solved.loading || solved.failed
                                  ? null
                                  : (yes) => _change(question.id, yes),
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
        );
      },
    ),
  );
}

class _ExamPlanPage extends StatefulWidget {
  const _ExamPlanPage({
    required this.subject,
    required this.questions,
    required this.solved,
    required this.plans,
    required this.openPaper,
    required this.change,
  });

  final String subject;
  final List<_Question> questions;
  final DeviceList<String> solved;
  final DeviceList<ExamPlan> plans;
  final Future<void> Function(BuildContext, Uri) openPaper;
  final Future<void> Function(String, bool) change;

  @override
  State<_ExamPlanPage> createState() => _ExamPlanPageState();
}

class _ExamPlanPageState extends State<_ExamPlanPage> {
  static const _durations = [15, 30, 45, 60, 75, 90, 120, 150, 180];
  late final _listenable = Listenable.merge([widget.solved, widget.plans]);
  late final _questions = {
    for (final question in widget.questions) question.id: question,
  };
  DateTime? _exam;
  int _minutes = 30;
  bool _editing = false;
  bool _saving = false;
  String? _error;

  Future<void> _chooseDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final first = DateTime(today.year, today.month, today.day + 1);
    final last = DateTime(today.year + 2, today.month, today.day);
    final current = _exam;
    final selected = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: last,
      initialDate:
          current != null && !current.isBefore(first) && !current.isAfter(last)
          ? current
          : first,
    );
    if (mounted && selected != null) setState(() => _exam = selected);
  }

  Future<void> _save() async {
    final start = DateUtils.dateOnly(DateTime.now());
    final exam = _exam;
    if (exam == null || !exam.isAfter(start)) {
      setState(() => _error = 'Choose an exam date after today.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final solved = widget.solved.items.toSet();
    final byUnit = <int, List<String>>{};
    for (final question in widget.questions) {
      if (!solved.contains(question.id)) {
        (byUnit[question.unit] ??= []).add(question.id);
      }
    }
    final plan = ExamPlan(
      subject: widget.subject,
      start: start,
      exam: exam,
      minutes: _minutes,
      questions: balancedQuestionOrder(byUnit),
    );
    try {
      await widget.plans.update(
        (current) => [
          ...current.where((item) => item.subject != widget.subject),
          plan,
        ],
      );
      _editing = false;
    } on Exception {
      _error = 'Could not save the exam plan. Try again.';
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _task(_Question question, Set<String> solved) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(question.topic),
    subtitle: Text(
      'Unit ${question.unit} · ${question.session} · Q${question.reference}\n${question.prompt}',
    ),
    leading: Checkbox(
      semanticLabel: 'Solved ${question.topic}',
      value: solved.contains(question.id),
      onChanged: widget.solved.failed
          ? null
          : (checked) => widget.change(question.id, checked == true),
    ),
    trailing: IconButton(
      tooltip: 'Open exam paper',
      onPressed: () => widget.openPaper(context, question.source),
      icon: const Icon(Icons.open_in_new, size: 20),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Exam practice plan')),
    body: ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        final plans = widget.plans;
        final plan = plans.items
            .where((item) => item.subject == widget.subject)
            .firstOrNull;
        final local = MaterialLocalizations.of(context);
        final today = DateUtils.dateOnly(DateTime.now());
        final exam = _exam;
        final solved = widget.solved.items.toSet();
        final sessions = plan?.sessions();
        final completed = plan?.questions.where(solved.contains).length ?? 0;
        return StudyBody(
          children: [
            Section(widget.questions.first.subject, subtitle: widget.subject),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => widget.openPaper(
                  context,
                  Uri.https('aktu.ac.in', '/syllabus.html'),
                ),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Official AKTU syllabus'),
              ),
            ),
            const SizedBox(height: 8),
            if (plans.loading || widget.solved.loading)
              const LinearProgressIndicator()
            else if (plans.failed || widget.solved.failed)
              const Notice(
                'Plan unavailable',
                'Could not read your saved plan or question progress.',
              )
            else if (plan == null || _editing) ...[
              const Text(
                'The plan sets aside about 15 minutes per indexed question and covers one question per unit before adding more from the same unit.',
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _saving ? null : _chooseDate,
                icon: const Icon(Icons.event_outlined),
                label: Text(
                  exam == null
                      ? 'Choose exam date'
                      : local.formatMediumDate(exam),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: _minutes,
                decoration: const InputDecoration(
                  labelText: 'Available practice time each day',
                ),
                items: [
                  for (final minutes in _durations)
                    DropdownMenuItem(
                      value: minutes,
                      child: Text('$minutes minutes'),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _minutes = value!),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(
                  plan == null ? 'Create plan' : 'Rebuild plan from today',
                ),
              ),
              if (plan != null)
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => setState(() {
                          _editing = false;
                          _error = null;
                        }),
                  child: const Text('Cancel'),
                ),
            ] else ...[
              Text(
                'Exam ${local.formatMediumDate(plan.exam)} · ${plan.minutes} min/day',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                '$completed of ${plan.questions.length} questions in this plan solved',
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() {
                    _exam = plan.exam;
                    _minutes = plan.minutes;
                    _editing = true;
                  }),
                  icon: const Icon(Icons.edit_calendar_outlined),
                  label: const Text('Edit plan'),
                ),
              ),
              if (plan.questions.isEmpty)
                const Notice(
                  'Practice complete',
                  'All indexed questions for this subject are marked solved.',
                ),
              for (final entry in sessions!.days.entries) ...[
                const SizedBox(height: 9),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${local.formatFullDate(entry.key)} · ${entry.value.length * questionMinutes} min',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (entry.key.isBefore(today) &&
                          entry.value.any((id) => !solved.contains(id)))
                        const Text('Unfinished session'),
                      for (final id in entry.value)
                        if (_questions[id] case final question?)
                          _task(question, solved),
                    ],
                  ),
                ),
              ],
              if (sessions.unscheduled.isNotEmpty) ...[
                const SizedBox(height: 12),
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Extra practice',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const Text(
                        'These questions did not fit in the time available before the exam.',
                      ),
                      for (final id in sessions.unscheduled)
                        if (_questions[id] case final question?)
                          _task(question, solved),
                    ],
                  ),
                ),
              ],
            ],
            if (_error case final message?) Text(message),
          ],
        );
      },
    ),
  );
}
