// 팀(STEP 2)에서 서버와 주고받는 모델: 팀장이 받은 신청, 다른 사람에게 보이는 공개 프로필
// (models.dart 는 여러 명이 고치는 파일이라 따로 뺐습니다)
import 'models.dart';
import 'saved_essay.dart';

/// 팀장이 받은 신청 한 건. Firestore TeamPosts/{postId}/Applications/{applicantId}
/// 신청자가 쓰고, 그 글의 팀장과 신청자 본인만 읽을 수 있어요. (firestore.rules)
class TeamApplicant {
  const TeamApplicant({
    required this.applicantId,
    required this.applicantName,
    required this.application,
    this.sharedRecords = const [],
    this.decidedAt,
  });

  final String applicantId;
  final String applicantName;

  /// 역할 · 시간 · 한마디 · 상태
  final TeamApplication application;

  /// 신청자가 "내 활동 기록 함께 보내기"로 고른 기록 (원문·첨부는 빼고 제목·STAR 만)
  final List<ActivityRecord> sharedRecords;

  /// 팀장이 수락·거절한 시각
  final DateTime? decidedAt;

  String get postId => application.postId;
  ApplicationStatus get status => application.status;

  TeamApplicant withStatus(ApplicationStatus status, {DateTime? at}) => TeamApplicant(
        applicantId: applicantId,
        applicantName: applicantName,
        application: application.withStatus(status),
        sharedRecords: sharedRecords,
        decidedAt: at ?? decidedAt,
      );
}

extension TeamApplicationStatus on TeamApplication {
  TeamApplication withStatus(ApplicationStatus status) => TeamApplication(
        postId: postId,
        role: role,
        availableTime: availableTime,
        message: message,
        sharedRecordIds: sharedRecordIds,
        status: status,
        appliedAt: appliedAt,
      );
}

/// 다른 사람에게 보이는 내 정보. Firestore PublicProfiles/{uid} (로그인한 사람 모두 읽기, 본인만 씀)
/// 이메일·연락처·성적·진단 답·활동 기록 원문은 넣지 않아요.
class PublicProfile {
  const PublicProfile({
    required this.id,
    required this.name,
    this.intro = '',
    this.interests = const [],
    this.step = 1,
    this.missionsDone = 0,
    this.records = 0,
    this.badges = const [],
    this.doneMissions = const [],
    this.publicRecords = const [],
    this.publicEssays = const [],
  });

  final String id;
  final String name;
  final String intro;
  final List<String> interests;
  final int step;
  final int missionsDone;

  /// 활동 기록 개수 (내용은 팀 신청 때 고른 기록만 팀장에게 보여요)
  final int records;
  final List<String> badges;

  /// 완료한 미션 (최근 20개)
  final List<DoneMission> doneMissions;

  /// 공개로 둔 포트폴리오(활동 기록). 원문 메모는 빠져 있어요
  final List<ActivityRecord> publicRecords;

  /// 공개로 둔 자기소개서
  final List<SavedEssay> publicEssays;

  TeamMember toMember() => TeamMember(
        id: id,
        name: name.isEmpty ? '이름 없음' : name,
        intro: intro,
        interests: interests,
        step: step,
        missionsDone: missionsDone,
        records: records,
        badges: badges,
      );
}

/// 팀 모집 상태 (서버 TeamPosts.status)
enum TeamRecruitStatus {
  /// 모집 중
  recruiting,

  /// 인원이 다 차서 모집 완료
  full,

  /// 팀장이 직접 마감
  closed,
}

const teamRecruitStatusLabel = {
  TeamRecruitStatus.recruiting: '모집 중',
  TeamRecruitStatus.full: '모집 완료',
  TeamRecruitStatus.closed: '모집 마감',
};

extension TeamPostRecruit on TeamPost {
  /// 직접 마감했으면 closed, 인원이 다 찼으면 full, 아니면 recruiting
  TeamRecruitStatus get recruitStatus => isClosed
      ? TeamRecruitStatus.closed
      : (current >= max ? TeamRecruitStatus.full : TeamRecruitStatus.recruiting);

  /// 모집이 끝나서(완료·마감) 팀 활동이 시작된 글
  bool get recruitDone => recruitStatus != TeamRecruitStatus.recruiting;

  /// 카드에 쓰는 글자 (모집 중이면 인원도)
  String get recruitLabel => recruitStatus == TeamRecruitStatus.recruiting
      ? '모집 중 $current/$max명'
      : teamRecruitStatusLabel[recruitStatus]!;
}
