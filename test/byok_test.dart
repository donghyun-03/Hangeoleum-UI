// BYOK: 사용자가 자기 AI 키를 넣어 쓰기 (services/llm_config.dart · llm_client.dart · data/byok_store.dart · AppState)
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hangeoleum/data/byok_store.dart';
import 'package:hangeoleum/data/local_prefs.dart';
import 'package:hangeoleum/models/models.dart';
import 'package:hangeoleum/screens/profile/ai_settings_screen.dart';
import 'package:hangeoleum/services/llm_client.dart';
import 'package:hangeoleum/services/llm_config.dart';
import 'package:hangeoleum/services/llm_connect.dart';
import 'package:hangeoleum/services/star_service.dart';
import 'package:hangeoleum/state/app_state.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

const _openai = LlmConfig(
  provider: LlmProvider.openai,
  endpoint: 'https://api.openai.com/v1/chat/completions',
  model: 'gpt-test',
  apiKey: 'sk-test-1234567890',
);

void main() {
  group('설정 확인', () {
    test('빈칸·http 주소는 막고, localhost 는 http 도 된다', () {
      expect(_openai.ready, isTrue);
      expect(const LlmConfig(provider: LlmProvider.openai, endpoint: 'https://a.b/v1/chat/completions', model: 'm', apiKey: '').problem,
          contains('키'));
      expect(const LlmConfig(provider: LlmProvider.openai, endpoint: 'https://a.b/v1/chat/completions', model: '', apiKey: 'k').problem,
          contains('모델'));
      expect(endpointProblem('http://example.com/v1/chat/completions'), contains('https'));
      expect(endpointProblem('http://localhost:8080/v1/chat/completions'), isNull);
      expect(endpointProblem('아무거나'), isNotNull);
    });

    test('모델 목록 주소, 키 가리기, 저장 모양', () {
      expect(modelsUri('https://api.openai.com/v1/chat/completions').toString(), 'https://api.openai.com/v1/models');
      expect(modelsUri('https://x.y/v1/').toString(), 'https://x.y/v1/models');
      expect(_openai.maskedKey, 'sk-t••••7890');
      final back = LlmConfig.fromJson(_openai.toJson());
      expect(back.sameAs(_openai), isTrue);
      expect(LlmConfig.fromJson({'provider': '이상한값', 'endpoint': 'https://a.b/c'}).provider, LlmProvider.custom);
    });
  });

  group('LlmClient', () {
    test('정해 준 설정의 주소·키·모델로 부른다', () async {
      late http.Request sent;
      final client = MockClient((req) async {
        sent = req;
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'content': '{"ok": true}'},
              },
            ],
          }),
          200,
        );
      });
      final llm = LlmClient(config: _openai, client: client);
      final j = await llm.askJson(system: 's', user: 'u');
      expect(j['ok'], isTrue);
      expect(sent.url.toString(), _openai.endpoint);
      expect(sent.headers['Authorization'], 'Bearer ${_openai.apiKey}');
      expect(jsonDecode(sent.body)['model'], 'gpt-test');
    });

    test('키가 틀리면 알아듣기 쉬운 말, 모델 목록은 이름만', () async {
      final bad = LlmClient(config: _openai, client: MockClient((_) async => http.Response('{}', 401)));
      await expectLater(bad.ping(), throwsA(isA<LlmException>().having((e) => e.message, 'message', contains('키가 맞지 않'))));

      final list = LlmClient(
        config: _openai,
        client: MockClient((req) async {
          expect(req.url.path, '/v1/models');
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 'models/gemini-x'},
                {'id': 'gpt-b'},
                {'id': 'gpt-a'},
              ],
            }),
            200,
          );
        }),
      );
      expect(await list.listModels(), ['gemini-x', 'gpt-a', 'gpt-b']);
    });

    test('키가 하나도 없으면 바로 안내', () async {
      final none = LlmClient(apiKey: '', model: 'm', client: MockClient((_) async => http.Response('', 500)));
      await expectLater(none.askJson(system: 's', user: 'u'), throwsA(isA<LlmException>()));
    });
  });

  group('키만 넣고 연결', () {
    test('키 모양으로 서비스를 알아보고, 싸고 빠른 모델을 고른다', () {
      expect(guessProvider('AIzaSy123'), LlmProvider.gemini);
      expect(guessProvider('sk-proj-abc'), LlmProvider.openai);
      expect(guessProvider('baze-123'), isNull);
      expect(providersToTry('AIza1'), [LlmProvider.gemini]);
      expect(providersToTry('sk-1'), [LlmProvider.openai, LlmProvider.baze]);
      expect(providersToTry('xyz'), [LlmProvider.baze]);

      expect(
        pickDefaultModel(LlmProvider.gemini, [
          'gemini-2.5-pro', 'gemini-2.5-flash', 'gemini-3.0-flash', 'gemini-3.0-flash-lite',
          'gemini-3.5-flash-preview', 'text-embedding-004', 'gemini-2.5-flash-image',
        ]),
        'gemini-3.0-flash',
      );
      expect(pickDefaultModel(LlmProvider.openai, ['gpt-4.1', 'gpt-4o-mini', 'gpt-4o-mini-tts', 'whisper-1']), 'gpt-4o-mini');
      expect(pickDefaultModel(LlmProvider.baze, ['some-model']), 'some-model');
      expect(pickDefaultModel(LlmProvider.gemini, const []), isNull);
    });

    test('sk- 키가 OpenAI 에서 거절되면 BAZE 로 다시 시도한다', () async {
      final hosts = <String>[];
      final client = MockClient((req) async {
        hosts.add(req.url.host);
        if (req.url.host == 'api.openai.com') return http.Response('{}', 401);
        if (req.method == 'GET') return http.Response(jsonEncode({'data': [{'id': 'gpt-4o-mini'}]}), 200);
        return http.Response(jsonEncode({'choices': [{'message': {'content': '{"ok": true}'}}]}), 200);
      });
      final r = await connectLlm('sk-school-key', client: client);
      expect(r.config.provider, LlmProvider.baze);
      expect(r.config.model, 'gpt-4o-mini');
      expect(hosts.first, 'api.openai.com');
      expect(hosts.last, 'api.baze.co');
    });

    test('주소를 직접 넣으면 그 주소로만, 키가 틀리면 안내', () async {
      final client = MockClient((req) async => http.Response('{}', 401));
      await expectLater(
        connectLlm('AIza-wrong', client: client),
        throwsA(isA<LlmException>().having((e) => e.message, 'message', contains('키가 맞지 않'))),
      );
      await expectLater(connectLlm('k', endpoint: 'http://evil.example/v1/chat/completions'), throwsA(isA<LlmException>()));
      await expectLater(connectLlm('  '), throwsA(isA<LlmException>()));
    });
  });

  group('AppState', () {
    test('내 키를 저장하면 AI 를 켜고, 로그아웃하면 내려놓고, 다시 들어오면 이어서 쓴다', () async {
      final prefs = MemoryLocalPrefs();
      final state = AppState()
        ..prefs = prefs
        ..loginAs(UserRole.youth);
      await pumpEventQueue();
      expect(hasLlmKey, isFalse); // 테스트는 실행할 때 키를 안 넣음
      expect(state.readinessJudge, isNull);

      expect(await state.saveMyLlm(const LlmConfig(provider: LlmProvider.openai, endpoint: 'https://api.openai.com/v1/chat/completions', model: '', apiKey: 'k')),
          contains('모델'));
      expect(hasLlmKey, isFalse);

      expect(await state.saveMyLlm(_openai), isNull);
      expect(hasLlmKey, isTrue);
      expect(state.readinessJudge, isNotNull);
      expect(state.recommendJudge, isNotNull);
      expect(starService, isA<BazeStarService>());
      expect(state.aiSourceLabel, contains('내 키 · OpenAI · gpt-test'));
      expect(await prefs.getString(ByokStore.keyOf(state.user.id)), isNotNull); // 이 기기에만 저장

      state.logout();
      expect(hasLlmKey, isFalse);
      expect(state.readinessJudge, isNull);
      expect(starService, isA<FallbackStarService>());

      state.loginAs(UserRole.youth);
      await pumpEventQueue();
      expect(state.myLlm?.sameAs(_openai), isTrue);
      expect(hasLlmKey, isTrue);

      await state.clearMyLlm();
      expect(hasLlmKey, isFalse);
      expect(await prefs.getString(ByokStore.keyOf(state.user.id)), isNull);
    });

    testWidgets('AI 연결 화면: 키만 넣고 연결하면 서비스·모델을 알아서 정해 저장한다', (tester) async {
      // 화면이 길어서 기본 크기(800×600)에선 아래 버튼이 아직 안 그려져요. 세로로 길게
      await tester.binding.setSurfaceSize(const Size(400, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final hosts = <String>[];
      final fake = MockClient((req) async {
        hosts.add(req.url.host);
        if (req.method == 'GET') {
          return http.Response(jsonEncode({'data': [{'id': 'models/gemini-9-flash'}, {'id': 'models/gemini-9-pro'}]}), 200);
        }
        return http.Response(jsonEncode({'choices': [{'message': {'content': '{"ok": true}'}}]}), 200);
      });
      final state = AppState()..loginAs(UserRole.youth);
      await tester.pumpWidget(
        ChangeNotifierProvider<AppState>.value(
          value: state,
          child: MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AiSettingsScreen(httpClient: fake))),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai-get-key')), findsOneWidget); // 키가 없으면 무료 키 안내

      await tester.enterText(find.descendant(of: find.byKey(const ValueKey('ai-key')), matching: find.byType(TextFormField)), 'AIza-test-key-123');
      await tester.tap(find.byKey(const ValueKey('ai-connect')));
      await tester.pumpAndSettle();

      expect(state.myLlm?.provider, LlmProvider.gemini);
      expect(state.myLlm?.model, 'gemini-9-flash');
      expect(hosts.toSet(), {'generativelanguage.googleapis.com'}); // Gemini 키는 Google 에만
      expect(find.textContaining('연결됐어요'), findsOneWidget);

      await tester.pump(const Duration(seconds: 3)); // 안내 문구(토스트)가 사라질 때까지
      await tester.pumpAndSettle();
      await state.clearMyLlm();
    });
  });
}
