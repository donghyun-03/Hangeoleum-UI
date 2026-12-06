// 활동제공자가 등록한 활동(Programs)에 앱에서 지원·참여한 사람 — Firestore Programs/{programId}/Applicants/{uid}
// 지원한 사람이 직접 쓰고(활동 추가 · 지원 · 완료), 그 활동을 등록한 활동제공자만 읽어요.
// STEP 4 공고면 활동 완료할 때 고른 '제출한 자기소개서'를 같이 남겨요 (활동제공자가 볼 수 있게).
import 'saved_essay.dart';

/// 스크랩 → 활동 추가 → 지원 → 완료 (가장 많이 나간 단계 하나만 남겨요)
enum ProgramApplicantStatus { scrapped, added, applied, done }

const programApplicantStatusLabel = {
  ProgramApplicantStatus.scrapped: '스크랩',
  ProgramApplicantStatus.added: '활동 추가',
  ProgramApplicantStatus.applied: '지원',
  ProgramApplicantStatus.done: '활동 완료',
};

/// 화면에 보일 상태. STEP 4 는 '활동 완료' = 지원 완료라서 지원과 합쳐 '지원'
String programApplicantStatusText(ProgramApplicantStatus s, {required int step}) =>
    step == 4 && s == ProgramApplicantStatus.done ? '지원' : programApplicantStatusLabel[s]!;

class ProgramApplicant {
  const ProgramApplicant({
    required this.programId,
    required this.uid,
    required this.name,
    required this.status,
    this.essay,
    this.updatedAt,
    this.gender = '',
    this.age = 0,
    this.region = '',
    this.job = '',
  });

  final String programId;
  final String uid;
  final String name;
  final ProgramApplicantStatus status;

  /// 제출한 자기소개서 (STEP 4, 고른 경우만)
  final SavedEssay? essay;
  final DateTime? updatedAt;

  // 활동제공자 지원현황(통계 · 분류)에 쓰는 값 — 지원할 때 내 정보에서 복사해 둬요
  /// 'male' | 'female' | '' (미입력)
  final String gender;

  /// 만 나이 (0 = 미입력)
  final int age;

  /// 사는 지역 ('경상북도 구미시')
  final String region;

  /// 관심 직무 (목표 직무 → 관심 분야 순으로)
  final String job;

  String get genderLabel => switch (gender) {
        'male' => '남',
        'female' => '여',
        _ => '미입력',
      };

  String get ageGroup => ageGroupOf(age);
}

/// 나이대 분류 (활동제공자 지원현황)
const ageGroups = ['20대 미만', '20-30대', '40-50대', '60대 이상'];

String ageGroupOf(int age) {
  if (age <= 0) return '미입력';
  if (age < 20) return ageGroups[0];
  if (age < 40) return ageGroups[1];
  if (age < 60) return ageGroups[2];
  return ageGroups[3];
}
