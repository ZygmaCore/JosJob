import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:josjob_fe/askai/askai_chat_host.dart';
import 'package:josjob_fe/services/askai_api.dart';
import 'package:josjob_fe/services/workflow_client.dart';
import 'package:josjob_fe/theme/app_theme.dart';
import 'askai_test.dart' show answer, authorize;

const launcher = ValueKey('askai-launcher');
const panel = ValueKey('askai-chat-panel');
const question = ValueKey('askai-question');
const submit = ValueKey('askai-submit');

Widget app(
  AskaiChatController controller,
  GlobalKey<NavigatorState> navigator, {
  AskaiApi? api,
  WorkflowAuthorize? auth = authorize,
}) => MaterialApp(
  theme: ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: AppColors.brandBlue),
    fontFamily: 'General Sans',
  ),
  navigatorKey: navigator,
  builder: (_, child) => AskaiChatHost(
    controller: controller,
    navigatorKey: navigator,
    api: api,
    authorize: auth,
    child: child!,
  ),
  home: Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: TextButton(
          key: const ValueKey('page-context'),
          onPressed: () => openAskai(context, jobId: 'selected-job'),
          child: const Text('Explore this role'),
        ),
      ),
    ),
  ),
  onGenerateRoute: (settings) => MaterialPageRoute<void>(
    settings: settings,
    builder: (_) => Scaffold(
      body: Text(settings.name!, key: const ValueKey('source-destination')),
    ),
  ),
);

void viewport(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets(
    'bottom-right launcher opens a left chat and preserves messages on reopen',
    (tester) async {
      viewport(tester, const Size(1280, 900));
      final controller = AskaiChatController();
      addTearDown(controller.dispose);
      final api = AskaiApi(
        client: MockClient(
          (_) async => http.Response(jsonEncode(answer()), 200),
        ),
      );
      addTearDown(api.close);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(app(controller, navigator, api: api));
      expect(tester.getRect(find.byKey(launcher)).right, greaterThan(1200));
      expect(tester.getRect(find.byKey(launcher)).bottom, greaterThan(820));
      expect(tester.getRect(find.byKey(panel)).right, lessThan(0));
      await tester.tap(find.byKey(launcher));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(panel)).left, 16);
      expect(tester.getRect(find.byKey(panel)).width, 420);
      expect(find.byKey(const ValueKey('page-context')), findsOneWidget);
      await tester.enterText(
        find.byKey(question),
        'What skills should I learn?',
      );
      await tester.pump();
      await tester.tap(find.byKey(submit));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('askai-user-message')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('askai-assistant-message')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('askai-close')));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(panel)).right, lessThan(0));
      await tester.tap(find.byKey(launcher));
      await tester.pumpAndSettle();
      expect(find.text('A grounded answer [S1].'), findsOneWidget);
      await tester.enterText(find.byKey(question), 'Keep this draft');
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('A grounded answer [S1].'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byKey(question)).controller!.text,
        'Keep this draft',
      );
      tester.view.physicalSize = const Size(1280, 900);
      await tester.pumpAndSettle();
      expect(find.text('A grounded answer [S1].'), findsOneWidget);
      controller.open();
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byKey(question)).controller!.text,
        'Keep this draft',
      );
      expect(find.text('A grounded answer [S1].'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(controller.isOpen, false);
      expect(navigator.currentState!.canPop(), false);
    },
  );

  testWidgets(
    'context links reuse the overlay and source links open the actual page',
    (tester) async {
      viewport(tester, const Size(1280, 900));
      final controller = AskaiChatController();
      addTearDown(controller.dispose);
      final api = AskaiApi(
        client: MockClient((request) async {
          expect(
            (jsonDecode(request.body) as Map)['context']['job_id'],
            'selected-job',
          );
          return http.Response(jsonEncode(answer()), 200);
        }),
      );
      addTearDown(api.close);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(app(controller, navigator, api: api));
      await tester.tap(find.byKey(const ValueKey('page-context')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(question),
        'What does this role require?',
      );
      await tester.pump();
      await tester.tap(find.byKey(submit));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('askai-source-S1-Developer')));
      await tester.pumpAndSettle();
      expect(controller.isOpen, false);
      expect(find.byKey(const ValueKey('source-destination')), findsOneWidget);
      expect(find.text('/jobs/role-id'), findsOneWidget);
    },
  );

  testWidgets(
    'mobile chat fits above the keyboard and keeps its composer visible',
    (tester) async {
      viewport(tester, const Size(390, 844));
      final controller = AskaiChatController();
      addTearDown(controller.dispose);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(app(controller, navigator));
      await tester.tap(find.byKey(launcher));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(panel)).left, 0);
      expect(tester.getRect(find.byKey(panel)).width, 390);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.byKey(submit)).bottom, lessThan(544));
      await tester.tap(find.byKey(const ValueKey('askai-settings')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.byKey(submit)).bottom, lessThan(544));
      await tester.tap(find.byKey(const ValueKey('askai-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(launcher), findsOneWidget);
    },
  );

  testWidgets(
    'Enter sends a visible user message while the assistant is thinking',
    (tester) async {
      viewport(tester, const Size(1280, 900));
      final controller = AskaiChatController();
      addTearDown(controller.dispose);
      final pending = Completer<http.Response>();
      final api = AskaiApi(client: MockClient((_) => pending.future));
      addTearDown(api.close);
      await tester.pumpWidget(
        app(controller, GlobalKey<NavigatorState>(), api: api),
      );
      await tester.tap(find.byKey(launcher));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(question), 'My next step');
      final input = tester.widget<TextField>(find.byKey(question)).controller!;
      input.value = input.value.copyWith(
        composing: const TextRange(start: 0, end: 0),
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(find.byKey(const ValueKey('askai-thinking')), findsOneWidget);
      expect(find.text('My next step'), findsWidgets);
      expect(tester.widget<FilledButton>(find.byKey(submit)).onPressed, isNull);
      pending.complete(http.Response(jsonEncode(answer()), 200));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('askai-thinking')), findsNothing);
      expect(
        find.byKey(const ValueKey('askai-assistant-message')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'signed-out visitors see a sign-in invitation instead of sending a request',
    (tester) async {
      viewport(tester, const Size(1280, 900));
      final controller = AskaiChatController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        app(controller, GlobalKey<NavigatorState>(), auth: null),
      );
      await tester.tap(find.byKey(launcher));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('askai-sign-in')), findsOneWidget);
      expect(find.byKey(question), findsNothing);
    },
  );
}
