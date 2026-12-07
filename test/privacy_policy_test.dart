import 'package:campus_desk/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('privacy policy is readable before ERP sign-in', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const CampusDesk());
    await tester.pumpAndSettle();
    final link = find.widgetWithText(TextButton, 'Privacy policy');
    await tester.ensureVisible(link);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(link);
      await tester.pump();
      await rootBundle.loadString('PRIVACY.md');
    });
    await tester.pumpAndSettle();
    expect(find.text('ERP sign-in and academic data'), findsOneWidget);
    expect(find.text('Local preferences and reminders'), findsOneWidget);
    expect(find.text('Read online'), findsOneWidget);
  });
}
