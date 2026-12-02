import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:josjob_fe/auth/auth_page.dart';
import 'package:josjob_fe/services/session.dart';

import '../support/workflow_fonts.dart';

void main() {
  configureWorkflowFonts(fontAsset: 'assets/fonts/GeneralSans-Regular.ttf');
  final requests = <Map<String, dynamic>>[];
  final replies = <Completer<http.Response>>[];
  late MockClient client;

  setUpAll(() {
    client = MockClient((request) {
      requests.add(jsonDecode(request.body) as Map<String, dynamic>);
      final reply = Completer<http.Response>();
      replies.add(reply);
      return reply.future;
    });
    http.runWithClient(() => Session.instance, () => client);
  });
  setUp(() {
    requests.clear();
    replies.clear();
  });
  tearDownAll(() => client.close());

  for (final mobile in [false, true]) {
    for (final useEnter in [false, true]) {
      testWidgets(
        '${mobile ? 'mobile' : 'desktop'} login restores password typing after ${useEnter ? 'Enter' : 'button'} rejection',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = mobile
              ? const Size(390, 844)
              : const Size(1280, 900);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);
          await tester.pumpWidget(const MaterialApp(home: LoginPage()));
          await tester.pumpAndSettle();

          final email = find.byType(TextFormField).at(0);
          final password = find.byType(TextFormField).at(1);
          final passwordInput = find.descendant(
            of: password,
            matching: find.byType(TextField),
          );
          await tester.enterText(email, 'candidate@example.test');
          await tester.enterText(password, 'IncorrectPassword123!');
          if (useEnter) {
            await tester.testTextInput.receiveAction(TextInputAction.done);
          } else {
            await tester.ensureVisible(find.text('Log in'));
            await tester.tap(find.text('Log in'));
          }
          await tester.pump();
          expect(tester.widget<TextFormField>(password).enabled, isFalse);
          expect(requests, hasLength(1));

          replies.first.complete(http.Response('{}', 401));
          await tester.pumpAndSettle();
          expect(find.text('Incorrect email or password.'), findsOneWidget);
          final passwordField = tester.widget<TextField>(passwordInput);
          expect(passwordField.enabled, isTrue);
          expect(passwordField.focusNode!.hasFocus, isTrue);
          expect(passwordField.obscureText, isTrue);

          // Send keyboard input without tapping or reattaching the field.
          tester.testTextInput.enterText('CorrectedPassword123!');
          await tester.pump();
          expect(passwordField.controller!.text, 'CorrectedPassword123!');
          expect(
            tester.widget<TextFormField>(email).controller!.text,
            'candidate@example.test',
          );
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump();
          expect(requests, hasLength(2));
          expect(requests.last['password'], 'CorrectedPassword123!');
          replies.last.complete(http.Response('{}', 401));
          await tester.pumpAndSettle();
          expect(
            tester.widget<TextField>(passwordInput).focusNode!.hasFocus,
            isTrue,
          );
        },
      );
    }
  }
}
