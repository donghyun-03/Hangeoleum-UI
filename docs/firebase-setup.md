# 한걸음 Firebase 연결 가이드

수업자료(24-1 Firebase 설정, 24-2 인증, 25-1 Firestore) 순서를 한걸음 프로젝트에 맞춰 정리했습니다.
**1~4단계는 팀에서 한 명만** 하고, 생긴 파일을 커밋하면 나머지 팀원은 `git pull` 후 5단계만 하면 됩니다.

> 연결 전에도 앱은 그대로 돌아갑니다. `firebase_options.dart` 가 자리표시 상태면 Firebase 연결을 건너뛰고
> 예전처럼 샘플 데이터(메모리 모드)로 실행돼요. CI(analyze·test)도 Firebase 없이 통과합니다.

## 0. 준비물 (한 번만)

```powershell
# Node.js LTS 설치 후 (https://nodejs.org)
npm install -g firebase-tools
firebase login
# 오류가 나면 PowerShell 에서: Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned

dart pub global activate flutterfire_cli
```

## 1. Firebase 프로젝트 만들기 (대표 1명)

```powershell
firebase projects:create hangeoleum-<팀이름>   # 이미 있는 ID면 실패 → 다른 이름 (삭제해도 30일간 ID 재사용 불가)
firebase projects:list                          # 만들어졌는지 확인
```

웹 콘솔(https://console.firebase.google.com)에서 만들어도 됩니다. 팀원은 콘솔 → 프로젝트 설정 → 사용자 및 권한 에서 추가하세요.

## 2. 앱 연결 — flutterfire configure (대표 1명)

**반드시 PowerShell**(VS Code 터미널을 PowerShell 로)에서, 저장소 루트(pubspec.yaml 있는 곳)에서 실행합니다.

```powershell
flutter pub get
flutterfire configure
```

- 프로젝트: 1단계에서 만든 것 선택
- 플랫폼: `android`, `web` (iOS 는 Mac 에서만 빌드되니 필요할 때 추가)
- Android 패키지 이름을 물으면: `kr.hangeoleum.hangeoleum`
- `lib/firebase_options.dart` 를 덮어쓸지 물으면: **yes** (지금 있는 건 자리표시 파일)

끝나면 `lib/firebase_options.dart` 가 진짜 설정으로 **덮어써지고**, `android/app/google-services.json`, `firebase.json` 이 생깁니다.
이 파일들을 커밋하세요. (안에 든 API 키는 비밀번호가 아니라 프로젝트 식별자입니다. 데이터는 보안 규칙이 지킵니다.)

## 3. 패키지 (이미 추가됨)

`pubspec.yaml` 에 `firebase_core ^5`, `firebase_auth ^7`, `cloud_firestore ^7` 을 넣어 두었습니다. `flutter pub get` 만 하면 됩니다.
(Android 는 이 버전부터 API 24 이상이 필요해서 `android/app/build.gradle.kts` 의 minSdk 를 24 이상으로 맞춰 두었어요.)

`pub get` 에서 SDK 버전이 안 맞는다고 나오면 `flutter upgrade` 로 Flutter 를 올리거나,
위 세 줄을 지우고 `flutter pub add firebase_core firebase_auth cloud_firestore` 로 지금 Flutter 에 맞는 버전을 받으세요.

## 4. 콘솔에서 서비스 켜기 (대표 1명)

모든 서비스는 **콘솔 → 빌드(Build)** 에서 먼저 켜야 쓸 수 있습니다.

1. **Authentication** → 시작하기 → 로그인 방법 → **이메일/비밀번호** 사용 설정
2. **Firestore Database** → 데이터베이스 만들기 → 위치 `asia-northeast3 (서울)` → **프로덕션 모드**
3. Firestore → **규칙** 탭 → 저장소의 `firestore.rules` 내용을 그대로 붙여 넣고 **게시**

> 테스트 모드(`allow read, write: if true`)는 30일 뒤 막히고, 그동안은 누구나 데이터를 지울 수 있어서 쓰지 않습니다.

## 5. 실행 (팀원 모두)

```powershell
git pull
flutter pub get
flutter run -d chrome
```

- 회원가입(비밀번호 6자 이상) → 콘솔 Authentication 에 계정이 생기고, Firestore 에 `Users/{uid}` 문서가 생깁니다.
- 로그아웃 후 같은 계정으로 로그인하면 진단·기록·스크랩·홈 진행 상황이 그대로 돌아옵니다.
- 앱을 다시 켜면 마지막 로그인으로 자동으로 들어갑니다.
- 로그인 화면 아래 **개발용 미리보기 버튼**은 지금처럼 샘플 사용자로 들어가며, 서버에 저장하지 않습니다.
- Firebase 를 일부러 끄고 실행: `flutter run -d chrome --dart-define=USE_FIREBASE=false`

## 저장 구조

| 경로 | 내용 | 누가 |
| --- | --- | --- |
| `Users/{uid}` | 회원 정보(이름·학력·성적·어학·자격증…), `profile`(진단 답·AI 준비도·튜토리얼·끌리는 것), `home`(STEP 2~4 완료/그만둠, 홈에 추가한 공고, 미션 상태) | 본인만 |
| `Users/{uid}/Records/{id}` | 활동 기록 (원문 + STAR + 첨부 목록) | 본인만 |
| `Users/{uid}/Scraps/{공고id}` | 스크랩 · 지원현황(단계·메모) | 본인만 |
| `Users/{uid}/TeamApplications/{글id}` | 내가 보낸 팀 신청 | 본인만 |
| `Users/{uid}/Essays/{id}` | 저장한 자기소개서 (목표 기업·직무·회사 유형, 문항·글자 수, 글, 근거 활동 제목·날짜) | 본인만 |
| `TeamPosts/{id}` | 팀원 모집 글 | 로그인한 사람 모두 읽기, 글쓴이만 수정 |
| `TeamPosts/{id}/Applications/{신청자uid}` | 들어온 팀 신청 (역할·시간·한마디·함께 보낸 기록 STAR, 상태) | 신청자가 씀, 팀장·신청자만 읽음, 팀장은 상태만 바꿈 |
| `PublicProfiles/{uid}` | 팀원 프로필에 보이는 공개 정보 (이름·소개·관심 분야·단계·완료 미션) | 로그인한 사람 모두 읽기, 본인만 씀 |
| `Programs/{id}` | 활동기관이 등록한 프로그램 | 로그인한 사람 모두 읽기, 등록한 기관만 수정 |
| `JobPostings/{saramin_공고번호}` | STEP 4 채용 공고 (사람인 크롤링) | 로그인한 사람 읽기만, 크롤러만 씀 |
| `CompanyCriteria/{회사__직무}` | 관심기업 공고 기준 (학력·학점·어학·자격증·기술·포트폴리오/협업 비율) | 로그인한 사람 읽기만, 크롤러만 씀 |
| `CrawlRequests/{회사__직무}` | 앱 → 크롤러 "이 회사 공고 기준 가져와 주세요" | 로그인한 사람 요청, 크롤러가 처리 |
| `YouthPolicies/{정책번호}` | 온통청년 청년정책 (STEP 3 · 마감 임박 · 새 소식, `lists`·`rank` 필드로 구분) | 누구나 읽기만, 하루 한 번 스크립트가 씀 |

컬렉션은 대문자·복수, 문서·필드는 소문자로 지었습니다 (수업자료 규칙).

## 6. STEP 4 공고 크롤링 → 서버에 올리기

STEP 4 채용 공고와 관심기업 준비도 기준은 크롤러가 Firestore 에 올리고, 앱은 읽기만 합니다.
서버에 공고가 없으면 앱은 STEP 4 샘플 공고와 러프 기준을 그대로 씁니다. 판단 기준은 [readiness-criteria.md](readiness-criteria.md)에 정리했어요.

**준비 (대표 1명, 한 번만)**

1. Firebase 콘솔 → 프로젝트 설정 → 서비스 계정 → **새 비공개 키 생성** → JSON 을 **저장소 밖**에 저장 (절대 커밋 X)
2. `pip install -r tool/requirements.txt`

**내 PC 에서 실행**

```powershell
# 회사(·직무) 공고 모으기 → JSON (저장소 밖 폴더)
python tool/crawl_postings.py --company 네이버 --job 백엔드 --field IT·데이터 --out ../hangeoreum_data/postings
# Firestore 에 올리기 (--dry-run 을 붙이면 올리지 않고 출력만)
python tool/upload_to_firestore.py --key ../keys/hangeoleum-admin.json ../hangeoreum_data/postings/*.json
# 앱에서 들어온 요청(CrawlRequests) 처리 · 마감 지난 공고 지우기
python tool/upload_to_firestore.py --key ../keys/hangeoleum-admin.json --requests
python tool/upload_to_firestore.py --key ../keys/hangeoleum-admin.json --prune
```

**GitHub 에서 실행 (PC 없이)**

1. 저장소 Settings → Secrets and variables → Actions → `FIREBASE_SERVICE_ACCOUNT` 에 키 JSON 내용 전체를 붙여 넣기
2. Actions → **공고 수집** → Run workflow → mode 선택 (`requests` 요청 처리 / `company` 회사 하나 수집 / `prune` 정리)

이 수동 실행도 아래 7번의 `DAILY_SYNC_ENABLED` 변수가 `true` 일 때만 돌아요.

## 7. 하루 한 번 자동 갱신 (온통청년 정책 + 공고) — 지금은 꺼져 있음

`tool/daily_sync.py` 하나가 순서대로 처리하고, `.github/workflows/daily-sync.yml` 이 매일 한국 시간 새벽 5시 17분에 부릅니다.

| 작업 | 하는 일 | 하루 양 |
| --- | --- | --- |
| `ontong` | 온통청년 정책 전체 받기 → 변환 → STEP 3·마감 임박·새 소식 고르기 → `YouthPolicies` | API 약 30~40번 호출, Firestore 쓰기는 바뀐 문서만 (보통 수십 건) |
| `feed` | 관심 분야 16개별 신입 공고 → `JobPostings` (STEP 4 가 관심기업 없이도 채워짐, 추천순에서 내 관심 분야가 먼저) | 사람인 요청 약 32번(검색 16 + 상세 16), 분야당 최대 4건 · 5일 동안 다시 안 보이면 지움 |
| `requests` | 앱에서 들어온 `CrawlRequests` 처리 | 최대 3건 |
| `recrawl` | 수집한 지 7일 지난 `CompanyCriteria` 다시 수집 | 최대 2건 |
| `prune` | 마감 지난 `JobPostings` 지우기 | — |

**안전장치 (토큰·요청 아끼기)** — 아래가 다 갖춰져야 실제로 돕니다.

1. 저장소 변수 `DAILY_SYNC_ENABLED` = `true` (없거나 다른 값이면 workflow 의 job 자체가 건너뛰어짐)
2. 스크립트 실행에 `--run` 과 환경변수 `HANGEOLEUM_SYNC_ENABLED=1` 이 둘 다 있어야 함 (없으면 계획만 출력)
3. Secrets `FIREBASE_SERVICE_ACCOUNT`, `ONTONG_API_KEY`

켜는 법: 저장소 Settings → Secrets and variables → Actions → **Variables** 탭 → New repository variable → `DAILY_SYNC_ENABLED` / `true`.
끄는 법: 값을 `false` 로 바꾸거나 지우기. 처음엔 Actions → **하루 한 번 갱신** → Run workflow 에서 `dry_run` 을 켜고 한 번 돌려 보세요.

```powershell
python tool/daily_sync.py                       # 계획만 출력 (아무것도 안 부름)
python tool/daily_sync.py --from-raw ../hangeoreum_data/raw/ontong_youth_policies.json   # 받아 둔 raw 로 고르기만 확인 (API 안 씀)
python tool/test_daily_sync.py                  # 테스트 (네트워크·Firebase 안 씀)
```

서버에 정책이 아직 없으면 앱은 `lib/data/ontong_programs.dart`(만든 날 기준 정책)를 그대로 씁니다.
> 사람인 수집: 피드(검색 16 + 상세 16) + 관심기업 요청 3건 + 다시 수집 2건, 요청 사이 3초, robots.txt 확인.
> 바로 채워 보고 싶으면 Actions → **공고 수집** → `mode = feed` 로 수동 실행 (이것도 `DAILY_SYNC_ENABLED` 가 `true` 여야 함).

## 코드 구조

```
lib/firebase_options.dart        flutterfire configure 가 덮어쓰는 파일 (지금은 자리표시)
lib/data/backend.dart            서버 인터페이스 (AppState 는 이것만 봄)
lib/data/firebase_backend.dart   Firebase 구현 — Auth 로그인·가입, Firestore 읽기/쓰기
lib/data/json_codec.dart         모델 ↔ Map 변환 (toJson / fromJson), 크롤링 공고 → STEP 4 카드
lib/models/posting_criteria.dart 관심기업 공고 기준 + 회사 맞추기 (criteriaKey 는 크롤러와 같은 규칙)
tool/crawl_postings.py           사람인 공고 수집 → 기준 추출 (tool/posting_requirements.py)
tool/upload_to_firestore.py      수집 결과 → Firestore, 앱 요청 처리, 마감 공고 정리, 온통청년 정책 올리기
tool/ontong_pipeline.py          온통청년 수집·변환·고르기 (hangeoreum_data 스크립트를 옮김, 코드표 tool/ontong_codes.json)
tool/daily_sync.py               하루 한 번 갱신 (기본은 계획만 출력)
.github/workflows/crawl.yml      GitHub Actions '공고 수집' (수동 실행)
.github/workflows/daily-sync.yml GitHub Actions '하루 한 번 갱신' (DAILY_SYNC_ENABLED 켜야 동작)
lib/state/app_state.dart         signIn / signUp / restoreSession, 각 액션 끝에서 _push 로 서버 저장
firestore.rules                  Firestore 보안 규칙
test/backend_test.dart           가짜 서버(FakeBackend)로 저장·불러오기·공고 기준 요청 흐름 테스트
test/posting_criteria_test.dart  공고 기준/러프 기준 준비도, 관심 분야 → 묶음, 크롤링 공고 카드 테스트
tool/test_posting_requirements.py 크롤러·업로더 테스트 (python tool/test_posting_requirements.py)
tool/test_daily_sync.py          온통청년 변환·고르기·올리기, 실행 잠금 테스트
```

화면 쪽은 바뀐 게 거의 없습니다. 지금처럼 `context.read<AppState>().saveRecord(r)` 같은 액션을 부르면,
서버에 로그인한 상태일 때 자동으로 Firestore 에도 저장됩니다. **새 데이터를 저장하는 기능을 만들 때는**
AppState 액션 안에서 `_push((b, uid) => b.저장함수(uid, 값))` 한 줄을 추가하고, `Backend` 에 함수를 하나 늘리면 됩니다.

## 무료(Spark) 범위와 아직 안 한 것

| 서비스 | Spark(무료) | 한걸음에서 |
| --- | --- | --- |
| Authentication | MAU 5만 명 | ✅ 이메일/비밀번호 |
| Admin SDK (크롤러 업로드) | Firestore 쓰기 한도 안에서 무료 | ✅ `tool/upload_to_firestore.py`, `tool/daily_sync.py` (GitHub Actions 에서 실행 → Blaze 필요 없음) |
| Cloud Firestore | 저장 1GiB, 하루 읽기 5만·쓰기 2만·삭제 2만 | ✅ 로그인할 때 한 번에 읽고, 바뀔 때만 씀 |
| Cloud Storage | Spark 에선 불가, Blaze 가입 필요 (미국 리전 5GB 무료) | ⏳ 기록 첨부파일 업로드 — 지금은 파일 이름·경로만 저장 |
| Cloud Functions | Blaze 필수 | ⏳ BAZE(AI) 호출을 앱에서 서버로 옮기기 (키 숨기기) |

## 8. 팀 신청 · 공개 프로필 · 자동 로그인 · 이메일 인증

| 기능 | 어떻게 | 코드 |
| --- | --- | --- |
| 팀 신청 수락/거절 | 신청하면 `Users/{uid}/TeamApplications`(내 목록)와 `TeamPosts/{글}/Applications/{uid}`(팀장용)에 같이 저장. 팀장은 내 모집 글 화면에서 수락·거절, 수락하면 글의 `memberIds`·`current` 도 바뀜. 신청자는 로그인할 때 결과를 받아 '참여 확정'이 됨 | `AppState.applyTeam / loadApplicants / decideApplicant`, `team_apply_screen.dart` |
| 함께 보낸 기록 | 신청할 때 고른 기록만 제목·STAR 요약으로 신청 문서에 넣음 (원문·첨부 X). 팀장만 볼 수 있음 | `sharedRecordToJson` |
| 공개 프로필 | 내 정보·미션·기록 수가 바뀌면 `PublicProfiles/{uid}` 에 씀 (바뀐 게 없으면 안 씀). 팀 글의 팀장·팀원·신청자 중 샘플이 아닌 사람은 여기서 읽음 | `AppState._pushPublicProfile / memberById` |
| 자동 로그인 | 체크하면 다음 실행 때 로그인을 이어 감. 끄고 로그인하면 다음 실행 때 남은 로그인을 지우고 로그인 화면. 값은 이 기기에만 저장 (`shared_preferences`) | `lib/data/local_prefs.dart`, `AppState.restoreSession` |
| 이메일 인증 | 가입하면 한국어 인증 메일 발송. 인증 전이면 내 정보 화면 위에 '다시 보내기 / 인증했어요' 카드. 인증 안 해도 앱은 다 쓸 수 있음 | `EmailVerifyCard`, `AppState.sendEmailVerification / checkEmailVerified` |

규칙이 바뀌었으니 **`firestore.rules` 를 콘솔 규칙 탭에 다시 붙여 넣고 게시**해야 팀 신청·공개 프로필이 저장돼요.

## 9. AI 키 넣고 실행

```powershell
copy env\llm.example.json env\llm.json     # 처음 한 번. env/llm.json 에 BAZE 키·모델 이름 넣기 (깃에 안 올라감)
flutter run -d chrome --dart-define-from-file=env/llm.json
```

| AI 기능 | 언제 부르나 | 토큰 아끼기 |
| --- | --- | --- |
| STAR 정리 | 기록 쓸 때 | 결과는 기록에 저장 |
| 준비도 + 홈 추천 활동 | 홈이 보일 때 | 재료가 같으면 안 부름, 결과는 `profile.readiness` 에 저장 |
| 자기소개서 | 자기소개서 화면에서 버튼 누를 때 | 마음에 드는 글은 '저장' → `Users/{uid}/Essays` (다시 부를 필요 없음) |
| 경험 리포트 (강점·추천 직무·보완할 점) | 경험 리포트 화면 열 때 | 기록이 같으면 안 부름, 결과는 `profile.report` 에 저장 |

키 없이 실행하면 모두 규칙(예시)으로 동작해요. 이렇게 넣은 키는 앱 안에 들어가니(웹은 JS 파일) 시연·개발용으로만 쓰고,
배포할 때는 Cloud Functions(Blaze) 같은 서버에서 부르도록 옮겨야 해요.

그 밖에 남은 일
- 모집 글 수정·마감, 팀장이 신청을 받았을 때 푸시 알림 (지금은 STEP 2 카드에 '새 신청 n' 배지)
