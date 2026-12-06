// 준비도 AI 판단 — 준비도, 5개 항목(포트폴리오·성적·어학·직무 역량·자격증)과 항목 비중, 지금 채우면 좋은 것을 AI(BAZE)가 정합니다.
// 키: 사용자가 '전체 → AI 연결'에서 넣은 자기 키(BYOK), 없으면 실행할 때 넣은 키 (services/llm_config.dart)
// 키가 없거나 AI가 실패하면 규칙 계산(readiness_service.dart) 결과를 그대로 씁니다.
//
// 비용: 한 번 판단에 BAZE 1회 호출. 홈 추천 활동도 같은 호출에서 함께 고릅니다(예전엔 2번 → 1번, 2026-11-18 주아: 느려서).
// 처음 들어왔을 때, 학점·어학·자격증·진단 답이 바뀌었을 때, 활동을 완료했을 때, 활동 기록을 썼을 때만 다시 물어봅니다.
// 그 밖에는 저장해 둔 판단(Users/{uid}.profile.readiness)을 그대로 보여 줘요. (AppState.refreshReadiness)

import 'dart:convert';

import '../models/diagnosis_profile.dart';
import '../models/models.dart';
import '../models/posting_criteria.dart';
import 'llm_client.dart';
import 'readiness_service.dart';
import 'recommend_ai.dart';

/// AI 에게 넘기는 재료
class ReadinessInput {
  const ReadinessInput({
    required this.user,
    required this.diagnosis,
    required this.records,
    required this.acceptedTeams,
    required this.doneTeamIds,
    this.doneActivities = const [],
    this.applications = const [],
    this.likes = const [],
    this.needsDirection = false,
    this.candidates = const [],
    this.posting,
  });

  /// 관심기업 공고에서 모은 기준 (AppState.targetCriteria). null 이면 러프 기준
  final PostingCriteria? posting;

  /// 홈 추천 활동 후보(STEP 1~4). 있으면 같은 호출에서 AI 가 최대 3개를 같이 고릅니다.
  /// signature 에는 넣지 않습니다. (후보 목록은 준비도 결과로 만들어져서 넣으면 서로 물고 돕니다)
  final List<HomeRecommendation> candidates;

  ReadinessInput withCandidates(List<HomeRecommendation> c) => ReadinessInput(
        user: user,
        diagnosis: diagnosis,
        records: records,
        acceptedTeams: acceptedTeams,
        doneTeamIds: doneTeamIds,
        doneActivities: doneActivities,
        applications: applications,
        likes: likes,
        needsDirection: needsDirection,
        candidates: c,
        posting: posting,
      );

  /// 분야·기업·직무를 정말 모르는 사람인지 (AppState.needsDirection). true 일 때만 방향 추천을 받습니다.
  final bool needsDirection;

  final AppUser user;

  /// 관심 찾기 카드에서 적은 "끌리는 것" (분야·기업을 모를 때 AI 추천 재료)
  final List<String> likes;
  final DiagnosisProfile diagnosis;
  final List<ActivityRecord> records;
  final List<TeamPost> acceptedTeams;
  final Set<String> doneTeamIds;

  /// 홈에서 완료한 STEP 3·4 활동 (교육·공모전·공고). "제목 (기관)"
  final List<String> doneActivities;

  /// 취업 지원현황 (AppState.applicationSummary): '회사 · 공고 · 단계 · 자소서 제출'
  final List<String> applications;

  /// 재료를 한 줄로 묶은 값 (재료가 같은지 비교할 때). 앱은 이제 이 값 대신 재료가 바뀌는 순간에 표시해 둬요(AppState._markReadinessStale).
  String get signature => jsonEncode({
        'd': diagnosis.answers,
        'e': user.education,
        'm': user.major,
        'g': [user.gpa, user.gpaScale, user.schoolGrade],
        'l': [for (final l in user.languages) '${l.exam}:${l.score}'],
        'c': [for (final c in user.certificates) c.name],
        'r': [for (final r in records) '${r.id}:${r.title}:${r.star.r}:${r.attachments.length}'],
        't': [for (final p in acceptedTeams) '${p.id}:${doneTeamIds.contains(p.id)}'],
        'o': doneActivities,
        'ap': applications,
        'k': likes,
        // 공고 기준이 새로 들어오거나 다시 수집되면 AI 판단도 다시 받습니다.
        'p': posting == null ? null : '${posting!.key}:${posting!.fetchedAt}:${posting!.postingCount}',
      });

  ReadinessResult ruleResult() => ReadinessService.evaluate(
        user: user,
        diagnosis: diagnosis,
        records: records,
        acceptedTeams: acceptedTeams,
        doneTeamIds: doneTeamIds,
        posting: posting,
      );
}

abstract class ReadinessJudge {
  /// 실패하면 예외를 던집니다. (부르는 쪽에서 규칙 결과를 계속 씁니다)
  Future<ReadinessResult> judge(ReadinessInput input);
}

class BazeReadinessJudge implements ReadinessJudge {
  BazeReadinessJudge({LlmClient? client}) : _client = client ?? LlmClient();
  final LlmClient _client;

  static const system = '''너는 쉬었음 청년의 취업 준비도를 판단하는 커리어 코치야.
사용자 정보와 활동 기록을 보고, 목표(희망 기업 유형·기업·직무, 없으면 관심 분야)에 비춰 항목별로 얼마나 준비됐는지 판단해.

항목 5개 (key): portfolio(포트폴리오: 결과물로 보여 줄 수 있는 활동), grades(성적: 학점), language(어학), job_skill(직무 역량: 희망 직무와 관련된 경험·교육, 공기업이면 NCS 같은 필기 준비 포함), certificate(자격증)
- weight: 이 목표(기업·직무)가 실제 채용에서 그 항목을 얼마나 보는지 0~100. 5개를 더하면 100.
  · 목표 회사·직무를 보고 정해. 자격증을 거의 안 보는 곳(스타트업, 디자인·영상 등)은 certificate 를 0~5, 자격증이 필수이거나 가산점이 큰 곳(공기업 사무 등)은 높게.
  · 공기업은 블라인드 채용이라 portfolio 를 낮게. 학력 무관 채용이면 grades 를 낮게.
  · 참고 비중을 출발점으로 쓰고, 크게 다르게 줄 때는 이유가 분명해야 해.
- score: 0~100. 100 = 목표 기업 신입 합격자 수준. 80 이상 충족, 40~79 일부, 40 미만 부족.
- 아주 엄격하게 매겨. 후하게 주지 마. 처음 시작하는 사람은 대부분 0~20점이야.
  · 근거가 없으면 0점. 말로만 한 기록 하나는 최대 10점, 숫자 결과가 있는 기록은 최대 20점, 첨부·수료증·완료가 있는 결과물이 여러 개 쌓여야 60점을 넘을 수 있어.
  · 생활 습관·동네 모임·단순 교육 수강처럼 직무와 거리가 먼 기록은 job_skill·portfolio 에 거의 반영하지 마.
  · 희망 직무가 없으면 job_skill 은 최대 30점. 분야도 없으면 최대 10점.
  · 학점·어학은 목표 대비로만 판단하고, 입력이 없으면 0점.
  · 어학은 서류 커트라인을 넘으면 기본 충족(70점 이상)이야. 커트라인을 넘었는데 낮게 주지 마. 아래 "규칙 참고 점수"에서 10점 넘게 벗어나지 마. 성적도 마찬가지.
  · 자격증은 목표 회사·직무가 실제로 보는 자격증인지로 판단해. 상관없는 자격증은 조금만.
- 없는 경험을 지어내지 마.
- 대학을 다니지 않았으면 grades 는 applicable=false.
- gaps: 부족한 점 최대 3개, 쉬운 말 한 문장씩. evidence: 반영한 기록·성적 제목.
- next_action: 이 항목을 채우려면 지금 할 일 한 줄 (25자 이내).

기준은 [목표 기준]의 "기준 출처"를 따라.
- 관심기업 실제 공고: [공고 기준]에 적힌 값이 최우선이야. 학점·어학은 공고 필수 기준 대비로, certificate 는 공고에 나온 자격증, job_skill 은 공고에 자주 나온 기술·직무를 기록과 직접 대조해서 매겨.
  · 공고가 언급하지 않는 항목(예: 어학 기준 없음, 자격증 언급 없음)은 weight 를 낮게. 포트폴리오·협업 언급 비율이 높으면 portfolio 를 높게.
  · "공고가 원하는 관련 경험"·"경험 종류"를 기록과 직접 대조해. 공고가 원하는 경험(예: 인턴, 데이터 분석 프로젝트)이 기록에 있으면 job_skill·portfolio 근거로 쓰고 evidence 에 적어. 없으면 gaps 에 그 경험을 쉬운 말로 적고, next_action 은 그 경험을 쌓을 작은 한 걸음으로.
  · 공고 본문을 못 읽었거나(본문 0건) 공고가 1건뿐이면 참고 비중에서 크게 벗어나지 마.
  · [지원 자격]에 학력 조건이 있으면 점수와 따로 summary 첫마디로 알려 줘. 학력 때문에 점수를 깎지는 마.
- 러프 기준(기업 유형별 앱 기준값): 실제 공고가 아니야. 회사 이름이 있어도 그 회사 기준을 아는 척 지어내지 말고, 기업 유형·분야의 일반적인 신입 기준으로 판단해.

지금 상황(하루 상태 단계·하루 투자 시간)은 점수와 weight 에 넣지 마. 점수는 "목표 기업 기준까지 얼마나 왔나"만 뜻해.
- 상황은 fill·next_action 의 크기에만 반영해. 생활 리듬·사람 만나기 단계이거나 하루 10분이면 10분 안에 끝나는 한 걸음으로.

종합 준비도 score: 항목 점수에 "참고 비중"을 곱해 더한 값. 그보다 높게 주지 마.
fill: 지금 채우면 좋은 것 하나. 채웠을 때 준비도가 가장 많이 오르고 지금 해볼 만한 항목.
- 사용자 단계가 "생활 리듬" 이면 큰 활동(프로젝트·공모전) 대신 생활 리듬 활동을, "사람 만나기" 면 교류 활동을 title 로 줘.
- title 은 "항목: 할 일" 형식 30자 이내, reason 은 왜 이걸 먼저 하면 좋은지 한 문장.
summary: 사용자에게 건네는 격려 섞인 총평 한 문장. 점수가 낮아도 기죽지 않게.

direction: [방향 추천 필요] 가 "예"일 때만 채워. "아니오"면 null.
- 사용자가 적은 "끌리는 것", 전공, 학력, 하루 상태를 보고 완전 처음부터 방향을 잡아 줘.
- fields: 어울리는 분야 1~2개 (IT·데이터 / 디자인·영상 / 사무·행정 중에서).
- jobs: 처음 해 보기 좋은 구체적인 직무 3개. why 는 그 사람 정보와 연결해 한 문장.
- company_types: 시작하기 좋은 기업 유형 1~2개 (스타트업 / 중소기업 / 중견기업 / 대기업 / 공기업·공공기관 중에서), why 한 문장.
- message: 부담 없이 "한 달만 해 봐요" 하고 격려하는 두 문장. 의욕이 낮아 보이면(생활 리듬 단계·하루 10분) 더 작게 시작하자고 해.

picks: [추천 후보] 가 있으면 그중에서 지금 이 사람에게 맞는 활동을 골라. 없으면 [].
${BazeRecommendJudge.rules}
말투는 "~해요" 체.''';

  static const _shape = '''{"score":0,"summary":"",
"areas":[{"key":"portfolio","score":0,"weight":25,"applicable":true,"gaps":[""],"evidence":[""],"next_action":""}],
"fill":{"key":"portfolio","title":"","reason":""},
"direction":{"message":"","fields":[""],"jobs":[{"name":"","why":""}],"company_types":[{"name":"","why":""}]},
"picks":[{"id":"","reason":""}]}''';

  /// [공고 기준] 블록. 러프 기준이면 빈 문자열
  static String postingLines(PostingCriteria? p, List<String> eligibility) {
    if (p == null) return '';
    String list(List<String> v) => v.isEmpty ? '언급 거의 없음' : v.join(', ');
    return [
      '[공고 기준] ${p.basisLabel} · 본문을 읽은 공고 ${p.detailCount}건',
      '- 필수 학력: ${p.education?.label ?? '알 수 없음'}',
      '- 필수 학점: ${p.minGpa == null ? '언급 거의 없음' : '${p.minGpa} / 4.5 이상'}',
      '- 어학: ${p.minEnglish != null ? '필수 토익 환산 ${p.minEnglish}점 이상' : (p.englishPreferred ? '우대만 있음' : '언급 거의 없음')}',
      '- 공고에 나온 자격증: ${list(p.certificates)}',
      '- 공고에 자주 나온 기술·직무: ${list(p.skills)}',
      '- 포트폴리오·깃허브 언급 ${(p.portfolioRate * 100).round()}% · 협업 언급 ${(p.teamworkRate * 100).round()}%',
      '- 경력 조건: ${list(p.careers)}',
      // 관련 경험: 직무 역량·포트폴리오를 판단할 때 기록과 직접 대조
      '- 공고가 원하는 관련 경험: ${list(p.experiences)}',
      '- 경험 종류(언급한 공고 비율): ${p.experienceRates.isEmpty ? '언급 거의 없음' : p.experienceRateLabel}',
      '[지원 자격] ${eligibility.isEmpty ? '특이사항 없음' : eligibility.join(' / ')}',
    ].join('\n');
  }

  static String userPrompt(ReadinessInput i, ReadinessResult rule) {
    final u = i.user;
    final t = rule.target;
    final records = [
      for (final r in i.records)
        '- ${r.date} ${r.title} | 행동: ${r.star.a} | 결과: ${r.star.r}'
            '${r.attachments.isEmpty ? '' : ' | 첨부 ${r.attachments.length}개'}',
    ];
    final teams = [
      for (final p in i.acceptedTeams) '- ${p.title} (${i.doneTeamIds.contains(p.id) ? '완료' : '진행 중'})',
    ];
    final weights = [for (final a in rule.areas) '${readinessAreaKey[a.area]} ${(a.weight * 100).round()}'].join(', ');
    final lang = ReadinessService.bestLanguage(u.languages);
    return '''${i.diagnosis.toPromptContext()}

[사용자 정보]
- 학력: ${u.education} / 전공: ${u.major}
- 사는 지역: ${u.address.trim().isEmpty ? '미입력' : u.address.trim()}
- 학점: ${u.gpa == null ? '미입력' : '${u.gpa} / ${u.gpaScale}'}${ReadinessService.isHighSchool(u.education) ? '\n- 고교 내신 평균: ${u.schoolGrade == null ? '미입력' : '${u.schoolGrade}등급 (1~9등급, 낮을수록 좋음)'}' : ''}
- 어학: ${u.languages.isEmpty ? '없음' : u.languages.map((l) => '${l.exam} ${l.score}').join(', ')}${lang == null ? '' : ' (가장 좋은 성적 토익 환산 약 ${lang.$2}점)'}
- 자격증: ${u.certificates.isEmpty ? '없음' : u.certificates.map((c) => c.name).join(', ')}
- 지금 단계: ${userStageLabel[rule.stage]}
- 끌리는 것(직접 적음): ${i.likes.isEmpty ? '없음' : i.likes.join(', ')}

[목표 기준]
- 기준: ${t.label}${t.interestName != null && t.interestName != t.field ? ' (관심 분야 상세: ${t.interestName})' : ''}
- 기준 출처: ${t.fromPosting ? '관심기업 실제 공고 — ${t.basisLabel}' : '러프 기준 (기업 유형별 앱 기준값, 실제 공고 아님)'}
- 목표 학점 ${t.gpa45} / 4.5
- 어학: 서류 커트라인 토익 ${t.toeicCutoff}점 정도, 목표 ${t.toeic}점
- 방향 추천 필요: ${i.needsDirection ? '예' : '아니오'}
- 참고 비중(합 100): $weights
${postingLines(t.posting, rule.eligibility)}

[활동 기록 ${records.length}개]
${records.isEmpty ? '- 없음' : records.join('\n')}

[한걸음 팀 프로젝트]
${teams.isEmpty ? '- 없음' : teams.join('\n')}

[완료한 교육·공모전·공고]
${i.doneActivities.isEmpty ? '- 없음' : i.doneActivities.map((t) => '- $t').join('\n')}

[취업 지원현황 (회사 · 공고 · 진행 단계)]
${i.applications.isEmpty ? '- 없음' : i.applications.map((t) => '- $t').join('\n')}
(서류·면접까지 간 공고는 그 직무 준비가 어느 정도 됐다는 신호, 불합격이 이어지면 그 직무에서 부족한 영역을 짚어 줘)

[규칙으로 계산한 참고 점수] 준비도 ${rule.score}, ${[for (final a in rule.areas) '${readinessAreaKey[a.area]} ${a.score}'].join(', ')}

[추천 후보 ${i.candidates.length}개]
${i.candidates.isEmpty ? '- 없음' : BazeRecommendJudge.candidateLines(i.candidates).join('\n')}

아래 모양의 JSON 으로 답해. areas 는 5개 key 를 모두 넣어.
$_shape''';
  }

  @override
  Future<ReadinessResult> judge(ReadinessInput input) async {
    final rule = input.ruleResult();
    final json = await _client.askJson(system: system, user: userPrompt(input, rule), temperature: 0.2);
    return parse(json, rule);
  }

  /// AI 답을 결과로 바꿉니다. 빠진 항목은 규칙 값으로 채웁니다.
  static ReadinessResult parse(Map<String, dynamic> json, ReadinessResult rule) {
    final byKey = <ReadinessArea, Map<String, dynamic>>{};
    for (final a in (json['areas'] as List? ?? const [])) {
      if (a is! Map) continue;
      final area = areaFromKey('${a['key']}');
      if (area != null) byKey[area] = Map<String, dynamic>.from(a);
    }
    if (byKey.isEmpty) throw const LlmException('AI 답에 항목이 없어요');

    // 비중: AI 가 준 값을 합 1 로 맞춥니다. 안 줬거나 이상하면 규칙 비중. 해당 없는 항목(대학 안 다님 성적)은 0.
    final aiWeights = [
      for (final r in rule.areas)
        !r.applicable ? 0.0 : (((byKey[r.area]?['weight'] as num?)?.toDouble() ?? -1).clamp(-1.0, 100.0)),
    ];
    final weights = aiWeights.any((w) => w < 0) || aiWeights.every((w) => w == 0)
        ? [for (final r in rule.areas) r.weight]
        : ReadinessService.normalizeWeights(aiWeights);

    // 성적·어학은 숫자로 정해지는 항목이라 규칙 점수 ±10 안에서만 AI 판단을 받습니다.
    int scoreOf(AreaResult r, Map<String, dynamic> a) {
      final s = ((a['score'] as num?) ?? r.score).round().clamp(0, 100);
      if (r.area == ReadinessArea.grades || r.area == ReadinessArea.language) {
        return s.clamp((r.score - 10).clamp(0, 100), (r.score + 10).clamp(0, 100));
      }
      return s;
    }

    var idx = 0;
    final areas = [
      for (final r in rule.areas)
        if (byKey[r.area] case final a? when r.applicable)
          r.copyWith(
            weight: weights[idx++],
            score: scoreOf(r, a),
            gaps: [for (final g in (a['gaps'] as List? ?? const [])) if ('$g'.trim().isNotEmpty) '$g'],
            evidence: [
              for (final e in (a['evidence'] as List? ?? const []))
                if ('$e'.trim().isNotEmpty) Evidence('$e', 1.0, 'AI 반영'),
            ],
            nextAction: '${a['next_action'] ?? ''}'.trim().isEmpty ? r.nextAction : '${a['next_action']}',
          )
        else
          r.copyWith(weight: weights[idx++]),
    ];

    final fill = json['fill'] is Map ? Map<String, dynamic>.from(json['fill'] as Map) : const <String, dynamic>{};
    String? text(Object? v) => (v == null || '$v'.trim().isEmpty) ? null : '$v'.trim();

    // 종합 점수는 AI 가 매긴 항목 점수 × 비중 합보다 5점 넘게 높을 수 없게 막습니다. (후하게 주지 않기)
    final weighted = areas.fold<double>(0, (sum, a) => sum + a.score * a.weight).round();
    final aiScore = ((json['score'] as num?) ?? weighted).round();
    return ReadinessResult(
      score: (aiScore > weighted + 5 ? weighted + 5 : aiScore).clamp(0, 100),
      areas: areas,
      target: rule.target,
      stage: rule.stage,
      source: ReadinessSource.ai,
      fillArea: areaFromKey(fill['key'] as String?),
      fillTitle: text(fill['title']),
      fillReason: text(fill['reason']),
      summary: text(json['summary']),
      direction: json['direction'] is Map ? Direction.fromJson(Map<String, dynamic>.from(json['direction'] as Map)) : null,
      judgedAt: DateTime.now(),
      eligibility: rule.eligibility,
      picks: [
        for (final p in (json['picks'] as List? ?? const []))
          if (p is Map && '${p['id'] ?? ''}'.trim().isNotEmpty) (id: '${p['id']}'.trim(), reason: '${p['reason'] ?? ''}'.trim()),
      ],
    );
  }
}
