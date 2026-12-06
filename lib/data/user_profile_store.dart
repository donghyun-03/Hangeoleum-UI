// 사람마다 저장하는 "내 기준" 정보: 진단 답, 마지막 준비도 판단(AI), 튜토리얼 상태
//
// 지금은 앱 메모리에 사용자 id 별로 저장합니다. (다른 데이터처럼 앱을 끄면 사라짐)
// 서버를 붙일 때는 [UserProfileStore] 를 구현한 클래스 하나만 만들어 AppState.profileStore 에 넣으면 됩니다.
//   Supabase 예: user_readiness 테이블 한 줄 = 사용자 한 명
//     create table user_readiness (
//       user_id uuid primary key references users(id) on delete cascade,
//       diagnosis jsonb not null default '{}',   -- 진단 답 (DiagnosisProfile.toJson)
//       readiness jsonb,                          -- 마지막 준비도 판단 (ReadinessResult.toJson)
//       readiness_stale bool,                     -- 학점·어학·자격증·진단·활동 완료·기록이 바뀌어 다시 판단해야 하는지
//       readiness_posting text,                   -- 판단할 때 쓴 관심기업 공고 기준 key ('-' = 없음)
//       readiness_at text,                        -- 마지막 판단 시각 (ISO)
//       recs jsonb,                               -- 같은 판단에서 AI 가 고른 홈 추천 [{id, reason}]
//       tutorial jsonb not null default '{}',     -- {"closed":false,"skipped":["gpa"]}
//       likes text[] not null default '{}',       -- 관심 찾기에서 적은 끌리는 것
//       updated_at timestamptz not null default now()
//     );

import '../models/diagnosis_profile.dart';

class StoredProfile {
  const StoredProfile({
    this.diagnosis = DiagnosisProfile.empty,
    this.readinessJson,
    this.readinessStale = false,
    this.readinessPostingKey,
    this.readinessAt,
    this.recPicks,
    this.visibility = const {},
    this.tutorialClosed = false,
    this.tutorialSkipped = const {},
    this.likes = const [],
    this.reportJson,
    this.reportSignature,
  });

  final DiagnosisProfile diagnosis;

  /// 마지막 AI 경험 리포트 (services/report_ai.dart AiReport.toJson). 재료가 같으면 다시 부르지 않아요
  final Map<String, dynamic>? reportJson;
  final String? reportSignature;

  /// 마지막 AI 준비도 판단 (ReadinessResult.toJson). 없으면 null
  /// 앱은 이 값을 그대로 보여 주고, 아래 [readinessStale] 일 때만 AI 를 다시 불러요.
  final Map<String, dynamic>? readinessJson;

  /// 재료(학점·어학·자격증·진단·활동 완료·기록)가 바뀌어서 다음에 홈을 열 때 다시 판단해야 하는지
  final bool readinessStale;

  /// 판단할 때 쓴 관심기업 공고 기준 key. '-' 는 공고 기준 없음, null 은 예전에 저장한 값(모름)
  final String? readinessPostingKey;

  /// 마지막 판단 시각
  final DateTime? readinessAt;

  /// 같은 판단에서 AI 가 고른 홈 추천 활동 (후보 id, 이유). 없으면 null
  final List<({String id, String reason})>? recPicks;

  /// 활동 기록 화면 카드의 공개 여부 (눈 표시). 키: 'act:STEP:활동id' / 'rec:기록id' / 'essay:자소서id'
  /// 값이 없으면 기본값 (포트폴리오는 공개, 자기소개서는 비공개)
  final Map<String, bool> visibility;

  /// 홈 튜토리얼 박스를 닫았는지, 건너뛴 단계
  final bool tutorialClosed;
  final Set<String> tutorialSkipped;

  /// 관심 찾기 카드에서 적은 끌리는 것
  final List<String> likes;

  StoredProfile copyWith({
    DiagnosisProfile? diagnosis,
    Map<String, dynamic>? readinessJson,
    bool? readinessStale,
    String? readinessPostingKey,
    DateTime? readinessAt,
    List<({String id, String reason})>? recPicks,
    Map<String, bool>? visibility,
    bool? tutorialClosed,
    Set<String>? tutorialSkipped,
    List<String>? likes,
    Map<String, dynamic>? reportJson,
    String? reportSignature,
  }) =>
      StoredProfile(
        diagnosis: diagnosis ?? this.diagnosis,
        readinessJson: readinessJson ?? this.readinessJson,
        readinessStale: readinessStale ?? this.readinessStale,
        readinessPostingKey: readinessPostingKey ?? this.readinessPostingKey,
        readinessAt: readinessAt ?? this.readinessAt,
        recPicks: recPicks ?? this.recPicks,
        visibility: visibility ?? this.visibility,
        tutorialClosed: tutorialClosed ?? this.tutorialClosed,
        tutorialSkipped: tutorialSkipped ?? this.tutorialSkipped,
        likes: likes ?? this.likes,
        reportJson: reportJson ?? this.reportJson,
        reportSignature: reportSignature ?? this.reportSignature,
      );

  Map<String, dynamic> toJson() => {
        'diagnosis': diagnosis.toJson(),
        'readiness': readinessJson,
        'readiness_stale': readinessStale,
        'readiness_posting': readinessPostingKey,
        'readiness_at': readinessAt?.toIso8601String(),
        'recs': recPicks == null ? null : [for (final p in recPicks!) {'id': p.id, 'reason': p.reason}],
        'visibility': visibility,
        'tutorial': {'closed': tutorialClosed, 'skipped': tutorialSkipped.toList()},
        'likes': likes,
        'report': reportJson,
        'report_signature': reportSignature,
      };

  factory StoredProfile.fromJson(Map<String, dynamic> j) {
    final tutorial = Map<String, dynamic>.from(j['tutorial'] as Map? ?? const {});
    return StoredProfile(
      diagnosis: DiagnosisProfile.fromJson(Map<String, dynamic>.from(j['diagnosis'] as Map? ?? const {})),
      readinessJson: j['readiness'] == null ? null : Map<String, dynamic>.from(j['readiness'] as Map),
      readinessStale: j['readiness_stale'] == true,
      readinessPostingKey: j['readiness_posting'] as String?,
      readinessAt: j['readiness_at'] is String ? DateTime.tryParse(j['readiness_at'] as String) : null,
      recPicks: j['recs'] is List
          ? [
              for (final p in j['recs'] as List)
                if (p is Map) (id: '${p['id']}', reason: '${p['reason'] ?? ''}'),
            ]
          : null,
      visibility: {
        if (j['visibility'] is Map)
          for (final e in (j['visibility'] as Map).entries)
            if (e.value is bool) '${e.key}': e.value as bool,
      },
      tutorialClosed: tutorial['closed'] as bool? ?? false,
      tutorialSkipped: {for (final s in (tutorial['skipped'] as List? ?? const [])) '$s'},
      likes: [for (final l in (j['likes'] as List? ?? const [])) '$l'],
      reportJson: j['report'] is Map ? Map<String, dynamic>.from(j['report'] as Map) : null,
      reportSignature: j['report_signature'] as String?,
    );
  }
}

abstract class UserProfileStore {
  StoredProfile? load(String userId);
  void save(String userId, StoredProfile profile);
}

/// 앱 메모리 저장소 (사용자 id 별). 서버 연결 전 기본값.
class MemoryUserProfileStore implements UserProfileStore {
  final Map<String, Map<String, dynamic>> _rows = {};

  @override
  StoredProfile? load(String userId) {
    final row = _rows[userId];
    return row == null ? null : StoredProfile.fromJson(row);
  }

  @override
  void save(String userId, StoredProfile profile) => _rows[userId] = profile.toJson();
}
