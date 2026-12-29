import 'package:flutter/material.dart';

import 'erp.dart';

String _subjectKey(SubjectMark subject) =>
    subject.name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

Json encodeEnteredMarks(ExamMarks exam) => {
  'examName': exam.name,
  'examId': exam.examId,
  'semester': exam.semester,
  'subjects': [
    for (final subject in exam.subjects)
      {
        'subjectName': subject.name,
        'subjectCode': subject.code,
        'score': subject.score,
        'maxScore': subject.maximum,
      },
  ],
};

class EnteredMarksPage extends StatefulWidget {
  const EnteredMarksPage({super.key, required this.exam, this.saved});

  final ExamMarks exam;
  final ExamMarks? saved;

  @override
  State<EnteredMarksPage> createState() => _EnteredMarksPageState();
}

class _EnteredMarksPageState extends State<EnteredMarksPage> {
  final _form = GlobalKey<FormState>();
  late final _subjects = {
    for (final subject in [...widget.exam.subjects, ...?widget.saved?.subjects])
      _subjectKey(subject): subject,
  }.values.toList();
  late final _controllers = [
    for (final subject in _subjects)
      TextEditingController(text: _initialValue(subject)),
  ];

  String _initialValue(SubjectMark subject) {
    for (final saved in widget.saved?.subjects ?? const <SubjectMark>[]) {
      if (_subjectKey(saved) == _subjectKey(subject)) {
        return '${saved.score} / ${saved.maximum}';
      }
    }
    return '';
  }

  (double, double)? _parse(String value) {
    final pieces = value.split('/');
    if (pieces.length != 2) return null;
    final score = double.tryParse(pieces.first.trim());
    final maximum = double.tryParse(pieces.last.trim());
    if (score == null ||
        maximum == null ||
        !score.isFinite ||
        !maximum.isFinite ||
        maximum <= 0 ||
        score < 0 ||
        score > maximum) {
      return null;
    }
    return (score, maximum);
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final exam = widget.exam;
    final subjects = <SubjectMark>[];
    for (var i = 0; i < _subjects.length; i++) {
      final result = _parse(_controllers[i].text);
      if (result == null) continue;
      final subject = _subjects[i];
      subjects.add(
        SubjectMark(subject.name, subject.code, result.$1, result.$2),
      );
    }
    Navigator.of(context).pop(
      ExamMarks(
        exam.name,
        subjects,
        examId: exam.examId,
        semester: exam.semester,
      ),
    );
  }

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Enter marks')),
    body: SafeArea(
      child: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              widget.exam.name,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text(
              'Enter each score as marks / maximum. Leave subjects blank if you do not have a score.',
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < _subjects.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: TextFormField(
                  controller: _controllers[i],
                  decoration: InputDecoration(
                    labelText: _subjects[i].name,
                    hintText: 'Marks / maximum',
                  ),
                  validator: (value) =>
                      value == null ||
                          value.trim().isEmpty ||
                          _parse(value) != null
                      ? null
                      : 'Enter a score up to the maximum.',
                ),
              ),
            FilledButton(onPressed: _save, child: const Text('Save marks')),
          ],
        ),
      ),
    ),
  );
}
