import 'package:elder_care/app/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> tapButton(WidgetTester tester, Finder button) async {
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Password login requires mobile number and password', (
    tester,
  ) async {
    await tester.pumpWidget(const ElderCareApp());

    await tapButton(tester, find.widgetWithText(ElevatedButton, 'Sign in'));

    expect(find.text('Please enter your mobile number'), findsOneWidget);
    expect(find.text('Please enter your password'), findsOneWidget);
  });

  testWidgets('OTP login does not require a password', (tester) async {
    await tester.pumpWidget(const ElderCareApp());

    await tester.enterText(find.byType(TextFormField).first, '9000000001');

    await tapButton(
      tester,
      find.widgetWithText(FilledButton, 'Continue with OTP'),
    );

    expect(find.text('Please enter your password'), findsNothing);
    expect(find.text('Login with OTP'), findsOneWidget);
    expect(find.text('Send OTP'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byType(TextFormField).last)
          .controller!
          .text,
      '9000000001',
    );
    await tapButton(tester, find.widgetWithText(TextButton, 'Back'));
    expect(find.text('Welcome back'), findsOneWidget);
    expect(
      tester
          .widget<TextFormField>(find.byType(TextFormField).first)
          .controller!
          .text,
      '9000000001',
    );
  });

  testWidgets('Password visibility can be toggled', (tester) async {
    await tester.pumpWidget(const ElderCareApp());

    final passwordField = find.byType(TextFormField).last;
    await tester.ensureVisible(passwordField);

    expect(
      tester.widget<EditableText>(find.byType(EditableText).last).obscureText,
      isTrue,
    );

    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();

    expect(
      tester.widget<EditableText>(find.byType(EditableText).last).obscureText,
      isFalse,
    );
  });
}
