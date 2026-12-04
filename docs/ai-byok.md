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

## 키만 넣으면 연결돼요

사용자는 키만 붙여 넣고 **연결하기**를 누릅니다. 서비스·주소·모델은 앱이 정해요 (`lib/services/llm_connect.dart`).

1. 키 모양으로 서비스 알아보기

   | 키 | 서비스 | 주소 |
   |---|---|---|
   | `AIza…` | Gemini | `https://generativelanguage.googleapis.com/v1beta/openai/chat/completions` |
   | `sk-…` | OpenAI (거절되면 BAZE 로 한 번 더) | `https://api.openai.com/v1/chat/completions` |
   | 그 밖 | BAZE (학교에서 받은 키) | `https://api.baze.co/v1/gateway/chat/completions` |

   키는 알아본 서비스에만 보내요. (Gemini 키를 다른 회사로 보내 보지 않음)
2. 그 서비스의 모델 목록(`…/models`)에서 싸고 빠른 모델을 골라요. (Gemini 는 flash, OpenAI 는 mini)
3. 아주 짧은 질문 하나로 답이 오는지 확인하고 저장해요.

**고급 설정**에서 모델을 바꾸거나, OpenAI 방식(chat/completions)을 지원하는 다른 서비스 주소를 직접 넣을 수 있어요.

키가 없는 사람에게는 화면에서 **Gemini 무료 키 받는 법**(Google AI Studio → API 키 만들기 → 붙여 넣기)을 안내해요.
ChatGPT·Gemini 앱 구독은 API 와 별개라서 구독만으로는 키가 생기지 않아요.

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
