import 'dart:convert';

import 'package:campus_desk/circular.dart';
import 'package:campus_desk/circular_reminders.dart';
import 'package:campus_desk/erp.dart';
import 'package:campus_desk/main.dart';
import 'package:campus_desk/question_bank.dart';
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
