// AI 에 JSON 답을 받아오는 공통 도우미
//   STAR 정리(star_service) · 자기소개서(essay_service) · 준비도(readiness_ai) · 홈 추천(recommend_ai) · 경험 리포트(report_ai) 에서 써요.
// 어떤 서비스·키·모델로 부를지는 부를 때마다 llm_config.dart 의 activeLlm 을 봐요.
//   → 사용자가 'AI 연결' 화면에서 자기 키(BYOK)를 넣으면 앱을 다시 켜지 않아도 바로 그 키로 불러요.
// 개발할 때는 예전처럼 실행할 때 키를 넣어도 돼요 (사용자 키가 없을 때만 씀):
//   flutter run -d chrome --dart-define-from-file=env/llm.json
// ⚠ 실행할 때 넣은 키는 앱(웹이면 JS 파일) 안에 들어가요. 시연·개발용으로만 쓰고, 일반 사용자는 자기 키를 넣어 쓰게 해요.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'llm_config.dart';

export 'llm_config.dart' show hasLlmKey;

class LlmException implements Exception {
  final String message;
  const LlmException(this.message);
  @override
  String toString() => message;
}

class LlmClient {
  /// [apiKey]·[model]·[endpoint]·[config] 를 주면 그 값으로만 불러요 (테스트·연결 확인).
  /// 안 주면 부를 때마다 지금 설정(activeLlm)을 봐요.
  LlmClient({String? apiKey, String? model, String? endpoint, this.config, http.Client? client})
      : _apiKey = apiKey,
        _model = model,
        _endpoint = endpoint,
        _client = client ?? http.Client();

  final String? _apiKey;
  final String? _model;
  final String? _endpoint;
  final LlmConfig? config;
  final http.Client _client;

  LlmConfig? get _cfg => config ?? activeLlm;
  String get apiKey => _apiKey ?? _cfg?.apiKey ?? '';
  String get model => _model ?? _cfg?.model ?? '';
  String get endpoint => _endpoint ?? _cfg?.endpoint ?? bazeEndpoint;
  String get label => _cfg?.label ?? 'AI';

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $apiKey',
      };

  /// system(규칙) 과 user(재료) 를 보내고 JSON 하나를 받아요. 깨지면 한 번만 다시 요청해요.
  Future<Map<String, dynamic>> askJson({required String system, required String user, double temperature = 0.3}) async {
    if (apiKey.isEmpty) throw const LlmException('AI 키가 없어요. 전체 → AI 연결에서 내 키를 넣어 주세요');
    if (model.isEmpty) throw const LlmException('모델 이름이 없어요. 전체 → AI 연결에서 모델을 정해 주세요');
    final body = jsonEncode({
      'model': model,
      'temperature': temperature,
      'messages': [
        {'role': 'system', 'content': '$system\n\n설명, 마크다운, ``` 없이 JSON 하나로만 답해.'},
        {'role': 'user', 'content': user},
      ],
    });
    for (var attempt = 0; attempt < 2; attempt++) {
      final res = await _send(() => _client.post(Uri.parse(endpoint), headers: _headers, body: body));
      _check(res);
      try {
        final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        final text = data['choices'][0]['message']['content'] as String;
        final a = text.indexOf('{'), b = text.lastIndexOf('}');
        return jsonDecode(text.substring(a, b + 1)) as Map<String, dynamic>;
      } catch (_) {
        // 다음 시도로
      }
    }
    throw const LlmException('AI 답을 읽지 못했어요');
  }

  /// 모델 목록 (OpenAI 방식 GET …/models). 서비스가 목록을 주지 않으면 예외
  Future<List<String>> listModels() async {
    if (apiKey.isEmpty) throw const LlmException('키를 먼저 넣어 주세요');
    final res = await _send(() => _client.get(modelsUri(endpoint), headers: _headers), seconds: 20);
    _check(res);
    Object? data;
    try {
      data = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      data = null;
    }
    final list = data is Map ? data['data'] ?? data['models'] : data;
    if (list is! List) throw const LlmException('모델 목록을 읽지 못했어요. 모델 이름을 직접 넣어 주세요');
    final ids = <String>{
      for (final m in list)
        if (m is Map && (m['id'] ?? m['name']) != null) '${m['id'] ?? m['name']}'.replaceFirst('models/', ''),
    }.toList()
      ..sort();
    return ids;
  }

  /// 연결 확인: 아주 짧은 질문 하나 (토큰 거의 안 씀)
  Future<void> ping() async {
    await askJson(system: '연결 확인용 요청이야.', user: '{"ok": true} 를 그대로 답해.', temperature: 0);
  }

  Future<http.Response> _send(Future<http.Response> Function() request, {int seconds = 45}) async {
    try {
      return await request().timeout(Duration(seconds: seconds));
    } on TimeoutException {
      throw LlmException('$label 응답이 너무 늦어요. 잠시 후 다시 해 주세요');
    } on http.ClientException {
      throw LlmException('$label 에 연결하지 못했어요. 주소와 인터넷을 확인해 주세요 (웹에서는 서비스가 브라우저 요청을 막을 수도 있어요)');
    }
  }

  void _check(http.Response res) {
    switch (res.statusCode) {
      case 200:
        return;
      case 401 || 403:
        throw LlmException('$label 키가 맞지 않거나 권한이 없어요 (${res.statusCode})');
      case 404:
        throw const LlmException('주소나 모델 이름을 확인해 주세요 (404)');
      case 429:
        throw LlmException('$label 사용 한도를 넘었거나 요청이 너무 많아요 (429)');
      default:
        throw LlmException('AI 응답 오류 (${res.statusCode})');
    }
  }
}
