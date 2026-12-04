// 키만 넣으면 연결 — 사용자가 서비스·주소·모델을 고르지 않아도 되게
//  1) 키 모양으로 서비스 알아보기: AIza… → Gemini, sk-… → OpenAI, 그 밖 → BAZE(학교에서 받은 키)
//     키는 알아본 서비스에만 보내요. (Gemini 키를 다른 회사로 보내 보지 않음)
//     sk- 키가 OpenAI 에서 거절되면 BAZE 로 한 번 더 시도해요. (BAZE 키도 sk- 로 시작할 수 있어서)
//  2) 그 서비스의 모델 목록(…/models)을 받아서 싸고 빠른 모델을 골라요. (사용자가 고른 모델이 있으면 그것)
//  3) 아주 짧은 질문 하나로 실제로 답이 오는지 확인
// 고급 설정에서 주소를 직접 넣으면 그 주소로만 시도해요. (OpenAI 방식을 지원하는 다른 서비스)
import 'package:http/http.dart' as http;

import 'llm_client.dart';
import 'llm_config.dart';

/// 키 모양으로 서비스 알아보기. 모르면 null
LlmProvider? guessProvider(String key) {
  final k = key.trim();
  if (k.startsWith('AIza')) return LlmProvider.gemini;
  if (k.startsWith('sk-')) return LlmProvider.openai;
  return null;
}

/// 시도할 서비스 순서
List<LlmProvider> providersToTry(String key) => switch (guessProvider(key)) {
      LlmProvider.gemini => const [LlmProvider.gemini],
      LlmProvider.openai => const [LlmProvider.openai, LlmProvider.baze],
      _ => const [LlmProvider.baze],
    };

const _notChat = ['embedding', 'image', 'tts', 'audio', 'live', 'realtime', 'transcribe', 'search', 'vision', 'moderation', 'dall', 'whisper', 'imagen', 'veo', 'aqa'];
const _unstable = ['preview', 'exp', 'experimental'];

/// 모델 목록에서 기본 모델 고르기 (글 쓰기용으로 싸고 빠른 것). 못 고르면 null
String? pickDefaultModel(LlmProvider provider, List<String> models) {
  bool chat(String m) {
    final l = m.toLowerCase();
    return !_notChat.any(l.contains);
  }

  bool stable(String m) => !_unstable.any(m.toLowerCase().contains);

  // 버전이 높은 것 먼저 (예: gemini-3.5-flash > gemini-2.5-flash)
  List<String> newest(Iterable<String> list) => list.toList()..sort((a, b) => b.compareTo(a));

  final usable = models.where(chat).toList();
  final picks = switch (provider) {
    LlmProvider.gemini => [
        ...newest(usable.where((m) => m.contains('gemini') && m.contains('flash') && !m.contains('lite') && stable(m))),
        ...newest(usable.where((m) => m.contains('gemini') && m.contains('flash') && stable(m))),
        ...newest(usable.where((m) => m.contains('gemini') && stable(m))),
      ],
    _ => [
        ...newest(usable.where((m) => RegExp(r'^gpt-[\d.]+o?-mini$').hasMatch(m))),
        ...newest(usable.where((m) => m.startsWith('gpt') && m.contains('mini') && stable(m))),
        ...newest(usable.where((m) => m.contains('mini') && stable(m))),
        ...newest(usable.where((m) => m.startsWith('gpt') && stable(m))),
      ],
  };
  if (picks.isNotEmpty) return picks.first;
  return usable.isEmpty ? null : usable.first;
}

/// 연결 결과: 쓸 설정과 고를 수 있는 모델 목록
class LlmConnectResult {
  const LlmConnectResult(this.config, this.models);
  final LlmConfig config;
  final List<String> models;
}

/// 키(+ 고급 설정의 모델·주소)로 연결해 보고, 되면 설정을 돌려줘요. 안 되면 LlmException
Future<LlmConnectResult> connectLlm(
  String key, {
  String model = '',
  String endpoint = '',
  http.Client? client,
}) async {
  final k = key.trim();
  if (k.isEmpty) throw const LlmException('키를 넣어 주세요.');
  final custom = endpoint.trim();
  if (custom.isNotEmpty) {
    if (endpointProblem(custom) case final p?) throw LlmException(p);
  }
  final tries = custom.isNotEmpty ? const [LlmProvider.custom] : providersToTry(k);

  LlmException? last;
  for (final p in tries) {
    final url = p == LlmProvider.custom ? custom : llmPresets[p]!.endpoint;
    final probe = LlmConfig(provider: p, endpoint: url, model: model.trim(), apiKey: k);
    try {
      var models = const <String>[];
      try {
        models = await LlmClient(config: probe, client: client).listModels();
      } on LlmException catch (e) {
        // 키가 틀린 건 다음 서비스로. 목록만 못 주는 서비스면 모델을 직접 넣었을 때 계속
        if (e.message.contains('(401)') || e.message.contains('(403)')) rethrow;
        if (model.trim().isEmpty) rethrow;
      }
      final chosen = model.trim().isNotEmpty ? model.trim() : pickDefaultModel(p, models);
      if (chosen == null) {
        throw const LlmException('모델을 고르지 못했어요. 고급 설정에 모델 이름을 넣어 주세요.');
      }
      final cfg = LlmConfig(provider: p, endpoint: url, model: chosen, apiKey: k);
      await LlmClient(config: cfg, client: client).ping();
      return LlmConnectResult(cfg, models);
    } on LlmException catch (e) {
      last = e;
    }
  }
  final hint = guessProvider(k) == null
      ? ' Gemini 키는 AIza…, OpenAI 키는 sk-… 로 시작해요. 다른 서비스 키라면 고급 설정에 주소를 넣어 주세요.'
      : '';
  throw LlmException('${last?.message ?? '연결하지 못했어요.'}$hint');
}
