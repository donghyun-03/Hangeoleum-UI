// AI 연결 설정 — 어떤 AI 서비스(주소)에 어떤 키·모델로 물어볼지 (BYOK: 사용자가 자기 키를 넣어 씀)
//
// 어떤 키를 쓰는지 (activeLlm):
//   1) 사용자가 '전체 → AI 연결' 화면에서 넣은 자기 키 (이 기기에만 저장: data/byok_store.dart, 서버에는 안 올림)
//   2) 없으면 실행할 때 넣은 키 (flutter run --dart-define-from-file=env/llm.json, 개발·시연용)
//   3) 둘 다 없으면 AI 없이 (준비도는 규칙 계산, 자기소개서·STAR 는 예시 문장)
//
// 모든 서비스를 OpenAI 방식(POST …/chat/completions, Authorization: Bearer 키)으로 불러요.
// BAZE · OpenAI · Gemini(OpenAI 호환 주소) 모두 이 방식을 지원하고, '직접 입력'은 같은 방식의 다른 서비스 주소를 넣으면 돼요.

const bazeEndpoint = 'https://api.baze.co/v1/gateway/chat/completions';

enum LlmProvider { baze, openai, gemini, custom }

class LlmPreset {
  const LlmPreset(this.label, this.endpoint, this.modelHint, this.keyHint);
  final String label;

  /// 비어 있으면 사용자가 주소를 직접 넣어요
  final String endpoint;
  final String modelHint;
  final String keyHint;
}

const llmPresets = <LlmProvider, LlmPreset>{
  LlmProvider.baze: LlmPreset('BAZE', bazeEndpoint, 'BAZE 모델 목록에 있는 이름', 'BAZE 에서 받은 키'),
  LlmProvider.openai: LlmPreset(
    'OpenAI',
    'https://api.openai.com/v1/chat/completions',
    '예: gpt-4o-mini',
    'sk- 로 시작하는 키',
  ),
  LlmProvider.gemini: LlmPreset(
    'Gemini',
    'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
    '예: gemini-2.5-flash',
    'Google AI Studio 에서 받은 키',
  ),
  LlmProvider.custom: LlmPreset('직접 입력', '', '그 서비스의 모델 이름', '그 서비스의 API 키'),
};

class LlmConfig {
  const LlmConfig({
    required this.provider,
    required this.endpoint,
    required this.model,
    required this.apiKey,
  });

  final LlmProvider provider;
  final String endpoint;
  final String model;
  final String apiKey;

  String get label => llmPresets[provider]!.label;

  /// 쓸 수 없는 설정이면 이유 한 줄, 괜찮으면 null
  String? get problem {
    if (apiKey.trim().isEmpty) return '키를 넣어 주세요.';
    if (model.trim().isEmpty) return '모델 이름을 넣어 주세요.';
    return endpointProblem(endpoint);
  }

  bool get ready => problem == null;

  /// 화면에 키를 보여 줄 때: 앞 4자리 · 뒤 4자리만
  String get maskedKey {
    final k = apiKey.trim();
    if (k.length <= 10) return '••••';
    return '${k.substring(0, 4)}••••${k.substring(k.length - 4)}';
  }

  bool sameAs(LlmConfig? o) =>
      o != null && provider == o.provider && endpoint == o.endpoint && model == o.model && apiKey == o.apiKey;

  Map<String, dynamic> toJson() => {
        'provider': provider.name,
        'endpoint': endpoint,
        'model': model,
        'key': apiKey,
      };

  factory LlmConfig.fromJson(Map<String, dynamic> j) {
    final p = LlmProvider.values.asNameMap()['${j['provider']}'] ?? LlmProvider.custom;
    return LlmConfig(
      provider: p,
      endpoint: '${j['endpoint'] ?? llmPresets[p]!.endpoint}'.trim(),
      model: '${j['model'] ?? ''}'.trim(),
      apiKey: '${j['key'] ?? ''}'.trim(),
    );
  }
}

/// 주소 확인. 키가 그대로 실려 가니까 https 만 (개발용 localhost 는 http 도 허용)
String? endpointProblem(String endpoint) {
  final u = Uri.tryParse(endpoint.trim());
  if (u == null || u.host.isEmpty) return '주소를 확인해 주세요. 예: https://…/v1/chat/completions';
  final local = u.host == 'localhost' || u.host == '127.0.0.1';
  if (u.scheme != 'https' && !(local && u.scheme == 'http')) {
    return '키가 그대로 전송돼서 https 주소만 쓸 수 있어요.';
  }
  return null;
}

/// 'https://…/v1/chat/completions' → 'https://…/v1/models' (모델 목록 주소)
Uri modelsUri(String endpoint) {
  var e = endpoint.trim();
  while (e.endsWith('/')) {
    e = e.substring(0, e.length - 1);
  }
  const tail = '/chat/completions';
  final base = e.endsWith(tail) ? e.substring(0, e.length - tail.length) : e;
  return Uri.parse('$base/models');
}

const _buildKey = String.fromEnvironment('LLM_KEY');
const _buildModel = String.fromEnvironment('LLM_MODEL');
const _buildEndpoint = String.fromEnvironment('LLM_ENDPOINT');

/// 실행할 때 넣은 키 (개발·시연용). LLM_ENDPOINT 를 같이 넣으면 BAZE 대신 그 주소로 불러요. 없으면 null
final LlmConfig? buildLlm = _buildKey.isEmpty
    ? null
    : LlmConfig(
        provider: _buildEndpoint.isEmpty ? LlmProvider.baze : LlmProvider.custom,
        endpoint: _buildEndpoint.isEmpty ? bazeEndpoint : _buildEndpoint,
        model: _buildModel,
        apiKey: _buildKey,
      );

/// 로그인한 사용자가 넣은 자기 키. AppState 가 로그인·저장·로그아웃 때 바꿔요 (직접 바꾸지 마세요)
LlmConfig? userLlm;

/// 지금 쓰는 설정: 사용자 키 → 실행할 때 넣은 키 → null(AI 없음)
LlmConfig? get activeLlm => (userLlm?.ready ?? false) ? userLlm : buildLlm;

/// AI 를 쓸 수 있는지 (쓸 키가 있는지)
bool get hasLlmKey => activeLlm != null;
