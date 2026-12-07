import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'design.dart';
import 'device_list.dart';
import 'erp.dart';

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
