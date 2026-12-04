# AI 연결 (BYOK: 사용자가 자기 AI 키를 넣어 쓰기)

일반 사용자는 **전체 탭 → AI 연결**에서 자기 AI 키를 넣고 앱의 AI 기능을 씁니다.
STAR 정리 · 준비도 · 홈 활동 추천 · 경험 리포트 · 자기소개서가 모두 그 키로 돌아가요.

## 어떤 키를 쓰나요

| 순서 | 키 | 어디에 있나 |
|---|---|---|
| 1 | 사용자가 넣은 자기 키 | 그 기기(휴대폰·브라우저)에만 저장. 계정마다 따로 |
| 2 | 실행할 때 넣은 키 (개발·시연용) | `flutter run --dart-define-from-file=env/llm.json` |
| 3 | 없음 | 준비도는 규칙 계산, STAR·자기소개서는 예시 문장 |

코드: `lib/services/llm_config.dart` 의 `activeLlm`. `LlmClient` 는 부를 때마다 이 값을 봐서, 키를 저장하면 앱을 다시 켜지 않아도 바로 바뀌어요.

## 고를 수 있는 서비스

모두 OpenAI 방식(`POST …/chat/completions`, `Authorization: Bearer 키`)으로 불러요.

| 서비스 | 주소 |
|---|---|
| BAZE | `https://api.baze.co/v1/gateway/chat/completions` |
| OpenAI | `https://api.openai.com/v1/chat/completions` |
| Gemini | `https://generativelanguage.googleapis.com/v1beta/openai/chat/completions` (Google AI Studio 키) |
| 직접 입력 | 같은 방식을 지원하는 다른 서비스 주소 (https 만, 개발용 localhost 는 http 허용) |

화면의 **모델 목록 불러오기**는 `…/models` 를 불러서 고를 수 있게 해 주고, **연결 확인**은 아주 짧은 질문 하나를 보내서 키·모델이 맞는지 봅니다.

## 저장과 보안

- 키는 `shared_preferences` 에 `byok.<사용자 id>` 이름으로 저장해요 (`lib/data/byok_store.dart`). **Firebase 에는 올리지 않아요.**
- 로그아웃하면 내려놓고, 같은 기기에서 다시 로그인하면 이어서 써요. "이 기기에서 내 키 지우기"로 지울 수 있어요.
- 웹이면 브라우저 저장소라서 그 브라우저를 쓰는 사람은 볼 수 있어요. 화면에 "공용 PC 에서는 다 쓰고 지우기"를 안내해요.
  더 안전하게 하려면 `ByokStore` 만 `flutter_secure_storage` 같은 보안 저장소로 바꾸면 돼요. (안드로이드 최소 SDK·윈도우 빌드 조건을 확인하고 넣으세요)
- 웹에서는 서비스에 따라 브라우저에서 바로 부르는 것을 막을 수 있어요(CORS). 그때는 에러 문구로 안내해요.

## 개발할 때

예전처럼 `env/llm.json` 에 키를 넣고 실행하면 됩니다. BAZE 말고 다른 서비스로 개발하려면 `LLM_ENDPOINT` 에 주소를 넣어요.

```json
{
  "LLM_KEY": "키",
  "LLM_MODEL": "모델 이름",
  "LLM_ENDPOINT": ""
}
```

테스트: `test/byok_test.dart`
