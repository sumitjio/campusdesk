import 'dart:convert';

import 'package:campus_desk/circulars.dart';
import 'package:campus_desk/design.dart';
import 'package:campus_desk/erp.dart';
import 'package:campus_desk/internal_marks_page.dart';
import 'package:campus_desk/library.dart';
import 'package:campus_desk/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('entered marks persist separately from inconsistent ERP marks', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final erp = Erp(
      client: MockClient((request) async {
        if (request.url.path == '/Token') {
          return http.Response(
            '{"access_token":"test-session","X-UserId":"44"}',
            200,
          );
        }
        if (request.url.path != '/api/StudentExamDashboard/GetDashboardData') {
          return http.Response('{}', 200);
        }
        return http.Response(
          jsonEncode({
            'exams': [
              {
                'examName': 'ST-1',
                'subjects': [
                  for (final name in [
                    'Web Technology',
                    'Algorithms',
                    'Web Technology',
                  ])
                    {'subjectName': name, 'score': 11, 'maxScore': 25},
                ],
              },
            ],
          }),
          200,
        );
      }),
    );
    await erp.signIn('student', 'test-password', remember: false);

    Widget page() => MaterialApp(
      home: InternalMarksPage(
        erp: erp,
        demo: false,
        onSignInAgain: erp.signOut,
      ),
    );
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enter marks'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNWidgets(2));
    await tester.enterText(find.byType(TextFormField).first, '26/25');
    await tester.tap(find.text('Save marks'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a score up to the maximum.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, '21/25');
    await tester.tap(find.text('Save marks'));
    await tester.pumpAndSettle();
    expect(find.text('Entered by you · Saved on this device'), findsOneWidget);
    expect(find.text('21 / 25'), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(find.text('21 / 25'), findsNWidgets(2));
  });

  test(
    'repeated ST1 values and impossible scores cannot become exam totals',
    () {
      final repeated = ExamMarks.fromJson({
        'examName': 'ST-1',
        'totalScore': 165,
        'totalMaxScore': 375,
        'subjects': [
          for (final name in ['Web Technology', 'Algorithms', 'Web Technology'])
            {'subjectName': name, 'score': 11, 'maxScore': 25},
        ],
      });
      expect(repeated.hasInvalidScores, isTrue);
      expect(repeated.total, isNull);
      expect(repeated.percent, isNull);
      final invalid = ExamMarks.fromJson({
        'subjects': [
          {'score': 11, 'maxScore': 10},
        ],
      });
      expect(invalid.hasInvalidScores, isTrue);
      expect(
        SubjectMark.fromJson({'score': 11, 'isAbsent': true}).score,
        isNull,
      );
      final valid = ExamMarks.fromJson({
        'subjects': [
          for (final name in ['Web Technology', 'Algorithms', 'Databases'])
            {'subjectName': name, 'score': 21, 'maxScore': 25},
        ],
      });
      expect(valid.total, 63);
    },
  );

  test(
    'complete subject marks retain a separate ERP summary when totals differ',
    () {
      final exam = ExamMarks.fromJson({
        'totalScore': 53,
        'totalMaxScore': 100,
        'subjects': [
          for (final score in [15, 21, 15, 'AB,PC', 17, 0])
            {
              'score': score,
              'maxScore': 25,
              'status': score == 0 ? 'AB,PC' : 'Published',
            },
        ],
      });
      expect(exam.total, 68);
      expect(exam.maximum, 150);
      expect(exam.percent, closeTo(45.3333, 0.0001));
      expect(exam.erpTotal, 53);
      expect(exam.erpMaximum, 100);
      expect(exam.differsFromErp, isTrue);
      expect(exam.subjects[1].score, 21);
      expect(exam.subjects.last.status, 'AB,PC');
      expect(exam.subjects.last.score, isNull);
      final partial = ExamMarks.fromJson({
        'totalScore': 44,
        'totalMaxScore': 50,
        'subjects': [
          {'score': 20, 'maxScore': 25},
          {'status': 'Pending', 'maxScore': 25},
        ],
      });
      expect(partial.total, 44);
      expect(partial.maximum, 50);
      expect(partial.differsFromErp, isFalse);
    },
  );

  test(
    'ERP internal marks request only the signed-in student dashboard',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final erp = Erp(
        client: MockClient((request) async {
          final uri = request.url;
          switch (uri.path) {
            case '/Token':
              return http.Response(
                '{"access_token":"test-session","X-UserId":"44"}',
                200,
              );
            case '/api/User':
            case '/api/User/GetByUserId/44':
              return http.Response('{}', 200);
            case '/api/StudentExamDashboard/GetDashboardData':
              expect(request.method, 'GET');
              expect(request.followRedirects, isFalse);
              expect(uri.queryParameters, {'studentUserId': '44'});
              expect(request.headers['authorization'], 'Bearer test-session');
              return http.Response(
                jsonEncode({
                  'Exams': [
                    {
                      'ExamName': 'Sessional Test 1',
                      'TotalScore': '15.5',
                      'TotalMaxScore': 50,
                      'Subjects': [
                        {
                          'SubjectName': 'Algorithms',
                          'SubjectCode': 'CS1',
                          'Score': 15.5,
                          'MaxScore': 25,
                        },
                        {
                          'subjectName': 'Databases',
                          'score': 'AB,PC',
                          'maxScore': '25',
                        },
                      ],
                    },
                  ],
                }),
                200,
              );
            default:
              throw StateError('Unexpected test route');
          }
        }),
      );
      await erp.signIn('test-student', 'test-password', remember: false);
      final exam = (await erp.examMarks()).single;
      expect(exam.percent, 31);
      expect(exam.subjects.first.code, 'CS1');
      expect(exam.subjects.first.score, 15.5);
      expect(exam.subjects.last.score, isNull);
      expect(exam.subjects.last.status, 'AB,PC');
    },
  );

  testWidgets('refresh keeps the selected PUT when exam order changes', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    var firstLoad = true;
    final erp = Erp(
      client: MockClient((request) async {
        if (request.url.path == '/Token') {
          return http.Response(
            '{"access_token":"test-session","X-UserId":"44"}',
            200,
          );
        }
        if (request.url.path != '/api/StudentExamDashboard/GetDashboardData') {
          return http.Response('{}', 200);
        }
        final semesters = firstLoad ? [3, 5] : [5, 3];
        firstLoad = false;
        return http.Response(
          jsonEncode({
            'exams': [
              for (final semester in semesters)
                {
                  'examName': 'Pre-University Test',
                  'semester': semester,
                  'subjects': [
                    {
                      'subjectName': 'Algorithms',
                      'score': semester == 3 ? 11 : 58,
                      'maxScore': 70,
                    },
                  ],
                },
            ],
          }),
          200,
        );
      }),
    );
    await erp.signIn('student', 'test-password', remember: false);
    await tester.pumpWidget(
      MaterialApp(
        home: InternalMarksPage(
          erp: erp,
          demo: false,
          onSignInAgain: erp.signOut,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('PUT · 5'));
    await tester.pumpAndSettle();
    expect(find.text('58 / 70'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Refresh marks'));
    await tester.pumpAndSettle();
    expect(find.text('58 / 70'), findsNWidgets(2));
  });

  testWidgets(
    'a denied marks request offers the portal and explicit session renewal',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      var marksRequests = 0;
      final erp = Erp(
        client: MockClient((request) async {
          if (request.url.path == '/Token') {
            return http.Response(
              '{"access_token":"test-session","X-UserId":"44"}',
              200,
            );
          }
          if (request.url.path ==
              '/api/StudentExamDashboard/GetDashboardData') {
            marksRequests++;
            return http.Response('', 403);
          }
          if (request.url.path == '/api/User' ||
              request.url.path == '/api/User/GetByUserId/44') {
            return http.Response('{}', 200);
          }
          throw StateError('Unexpected test route');
        }),
      );
      await erp.signIn('student', 'test-password', remember: false);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => InternalMarksPage.open(
                context,
                erp,
                demo: false,
                onSignInAgain: erp.signOut,
              ),
              child: const Text('Marks'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Marks'));
      await tester.pumpAndSettle();
      expect(find.textContaining('HTTP 403'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(find.text('Open official ERP'), findsOneWidget);
      expect(marksRequests, 1);
      expect(erp.isSignedIn, isTrue);
      await tester.tap(find.text('Sign in again'));
      await tester.pumpAndSettle();
      expect(erp.isSignedIn, isFalse);
      expect(find.text('Marks'), findsOneWidget);
    },
  );

  testWidgets('Internal marks opens in the app and switches exams', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const CampusDesk());
    await tester.pumpAndSettle();
    final demo = find.text('Explore demo workspace');
    await tester.ensureVisible(demo);
    await tester.pumpAndSettle();
    await tester.tap(demo);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Plus'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Internal marks'));
    await tester.pumpAndSettle();
    expect(find.text('Sample marks'), findsOneWidget);
    expect(find.text('52.0%'), findsOneWidget);
    expect(find.text('Total across 3 subjects'), findsOneWidget);
    expect(find.text('Absent / 25'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'ST2'));
    await tester.pumpAndSettle();
    expect(find.text('Sessional Test 2'), findsOneWidget);
    expect(find.text('81.3%'), findsOneWidget);
    expect(find.text('Absent / 25'), findsNothing);
  });

  testWidgets('demo opens attendance, history and predictor', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const CampusDesk());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Explore demo workspace'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Explore demo workspace'));
    await tester.pumpAndSettle();
    expect(find.text('Overall attendance'), findsOneWidget);
    expect(find.text('Hi, Aarav.'), findsNothing);
    expect(find.text('78.6%'), findsOneWidget);
    await tester.ensureVisible(find.text('Data Structures'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Data Structures'));
    await tester.pumpAndSettle();
    expect(find.text('84.4%'), findsNWidgets(2));
    final increase = find.byTooltip('Increase Future classes missed');
    await tester.ensureVisible(increase);
    await tester.pumpAndSettle();
    await tester.tap(increase);
    await tester.pumpAndSettle();
    expect(find.text('81.8%'), findsOneWidget);
    await tester.ensureVisible(find.text('Daily attendance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Daily attendance'));
    await tester.pumpAndSettle();
    expect(find.text('Absent'), findsOneWidget);
    await tester.tap(find.text('Extra classes'));
    await tester.pumpAndSettle();
    expect(find.text('No class records'), findsOneWidget);
  });

  testWidgets('Attendance week navigation and theme persist across restarts', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'campus_desk_theme': 'light'});
    await tester.pumpWidget(const CampusDesk());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Explore demo workspace'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Explore demo workspace'));
    await tester.pumpAndSettle();

    final planner = find.text('Plan');
    await tester.ensureVisible(planner);
    await tester.pumpAndSettle();
    await tester.tap(planner);
    await tester.pumpAndSettle();
    expect(find.text('Attendance plan'), findsOneWidget);
    expect(find.text('Projected attendance'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    final previous = find.byTooltip('Previous week');
    await tester.ensureVisible(previous);
    await tester.pumpAndSettle();
    await tester.tap(previous);
    await tester.pumpAndSettle();
    expect(find.text('No regular classes recorded this week.'), findsOneWidget);
    await tester.tap(find.byTooltip('Next week'));
    await tester.pumpAndSettle();
    final weekDetails = find.byTooltip('View week details');
    await tester.ensureVisible(weekDetails);
    await tester.pumpAndSettle();
    await tester.tap(weekDetails);
    await tester.pumpAndSettle();
    expect(find.text('Week details'), findsOneWidget);
    expect(find.text('Absent · Data Structures'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Switch to dark theme'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Switch to light theme'), findsOneWidget);
    expect(
      Theme.of(tester.element(find.byType(NavigationBar))).brightness,
      Brightness.dark,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const CampusDesk());
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.byType(SignIn))).brightness,
      Brightness.dark,
    );
  });

  testWidgets('Plus opens the library, contact details, and sign-out prompt', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const CampusDesk());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Explore demo workspace'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Explore demo workspace'));
    await tester.pumpAndSettle();

    final plus = find.widgetWithText(NavigationDestination, 'Plus');
    await tester.tap(plus);
    await tester.pumpAndSettle();
    for (final title in [
      'Internal marks',
      'Study Material & Quantums',
      'AKTU Result',
      'Faculty Feedback',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    await tester.tap(find.text('Study Material & Quantums'));
    await tester.pumpAndSettle();
    expect(find.text('Study library'), findsOneWidget);

    await tester.tap(plus);
    await tester.pumpAndSettle();
    final about = find.text('Contact & About');
    await tester.ensureVisible(about);
    await tester.pumpAndSettle();
    await tester.tap(about);
    await tester.pumpAndSettle();
    expect(find.text('info@akgec.ac.in'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    final exit = find.widgetWithText(OutlinedButton, 'Leave demo');
    await tester.ensureVisible(exit);
    await tester.pumpAndSettle();
    await tester.tap(exit);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(exit, findsOneWidget);
    await tester.tap(exit);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Leave demo'));
    await tester.pumpAndSettle();
    expect(find.text('ERP sign-in'), findsOneWidget);
  });

  testWidgets(
    'library opens first-year past papers and demo circulars filter by title',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      await tester.pumpWidget(const CampusDesk());
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Explore demo workspace'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Explore demo workspace'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(NavigationDestination, 'Library'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Course'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('B.Tech').hitTestable().last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Year or semester'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('First year').hitTestable().last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Browse resources'));
      await tester.pumpAndSettle();
      final browse = find.widgetWithText(FilledButton, 'Browse resources');
      expect(tester.widget<FilledButton>(browse).onPressed, isNotNull);
      await tester.tap(browse);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Previous-year papers'));
        await tester.pump();
        await rootBundle.loadString('assets/aktu-resource-links.json');
      });
      await tester.pumpAndSettle();
      final subject = find.text('Engineering Mathematics-II');
      await tester.ensureVisible(subject);
      await tester.pumpAndSettle();
      await tester.tap(subject);
      await tester.pumpAndSettle();
      expect(find.text('2024-25'), findsOneWidget);

      Navigator.of(
        tester.element(find.text('Engineering Mathematics-II')),
      ).popUntil((route) => route.isFirst);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(NavigationDestination, 'Circulars'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'scholarship');
      await tester.pumpAndSettle();
      expect(find.text('Scholarship application window'), findsOneWidget);
      expect(find.text('Even semester registration'), findsNothing);
    },
  );

  testWidgets(
    'Electrical Engineering has notes, papers, syllabus and Quantum links',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: LibraryPage())),
      );
      await tester.tap(find.text('Course'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('B.Tech').hitTestable().last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Year or semester'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Semester 3').hitTestable().last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Branch'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('EE').hitTestable().last);
      await tester.pumpAndSettle();
      final browse = find.text('Browse resources');
      await tester.ensureVisible(browse);
      await tester.pumpAndSettle();
      await tester.tap(browse);
      await tester.pumpAndSettle();

      for (final category in ['Notes', 'Previous-year papers', 'Quantum']) {
        final tile = find.widgetWithText(ActionCard, category);
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(tile);
          await tester.pump();
          await rootBundle.loadString('assets/aktu-resource-links.json');
        });
        await tester.pumpAndSettle();
        expect(find.text('EE 2nd-year collection'), findsOneWidget);
        expect(find.text('Electromagnetic Field Theory'), findsWidgets);
        expect(find.text('Coming soon'), findsNothing);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }

      final syllabus = find.widgetWithText(ActionCard, 'Syllabus');
      await tester.ensureVisible(syllabus);
      await tester.pumpAndSettle();
      await tester.tap(syllabus);
      await tester.pumpAndSettle();
      expect(find.text('AKTU syllabus portal'), findsOneWidget);
    },
  );

  test(
    'ERP adapter authenticates and restores a session using secure storage',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final fake = MockClient((request) async {
        final uri = request.url;
        expect(uri.host, 'erp.akgec.ac.in');
        late final Object payload;
        if (uri.path == '/Token') {
          expect(request.bodyFields['grant_type'], 'password');
          expect(request.bodyFields['remember'], 'true');
          payload = {'access_token': 'session-token', 'X-UserId': '44'};
        } else {
          expect(request.headers['authorization'], 'Bearer session-token');
          expect(
            request.headers['user-agent'],
            'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36',
          );
          payload = switch (uri.path) {
            '/api/User' => {'firstName': 'Student'},
            '/api/User/GetByUserId/44' => {
              'semester': 3,
              'sectionName': 'CSE A',
            },
            '/api/SubjectAttendance/GetPresentAbsentStudent' => {
              'stdSubAtdDetails': {
                'studentSubjectAttendance': [
                  {
                    'subjects': [
                      {
                        'id': 8,
                        'name': 'Physics',
                        'totalLeactures': 23,
                        'presentLeactures': 17,
                      },
                    ],
                  },
                ],
              },
              'attendanceData': [
                {'subjectId': 8, 'isAbsent': true, 'absentDate': '2026-11-20'},
              ],
            },
            _ => throw StateError('Unexpected request'),
          };
        }
        return http.Response(jsonEncode(payload), 200);
      });
      final erp = Erp(client: fake);
      await erp.signIn('sample-student', 'sample-password', remember: true);
      final restored = Erp(client: fake);
      await restored.restore();
      expect(restored.student?.value(['sectionName']), 'CSE A');
      final data = await restored.attendance();
      expect(data.courses.single.toTarget, 1);
      expect(data.records.single.belongsTo(data.courses.single), isTrue);
      expect(data.overall.canMiss, 0);
      await restored.signOut();
      final signedOut = Erp(client: fake);
      await signedOut.restore();
      expect(signedOut.student, isNull);
    },
  );

  test('ERP login reports a token endpoint failure separately', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final erp = Erp(
      client: MockClient((request) async {
        expect(request.url.path, '/Token');
        return http.Response('Backend service unavailable', 503);
      }),
    );
    await expectLater(
      erp.signIn('sample-student', 'sample-password', remember: false),
      throwsA(
        isA<ErpError>()
            .having((error) => error.status, 'HTTP status', 503)
            .having(
              (error) => error.message,
              'message',
              contains('sign-in service'),
            ),
      ),
    );
    expect(erp.isSignedIn, isFalse);
  });

  test(
    'ERP keeps a valid login if profile data fails and recovers on retry',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      var profileAvailable = false;
      final fake = MockClient((request) async {
        if (request.url.path == '/Token') {
          return http.Response(
            '{"access_token":"session-token","X-UserId":"44"}',
            200,
          );
        }
        expect(request.headers['authorization'], 'Bearer session-token');
        if (profileAvailable &&
            request.url.path == '/api/User/GetByUserId/44') {
          return http.Response('{"firstName":"Student","semester":3}', 200);
        }
        return http.Response('Service unavailable', 503);
      });

      final erp = Erp(client: fake);
      await erp.signIn('sample-student', 'sample-password', remember: true);
      expect(erp.isSignedIn, isTrue);
      expect(erp.student, isNull);
      final restored = Erp(client: fake);
      await restored.restore();
      expect(restored.isSignedIn, isTrue);
      expect(restored.student, isNull);

      profileAvailable = true;
      await restored.refreshProfile();
      expect(restored.student?.value(['semester']), '3');
    },
  );

  test(
    'ERP denies sign-in when the profile endpoint rejects the token',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final calls = <String>[];
      final erp = Erp(
        client: MockClient((request) async {
          final uri = request.url;
          calls.add(uri.path);
          switch (uri.path) {
            case '/Token':
              return http.Response(
                '{"access_token":"session-token","X-UserId":"44","X-ContextId":"194","X-RX":"1"}',
                200,
              );
            case '/api/User':
              return http.Response('Access denied', 403);
            default:
              throw StateError('Unexpected request');
          }
        }),
      );
      await expectLater(
        erp.signIn('sample-student', 'sample-password', remember: true),
        throwsA(
          isA<ErpError>().having((error) => error.status, 'HTTP status', 403),
        ),
      );
      expect(erp.isSignedIn, isFalse);
      expect(calls, ['/Token', '/api/User']);
      expect(
        await const FlutterSecureStorage().read(key: 'campus_desk_erp_session'),
        isNull,
      );
    },
  );

  testWidgets('AKGEC sign-in opens the workspace with username and password', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final erp = Erp(
      client: MockClient((request) async {
        switch (request.url.path) {
          case '/Token':
            expect(request.bodyFields['username'], 'sample-student');
            expect(request.bodyFields['password'], 'sample-password');
            return http.Response(
              '{"access_token":"session-token","X-UserId":"44","X-ContextId":"194","X-RX":"1","SessionId":"demo-session"}',
              200,
            );
          case '/api/User':
            expect(request.headers['authorization'], 'Bearer session-token');
            return http.Response('{"firstName":"Student"}', 200);
          case '/api/User/GetByUserId/44':
            return http.Response('{}', 200);
          default:
            throw StateError('Unexpected request');
        }
      }),
    );
    var signedIn = false;
    await tester.pumpWidget(
      MaterialApp(
        home: SignIn(erp: erp, onSignIn: () => signedIn = true, onDemo: () {}),
      ),
    );
    final fields = find.byType(TextFormField);
    await tester.ensureVisible(fields.first);
    await tester.enterText(fields.first, 'sample-student');
    await tester.ensureVisible(fields.last);
    await tester.enterText(fields.last, 'sample-password');
    final signIn = find.widgetWithText(FilledButton, 'Sign in');
    await tester.ensureVisible(signIn);
    await tester.pumpAndSettle();
    await tester.tap(signIn);
    await tester.pumpAndSettle();
    expect(signedIn, isTrue);
    expect(erp.isSignedIn, isTrue);
    expect(erp.awaitingVerification, isFalse);
    expect(find.text('ERP verification'), findsNothing);
  });

  test(
    'ERP rejects an unapproved authenticator code and accepts a verified one',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final erp = Erp(
        client: MockClient((request) async {
          switch (request.url.path) {
            case '/Token':
              return http.Response(
                '{"access_token":"pending","X-UserId":"44","X-ContextId":"194","totp_status":"required"}',
                200,
              );
            case '/api/Totp/Validate':
              expect(request.method, 'POST');
              final body = jsonDecode(request.body) as Map;
              return http.Response('', body['Code'] == '004321' ? 204 : 400);
            case '/api/User':
              return http.Response('{"firstName":"Student"}', 200);
            case '/api/User/GetByUserId/44':
              return http.Response('{}', 200);
            default:
              throw StateError('Unexpected request');
          }
        }),
      );
      await expectLater(
        erp.signIn('sample-student', 'sample-password', remember: false),
        throwsA(isA<ErpAuthenticatorRequired>()),
      );
      await expectLater(
        erp.verifyAuthenticator('000000'),
        throwsA(isA<ErpError>()),
      );
      expect(erp.isSignedIn, isFalse);
      await erp.verifyAuthenticator('004321');
      expect(erp.isSignedIn, isTrue);
    },
  );

  test(
    'circular parser keeps the official attachment link and deduplicates it',
    () {
      const row =
          '<tr><td>1</td><td>Exams</td><td> Exam &amp; schedule </td>'
          '<td>2-Dec-2026</td><td><a href="http://fms.aktu.ac.in/notice.pdf">PDF</a></td></tr>';
      final found = parseCirculars('<table id="tbList">$row$row</table>');
      expect(found.single.title, 'Exam & schedule');
      expect(found.single.url, 'http://fms.aktu.ac.in/notice.pdf');
    },
  );
}
