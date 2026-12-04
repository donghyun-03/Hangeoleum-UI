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

    testWidgets('AI 연결 화면에서 서비스·키·모델을 넣고 저장한다', (tester) async {
      // 화면이 길어서 기본 크기(800×600)에선 저장 버튼이 아직 안 그려져요. 세로로 길게
      await tester.binding.setSurfaceSize(const Size(400, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final state = AppState()..loginAs(UserRole.youth);
      await tester.pumpWidget(
        ChangeNotifierProvider<AppState>.value(
          value: state,
          child: MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AiSettingsScreen())),
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai-source')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('provider-gemini')));
      await tester.pump();
      await tester.enterText(find.descendant(of: find.byKey(const ValueKey('ai-key')), matching: find.byType(TextFormField)), 'AIza-test-key-123');
      await tester.enterText(find.descendant(of: find.byKey(const ValueKey('ai-model')), matching: find.byType(TextFormField)), 'gemini-test');
      await tester.ensureVisible(find.byKey(const ValueKey('ai-save')));
      await tester.tap(find.byKey(const ValueKey('ai-save')));
      await tester.pumpAndSettle();

      expect(state.myLlm?.provider, LlmProvider.gemini);
      expect(state.myLlm?.model, 'gemini-test');
      expect(state.myLlm?.endpoint, llmPresets[LlmProvider.gemini]!.endpoint);
      expect(find.byType(AiSettingsScreen), findsNothing); // 저장하면 닫힘

      await tester.pump(const Duration(seconds: 3)); // 안내 문구(토스트)가 사라질 때까지
      await tester.pumpAndSettle();
      await state.clearMyLlm();
    });
  });
}
