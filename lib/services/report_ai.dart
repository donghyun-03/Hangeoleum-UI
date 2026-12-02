// 경험 리포트 AI — 활동 기록(STAR)을 보고 한 줄 강점 · 추천 직무 · 보완할 점을 정리합니다.
// 키 없이 실행하거나 AI 가 실패하면 화면은 규칙 리포트(record_report_screen.dart 의 _ReportBuilder)를 그대로 씁니다.
// 결과는 재료(기록·관심 분야)가 바뀔 때만 다시 받고, 서버(Users/{uid}.profile.report)에도 저장해서 토큰을 아낍니다.
import 'dart:convert';

import '../models/models.dart';
import 'llm_client.dart';

/// AI 리포트 결과 (StoredProfile 에 JSON 으로 저장)
class AiReport {
  const AiReport({
    required this.headline,
    required this.strength,
    this.skills = const [],
    this.jobs = const [],
    this.gaps = const [],
  });

  /// "꾸준함과 소통·발표를 갖춘 OO입니다" 처럼 한 줄
  final String headline;

  /// 한 줄 강점 (근거 기록 수를 넣어서)
  final String strength;

  /// 역량 → 근거 기록 id
  final List<({String name, List<String> recordIds})> skills;

  /// 추천 직무 (최대 3개)
  final List<({String name, String reason})> jobs;

  /// 보완할 점 (최대 3개). step: 해 볼 STEP (1~4, 없으면 null)
  final List<({String skill, String todo, int? step})> gaps;

  Map<String, dynamic> toJson() => {
        'headline': headline,
        'strength': strength,
        'skills': [for (final s in skills) {'name': s.name, 'record_ids': s.recordIds}],
        'jobs': [for (final j in jobs) {'name': j.name, 'reason': j.reason}],
        'gaps': [for (final g in gaps) {'skill': g.skill, 'todo': g.todo, 'step': g.step}],
      };

  /// AI 답이나 저장한 JSON 을 읽습니다. [recordIds] 에 없는 기록 id 는 버려요. 필수 값이 없으면 FormatException
  factory AiReport.fromJson(Map<String, dynamic> j, {required Set<String> recordIds}) {
    String str(Object? v) => v == null ? '' : '$v'.trim();
    final headline = str(j['headline']);
    final strength = str(j['strength']);
    if (headline.isEmpty || strength.isEmpty) throw const FormatException('리포트 답이 비어 있어요');
    final skills = <({String name, List<String> recordIds})>[];
    for (final s in (j['skills'] as List? ?? const []).whereType<Map>()) {
      final ids = [for (final id in (s['record_ids'] as List? ?? const [])) if (recordIds.contains('$id')) '$id'];
      final name = str(s['name']);
      if (name.isNotEmpty && ids.isNotEmpty) skills.add((name: name, recordIds: ids));
    }
    return AiReport(
      headline: headline,
      strength: strength,
      skills: skills.take(5).toList(),
      jobs: [
        for (final x in (j['jobs'] as List? ?? const []).whereType<Map>().take(3))
          if (str(x['name']).isNotEmpty) (name: str(x['name']), reason: str(x['reason'])),
      ],
      gaps: [
        for (final g in (j['gaps'] as List? ?? const []).whereType<Map>().take(3))
          if (str(g['todo']).isNotEmpty)
            (
              skill: str(g['skill']),
              todo: str(g['todo']),
              step: switch (g['step']) {
                final num n when n >= 1 && n <= 4 => n.toInt(),
                _ => null,
              },
            ),
      ],
    );
  }
}

/// 리포트 재료. signature 가 같으면 AI 를 다시 부르지 않아요.
class ReportInput {
  const ReportInput({required this.name, required this.interests, required this.records, this.goal = ''});

  final String name;
  final List<String> interests;

  /// 희망 기업·직무 (진단 답, 없으면 빈 값)
  final String goal;
  final List<ActivityRecord> records;

  Set<String> get recordIds => {for (final r in records) r.id};

  Map<String, dynamic> toPromptJson() => {
        'name': name,
        'interests': interests,
        'goal': goal,
        'records': [
          for (final r in records)
            {
              'id': r.id,
              'step': r.step,
              'date': r.date,
              'title': r.title,
              'star': {'s': r.star.s, 't': r.star.t, 'a': r.star.a, 'r': r.star.r},
            },
        ],
      };

  String get signature => jsonEncode(toPromptJson());
}

abstract class ReportJudge {
  /// 실패하면 예외 (부르는 쪽에서 규칙 리포트를 계속 씀)
  Future<AiReport> write(ReportInput input);
}

class BazeReportJudge implements ReportJudge {
  BazeReportJudge({LlmClient? client}) : _client = client ?? LlmClient();
  final LlmClient _client;

  static const system = '''너는 쉬었음 청년의 활동 기록을 읽고 경험 리포트를 써 주는 커리어 코치야.
기록(STAR)에 실제로 있는 내용만 근거로 써. 없는 경험·숫자를 지어내지 마.

JSON 형식:
{
  "headline": "<역량1>과 <역량2>를 갖춘 <이름>입니다" 처럼 30자 안팎 한 줄,
  "strength": 한 줄 강점 2문장 이내. "기록 N개 중 M개에서 ~이 드러나요" 처럼 근거 개수를 넣어,
  "skills": [{"name": 역량 이름(예: 꾸준함, 소통·발표, 데이터 활용, 문제 해결, 협업, 기획), "record_ids": [근거 기록 id]}] 근거가 많은 순 최대 5개,
  "jobs": [{"name": 추천 직무, "reason": 관심 분야·목표와 어떤 기록이 맞는지 한 문장}] 최대 3개,
  "gaps": [{"skill": 아직 근거가 약한 역량, "todo": 다음에 해 볼 활동 25자 이내, "step": 1~4}] 최대 3개
}
- record_ids 는 입력에 있는 id 만 써.
- 직무는 관심 분야(interests)와 목표(goal)에 맞춰. 신입·인턴이 지원할 수 있는 현실적인 직무로.
- step: 1 생활 리듬·작은 미션, 2 사람 만나기·팀 프로젝트, 3 교육·공모전·대외활동, 4 채용 지원.
- 쉬운 말로, 존댓말(~해요)로 써.''';

  @override
  Future<AiReport> write(ReportInput input) async {
    final j = await _client.askJson(system: system, user: jsonEncode(input.toPromptJson()));
    return AiReport.fromJson(j, recordIds: input.recordIds);
  }
}
