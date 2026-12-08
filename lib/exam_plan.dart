import 'erp.dart';

const questionMinutes = 15;

class ExamPlan {
  const ExamPlan({
    required this.subject,
    required this.start,
    required this.exam,
    required this.minutes,
    required this.questions,
  });

  factory ExamPlan.fromJson(Json row) => ExamPlan(
    subject: row['subject'] as String,
    start: DateTime.parse(row['start'] as String),
    exam: DateTime.parse(row['exam'] as String),
    minutes: row['minutes'] as int,
    questions: List<String>.from(row['questions'] as List),
  );

  final String subject;
  final DateTime start;
  final DateTime exam;
  final int minutes;
  final List<String> questions;

  Json toJson() => {
    'subject': subject,
    'start': start.toIso8601String(),
    'exam': exam.toIso8601String(),
    'minutes': minutes,
    'questions': questions,
  };

  ({Map<DateTime, List<String>> days, List<String> unscheduled}) sessions() {
    final days = <DateTime, List<String>>{};
    final perDay = minutes ~/ questionMinutes;
    var used = 0;
    if (perDay > 0) {
      for (var offset = 0; used < questions.length; offset++) {
        final date = DateTime(start.year, start.month, start.day + offset);
        if (!date.isBefore(exam)) break;
        final remaining = questions.skip(used).take(perDay).toList();
        days[date] = remaining;
        used += remaining.length;
      }
    }
    return (days: days, unscheduled: questions.skip(used).toList());
  }
}

List<String> balancedQuestionOrder(Map<int, List<String>> questionsByUnit) {
  final units = questionsByUnit.keys.toList()..sort();
  final count = questionsByUnit.values.fold<int>(
    0,
    (highest, ids) => ids.length > highest ? ids.length : highest,
  );
  return [
    for (var round = 0; round < count; round++)
      for (final unit in units)
        if (round < questionsByUnit[unit]!.length)
          questionsByUnit[unit]![round],
  ];
}
