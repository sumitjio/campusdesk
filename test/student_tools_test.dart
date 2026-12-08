import 'dart:convert';

import 'package:campus_desk/attendance_page.dart';
import 'package:campus_desk/circular.dart';
import 'package:campus_desk/circular_reminders.dart';
import 'package:campus_desk/erp.dart';
import 'package:campus_desk/exam_plan.dart';
import 'package:campus_desk/main.dart';
import 'package:campus_desk/question_bank.dart';
import 'package:campus_desk/semester_alerts.dart';
import 'package:campus_desk/timetable.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  tearDown(
    () => messenger.setMockMethodCallHandler(CircularReminders.channel, null),
  );

  test('timetable invites exclude IDs and reject invalid days', () {
    const slot = ScheduledClass(
      id: 'local-id',
      subject: 'Database systems',
      code: 'BCS-501',
      day: 1,
      minute: 600,
      room: 'A 203',
    );
    final invite = timetableInvite([slot]);
    final data =
        jsonDecode(utf8.decode(base64Url.decode(invite.split('/').last)))
            as List<dynamic>;
    expect(data.single, isNot(contains('id')));
    final imported = readTimetableInvite('CampusDesk timetable\n$invite');
    expect(imported.single.room, 'A 203');
    expect(mergeTimetables([slot], imported), [slot]);
    final merged = mergeTimetables([], [...imported, ...imported]);
    expect(merged.single.id, isNot(imported.single.id));
    final bad = base64Url.encode(
      utf8.encode(
        jsonEncode([
          {...slot.toJson(), 'day': 0},
        ]),
      ),
    );
    expect(
      () => readTimetableInvite('campusdesk://timetable/v1/$bad'),
      throwsFormatException,
    );
  });

  testWidgets('import previews shared classes before saving them', (
    tester,
  ) async {
    const slot = ScheduledClass(
      id: 'sender-id',
      subject: 'Web Technology',
      code: 'BCS502',
      day: 2,
      minute: 540,
      room: 'Lab 2',
    );
    final timetable = openTimetable('import_test');
    addTearDown(timetable.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: TimetablePage(timetable: timetable, courses: const []),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), timetableInvite([slot]));
    await tester.tap(find.text('Preview classes'));
    await tester.pumpAndSettle();
    expect(find.text('Web Technology'), findsOneWidget);
    expect(timetable.items, isEmpty);
    await tester.tap(find.text('Add to my timetable'));
    await tester.pumpAndSettle();
    expect(timetable.items.single.code, 'BCS502');
    expect(find.text('Web Technology'), findsOneWidget);
  });

  test(
    'attendance compares identified subjects and distinguishes corrections',
    () {
      CourseAttendance course(int present, int total, {int id = 1}) =>
          CourseAttendance(
            name: 'Database systems',
            code: 'BCS501',
            id: id,
            present: present,
            total: total,
          );
      final baseline = course(9, 12);
      final current = course(9, 13);
      final change = attendanceChanges([baseline], [current]).single;
      expect(change.absences, 1);
      expect(change.attended, 0);
      expect(change.current.toTarget, 3);
      final correction = attendanceChanges([current], [course(10, 13)]).single;
      expect(correction.absences, -1);
      expect(correction.attended, 1);
      expect(attendanceChanges([], [current]), isEmpty);
      expect(attendanceChanges([baseline, baseline], [current]), isEmpty);
      expect(attendanceChanges([baseline], [course(1, 2, id: 2)]), isEmpty);
      expect(attendanceChanges([baseline], [course(0, 0)]), isEmpty);
    },
  );

  test(
    'exam practice covers different units before repeating and respects the exam date',
    () {
      final questions = balancedQuestionOrder({
        3: ['c1'],
        1: ['a1', 'a2'],
        2: ['b1', 'b2'],
      });
      expect(questions, ['a1', 'b1', 'c1', 'a2', 'b2']);
      final plan = ExamPlan(
        subject: 'BAS103',
        start: DateTime(2026, 12, 8),
        exam: DateTime(2026, 12, 10),
        minutes: 30,
        questions: questions,
      );
      final sessions = ExamPlan.fromJson(plan.toJson()).sessions();
      expect(sessions.days, {
        DateTime(2026, 12, 8): ['a1', 'b1'],
        DateTime(2026, 12, 9): ['c1', 'a2'],
      });
      expect(sessions.unscheduled, ['b2']);
    },
  );

  test('semester alert routing accepts AKTU PDFs and rejects other URLs', () async {
    var uri = 'http://fms.aktu.ac.in/Resources/Attachments/Circular/sample.pdf';
    messenger.setMockMethodCallHandler(
      CircularReminders.channel,
      (call) async => {
        'url': uri,
        'title': 'B.Tech 1st semester registration',
        'date': '08-Dec-2026',
      },
    );
    expect((await takeSemesterCircular())?.url, uri);
    uri =
        'https://erp.aktu.ac.in/Resources/Attachments/Circular/sample.pdf?url=https://other.example';
    expect(await takeSemesterCircular(), isNull);
    uri =
        'https://erp.aktu.ac.in.other.example/Resources/Attachments/Circular/sample.pdf';
    expect(await takeSemesterCircular(), isNull);
  });

  test('next class rolls over the week and follows the exact course code', () {
    const monday = ScheduledClass(
      id: '1',
      subject: 'Database systems',
      code: 'BCS-501',
      day: DateTime.monday,
      minute: 600,
      room: '',
    );
    const tuesday = ScheduledClass(
      id: '2',
      subject: 'Web Technology',
      code: '',
      day: DateTime.tuesday,
      minute: 540,
      room: '',
    );
    final now = DateTime(2026, 12, 7, 10, 30);
    expect(monday.nextStart(now), DateTime(2026, 12, 14, 10));
    expect(nextScheduledClass([monday, tuesday], now)?.slot, tuesday);
    const matching = CourseAttendance(
      name: 'Database management system',
      code: 'BCS501',
      id: 2,
      present: 23,
      total: 30,
    );
    expect(monday.matchingCourse([matching]), matching);
    expect(matching.forecast(0, 1), closeTo(74.1935, .0001));
  });

  testWidgets(
    'opening Attendance shows timetable forecasts for a saved class',
    (tester) async {
      final now = DateTime.now();
      final day = now.add(const Duration(days: 1)).weekday;
      final slot = ScheduledClass(
        id: '1',
        subject: 'Data Structures',
        code: 'BCS301',
        day: day,
        minute: 600,
        room: 'A 203',
      );
      FlutterSecureStorage.setMockInitialValues({
        'campus_desk_timetable_demo': jsonEncode([slot.toJson()]),
      });
      await tester.pumpWidget(const CampusDesk());
      await tester.pumpAndSettle();
      final demo = find.text('Explore demo workspace');
      await tester.ensureVisible(demo);
      await tester.pumpAndSettle();
      await tester.tap(demo);
      await tester.pumpAndSettle();
      expect(find.text('Next class'), findsOneWidget);
      expect(find.text('81.8% if missed'), findsOneWidget);
      await tester.tap(find.text('Next class'));
      await tester.pumpAndSettle();
      expect(find.text('Weekly classes'), findsOneWidget);
      expect(find.textContaining('A 203'), findsOneWidget);
      expect(find.textContaining('81.8% if missed'), findsOneWidget);
    },
  );

  testWidgets('unit filtering and solved progress survive reopening the bank', (
    tester,
  ) async {
    Future<void> open() async {
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(home: QuestionBankPage(openPaper: (_, _) async {})),
        );
        await rootBundle.loadString('assets/topic-questions.json');
      });
      await tester.pumpAndSettle();
    }

    await open();
    final unit = find.widgetWithText(ChoiceChip, 'Unit 2');
    await tester.ensureVisible(unit);
    await tester.pumpAndSettle();
    await tester.tap(unit);
    await tester.pumpAndSettle();
    expect(find.text('Eigenvectors'), findsNothing);
    final solved = find.widgetWithText(FilterChip, 'Solved').first;
    await tester.ensureVisible(solved);
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(solved).onSelected, isNotNull);
    await tester.runAsync(() async {
      await tester.tap(solved);
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('1 of 10'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await open();
    expect(find.textContaining('1 of 10'), findsOneWidget);
  });

  testWidgets('a saved exam plan and the question bank share solved progress', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(home: QuestionBankPage(openPaper: (_, _) async {})),
      );
      await rootBundle.loadString('assets/topic-questions.json');
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exam practice plan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose exam date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Create plan'));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(find.text('0 of 10 questions in this plan solved'), findsOneWidget);
    final task = find.byType(Checkbox).first;
    await tester.ensureVisible(task);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(task);
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pumpAndSettle();
    expect(find.text('1 of 10 questions in this plan solved'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      find.textContaining('1 of 10 indexed questions solved'),
      findsOneWidget,
    );
    await tester.tap(find.text('Exam practice plan'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 10 questions in this plan solved'), findsOneWidget);
  });

  testWidgets('tapping a circular notification opens its linked document', (
    tester,
  ) async {
    final reminder = CircularReminder(
      id: '456',
      circular: const Circular('Linked circular', 'Exams', '', null),
      deadline: DateTime(2027, 1, 15, 17),
      leadMinutes: 60,
      scheduled: true,
    );
    FlutterSecureStorage.setMockInitialValues({
      'campus_desk_circular_reminders': jsonEncode([reminder.toJson()]),
    });
    messenger.setMockMethodCallHandler(
      CircularReminders.channel,
      (call) async => call.method == 'takeOpened' ? reminder.id : null,
    );
    await tester.pumpWidget(const CampusDesk());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Circular document'), findsOneWidget);
    expect(find.text('Linked circular'), findsOneWidget);
  });

  test(
    'circular reminders keep their source with or without OS permission',
    () async {
      final calls = <MethodCall>[];
      var allowed = false;
      messenger.setMockMethodCallHandler(CircularReminders.channel, (
        call,
      ) async {
        calls.add(call);
        return call.method == 'schedule' ? allowed : null;
      });
      final reminders = CircularReminders();
      final reminder = CircularReminder(
        id: '123',
        circular: const Circular(
          'Exam notice',
          'Exams',
          '',
          'https://aktu.ac.in/notice.pdf',
        ),
        deadline: DateTime.now().add(const Duration(days: 2)),
        leadMinutes: 60,
      );
      expect(await reminders.save(reminder), isFalse);
      expect(reminders.items.single.circular.url, reminder.circular.url);
      expect(reminders.items.single.scheduled, isFalse);
      allowed = true;
      expect(await reminders.save(reminder), isTrue);
      expect(
        calls.last.arguments['at'],
        reminder.alertAt.millisecondsSinceEpoch,
      );
      reminders.dispose();
      final restored = CircularReminders();
      await restored.ready;
      expect(restored.items.single.scheduled, isTrue);
      await restored.remove(restored.items.single);
      expect(calls.last.method, 'cancel');
      expect(restored.items, isEmpty);
      restored.dispose();
    },
  );
}
