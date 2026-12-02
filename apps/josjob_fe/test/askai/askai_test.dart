import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:josjob_fe/askai/askai_page.dart';
import 'package:josjob_fe/services/askai_api.dart';
import 'package:josjob_fe/theme/app_theme.dart';

Map<String, dynamic> answer({String text = 'A grounded answer [S1].'}) => {
  'data': {
    'status': 'answered',
    'answer': text,
    'retrieval_method': 'structured',
    'cv_context': 'off',
    'citations': [
      {
        'id': 'S1',
        'kind': 'job',
        'title': 'Developer',
        'excerpt': 'Elixir and SQL',
        'route': '/jobs/role-id',
      },
    ],
  },
};

Future<T> authorize<T>(Future<T> Function(String) call) => call('test-token');

void desktop(WidgetTester tester) {
  tester.view.physicalSize = const Size(1100, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  test(
    'API sends explicit context and authenticates source resolution',
    () async {
      final api = AskaiApi(
        baseUrl: 'https://api.test',
        client: MockClient((request) async {
          expect(request.headers['authorization'], 'Bearer test-token');
          if (request.method == 'POST') {
            final payload = jsonDecode(request.body) as Map;
            expect(payload['context'], {
              'mode': 'career',
              'include_my_cv': false,
            });
            expect(payload['request_id'], 'request-id');
            return http.Response(jsonEncode(answer()), 200);
          }
          expect(request.url.queryParameters['course_id'], 'course-id');
          return http.Response(
            jsonEncode({
              'data': {'url': 'https://materials.test/guide.pdf'},
            }),
            200,
          );
        }),
      );
      addTearDown(api.close);
      final result = await api.ask(
        'test-token',
        requestId: 'request-id',
        question: 'Skills?',
        context: {'mode': 'career', 'include_my_cv': false},
      );
      expect(result.citations.single.title, 'Developer');
      expect(
        await api.sourceUrl(
          'test-token',
          '/api/askai/sources/doc-id?course_id=course-id',
        ),
        'https://materials.test/guide.pdf',
      );
      await expectLater(
        api.sourceUrl('test-token', 'https://evil.test/source'),
        throwsException,
      );
    },
  );

  testWidgets(
    'career CV consent defaults off and changing it clears private session content',
    (tester) async {
      desktop(tester);
      final requests = <Map>[];
      final api = AskaiApi(
        client: MockClient((request) async {
          requests.add(jsonDecode(request.body) as Map);
          return http.Response(jsonEncode(answer()), 200);
        }),
      );
      addTearDown(api.close);
      await tester.pumpWidget(
        MaterialApp(
          home: AskaiPage(api: api, authorize: authorize),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('askai-settings')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const ValueKey('askai-cv-opt-in')),
            )
            .value,
        false,
      );
      await tester.enterText(
        find.byKey(const ValueKey('askai-question')),
        'Which skills?',
      );
      await tester.pump();
      await tester.ensureVisible(find.byKey(const ValueKey('askai-submit')));
      await tester.tap(find.byKey(const ValueKey('askai-submit')));
      await tester.pumpAndSettle();
      expect((requests.single['context'] as Map)['include_my_cv'], false);
      expect(find.text('A grounded answer [S1].'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('askai-cv-opt-in')));
      await tester.tap(find.byKey(const ValueKey('askai-cv-opt-in')));
      await tester.pumpAndSettle();
      expect(find.text('A grounded answer [S1].'), findsNothing);
      expect(
        tester
            .widget<CheckboxListTile>(
              find.byKey(const ValueKey('askai-cv-opt-in')),
            )
            .value,
        true,
      );
    },
  );

  testWidgets('provider failure preserves the draft and enables retry', (
    tester,
  ) async {
    desktop(tester);
    final api = AskaiApi(
      client: MockClient(
        (_) async => http.Response('{"error":"provider_unavailable"}', 503),
      ),
    );
    addTearDown(api.close);
    await tester.pumpWidget(
      MaterialApp(
        home: AskaiPage(api: api, authorize: authorize),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('askai-question')),
      'Keep my question',
    );
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('askai-submit')));
    await tester.tap(find.byKey(const ValueKey('askai-submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('askai-error')), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('askai-question')))
          .controller!
          .text,
      'Keep my question',
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('askai-submit')))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets(
    'asks naturally without a role field and carries a clarification reply',
    (tester) async {
      desktop(tester);
      final requests = <Map>[];
      final api = AskaiApi(
        client: MockClient((request) async {
          requests.add(jsonDecode(request.body) as Map);
          if (requests.length == 1) {
            return http.Response(
              jsonEncode({
                'data': {
                  'status': 'needs_clarification',
                  'answer': 'Which role would you like to explore?',
                  'citations': [],
                  'retrieval_method': 'structured',
                  'cv_context': 'off',
                },
              }),
              200,
            );
          }
          return http.Response(jsonEncode(answer()), 200);
        }),
      );
      addTearDown(api.close);
      await tester.pumpWidget(
        MaterialApp(
          home: AskaiPage(api: api, authorize: authorize),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('askai-settings')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('askai-job-search')), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('askai-question')),
        'What skills should I build?',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('askai-submit')));
      await tester.pumpAndSettle();
      expect(
        find.text('Which role would you like to explore?'),
        findsOneWidget,
      );
      expect((requests.first['context'] as Map).containsKey('filters'), false);
      await tester.enterText(
        find.byKey(const ValueKey('askai-question')),
        'Elixir developer',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('askai-submit')));
      await tester.pumpAndSettle();
      expect(requests.last['clarification_for'], 'What skills should I build?');
      expect(requests.last['question'], 'Elixir developer');
      expect(find.text('A grounded answer [S1].'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('askai-question')),
        'Another question',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('askai-submit')));
      await tester.pumpAndSettle();
      expect(requests.last.containsKey('clarification_for'), false);
    },
  );

  testWidgets(
    'general AI guidance is labelled and related listings are not presented as citations',
    (tester) async {
      desktop(tester);
      final data = answer();
      final result = data['data'] as Map<String, dynamic>;
      result['answer_basis'] = 'general_knowledge';
      result['related_sources'] = result['citations'];
      result['citations'] = [];
      result['answer'] =
          'General advice for a role outside the available listings.';
      final api = AskaiApi(
        client: MockClient((_) async => http.Response(jsonEncode(data), 200)),
      );
      addTearDown(api.close);
      await tester.pumpWidget(
        MaterialApp(
          home: AskaiPage(api: api, authorize: authorize),
        ),
      );
      await tester.enterText(
        find.byKey(const ValueKey('askai-question')),
        'MLOps',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('askai-submit')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('askai-general-guidance')),
        findsOneWidget,
      );
      expect(find.text('General AI guidance'), findsOneWidget);
      expect(find.text('RELATED IN JOSJOB'), findsOneWidget);
      expect(find.text('SOURCES'), findsNothing);
      expect(find.text('Developer'), findsOneWidget);
      expect(find.text('[S1] Developer'), findsNothing);
    },
  );

  testWidgets('changing mode discards an in-flight answer', (tester) async {
    desktop(tester);
    final pending = Completer<http.Response>();
    final api = AskaiApi(client: MockClient((_) => pending.future));
    addTearDown(api.close);
    await tester.pumpWidget(
      MaterialApp(
        home: AskaiPage(api: api, authorize: authorize, courseId: 'course-id'),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('askai-question')),
      'A career question',
    );
    await tester.pump();
    await tester.ensureVisible(find.byKey(const ValueKey('askai-submit')));
    await tester.tap(find.byKey(const ValueKey('askai-submit')));
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('askai-submit')))
          .onPressed,
      isNull,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('askai-mode')));
    await tester.tap(find.text('Learning'));
    await tester.pump();
    pending.complete(
      http.Response(
        jsonEncode(answer(text: 'A stale private answer [S1].')),
        200,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('A stale private answer [S1].'), findsNothing);
    expect(find.text('Context: the selected course materials'), findsOneWidget);
  });

  testWidgets('mobile and desktop layouts remain usable with source cards', (
    tester,
  ) async {
    final api = AskaiApi(
      client: MockClient((_) async => http.Response(jsonEncode(answer()), 200)),
    );
    addTearDown(api.close);
    final boundary = GlobalKey();
    await tester.runAsync(() async {
      await (FontLoader('General Sans')
            ..addFont(rootBundle.load('assets/fonts/GeneralSans-Regular.ttf')))
          .load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final width in [390.0, 1200.0]) {
      tester.view.physicalSize = Size(width, 1100);
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            theme: ThemeData(
              colorScheme: ColorScheme.fromSeed(seedColor: AppColors.brandBlue),
              fontFamily: 'General Sans',
            ),
            home: AskaiPage(
              key: ValueKey(width),
              api: api,
              authorize: authorize,
              jobId: 'selected-role',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('askai-question')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(
        find.byKey(const ValueKey('askai-question')),
        'What skills should I build for this role?',
      );
      await tester.pump();
      await tester.ensureVisible(find.byKey(const ValueKey('askai-submit')));
      await tester.tap(find.byKey(const ValueKey('askai-submit')));
      await tester.pumpAndSettle();
      expect(find.text('A grounded answer [S1].'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (Platform.environment['ASKAI_SCREENSHOTS'] == 'true') {
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('askai-mode')),
          -300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final path = File('../../outputs/askai/${width.toInt()}.png');
          await path.parent.create(recursive: true);
          await path.writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
    }
  });
}
