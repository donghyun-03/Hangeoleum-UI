// 서버(백엔드) 창구. AppState 는 이 인터페이스만 보고, Firebase 코드는 firebase_backend.dart 에만 있습니다.
//
// - 앱을 실행하면 main.dart 가 Firebase 연결을 시도해서 성공하면 FirebaseBackend 를 AppState.backend 에 넣습니다.
// - 연결이 안 되면(firebase_options.dart 미설정, 테스트 등) backend 는 null → 예전처럼 메모리 + 샘플 데이터로 동작합니다.
// - 테스트에서는 이 인터페이스를 구현한 가짜(Fake)를 넣어서 서버 없이 저장 흐름을 확인할 수 있습니다.
import '../models/program_applicant.dart';
import '../models/models.dart';
import '../models/posting_criteria.dart';
import '../models/saved_essay.dart';
import '../models/team_models.dart';
import 'json_codec.dart';
import 'user_profile_store.dart';

/// 로그인·가입 실패. message 는 화면에 그대로 띄울 수 있는 한국어 문장입니다.
class BackendAuthException implements Exception {
  const BackendAuthException(this.message);
  final String message;

  @override
  String toString() => message;
}

abstract class Backend {
  // ───────────── 인증 (Firebase Authentication)
  /// 이미 로그인된 사용자 uid (자동 로그인용). 없으면 null
  String? get currentUid;

  /// 앱을 켰을 때 남아 있는 로그인을 기다려서 uid 를 줘요.
  /// 웹은 저장해 둔 로그인을 불러오는 데 시간이 걸려서, 켜자마자 currentUid 를 보면 비어 있어요.
  Future<String?> restoredUid();

  /// 성공하면 uid, 실패하면 [BackendAuthException]
  Future<String> signIn(String email, String password);
  Future<String> signUp(String email, String password);
  Future<void> signOut();
  Future<void> sendPasswordReset(String email);

  /// 지금 로그인한 계정의 이메일 인증 여부 (로그인 안 했으면 false)
  bool get emailVerified;

  /// 인증 메일 보내기 (한국어 메일)
  Future<void> sendEmailVerification();

  /// 메일의 링크를 누른 뒤 서버에서 인증 여부를 다시 읽어 옵니다.
  Future<bool> reloadEmailVerified();

  // ───────────── 내 데이터 (Users/{uid} 아래, 본인만 읽고 씀)
  /// 로그인 직후 한 번에 불러옵니다.
  Future<UserBundle> loadMine(String uid);
  Future<void> saveUser(AppUser user);
  Future<void> saveProfile(String uid, StoredProfile profile);
  Future<void> saveHome(String uid, HomeProgress home);
  Future<void> saveRecord(String uid, ActivityRecord record);
  Future<void> deleteRecord(String uid, String recordId);
  Future<void> saveScrap(String uid, Scrap scrap);
  Future<void> deleteScrap(String uid, String opportunityId);
  Future<void> saveTeamApplication(String uid, TeamApplication application);

  // ───────────── 저장한 자기소개서 (Users/{uid}/Essays/{id})
  Future<List<SavedEssay>> loadEssays(String uid);
  Future<void> saveEssay(String uid, SavedEssay essay);
  Future<void> deleteEssay(String uid, String essayId);
  Future<void> deleteTeamApplication(String uid, String postId);

  // ───────────── 같이 보는 데이터 (로그인한 사람 모두 읽기)
  Future<List<TeamPost>> loadTeamPosts();
  Future<void> addTeamPost(TeamPost post);
  Future<List<Program>> loadPrograms();
  Future<void> addProgram(String ownerUid, Program program);

  /// 활동 수정 (등록한 활동제공자만)
  Future<void> updateProgram(Program program);

  /// 활동제공자 활동에 앱에서 지원·참여한 사람 (Programs/{programId}/Applicants/{uid}). 지원한 사람이 씀
  Future<void> saveProgramApplicant(ProgramApplicant applicant);
  Future<void> deleteProgramApplicant(String programId, String uid);

  /// 내가 등록한 활동의 지원자 목록 (활동제공자만 읽을 수 있음)
  Future<List<ProgramApplicant>> loadProgramApplicants(String programId);

  /// 모집 글 고치기 (작성 시각 createdAt 은 그대로)
  Future<void> updateTeamPost(TeamPost post);

  /// 모집 상태만 바꾸기 (팀장이 마감·다시 열기, 수락으로 인원이 다 찼을 때)
  Future<void> setTeamPostStatus(String postId, {required TeamRecruitStatus status, required bool isClosed});

  // ───────────── 팀 신청 받기 (TeamPosts/{postId}/Applications/{신청자 uid})
  /// 신청자가 보냄. 내 신청 목록(Users/{uid}/TeamApplications)과 따로, 팀장이 볼 수 있게 글 아래에도 저장합니다.
  Future<void> sendApplication(TeamApplicant applicant);

  /// 신청 취소 (신청자)
  Future<void> withdrawApplication(String postId, String applicantId);

  /// 내 글에 들어온 신청 (팀장만 읽을 수 있음)
  Future<List<TeamApplicant>> loadApplicants(String postId);

  /// 내가 보낸 신청들에 팀장이 정한 결과 (postId → 상태). 글 아래 신청이 없으면 빠집니다.
  Future<Map<String, ApplicationStatus>> loadApplicationStatuses(String uid, List<String> postIds);

  /// 팀장이 수락·거절. 수락하면 글의 memberIds·current 도 함께 바꿉니다. (수락을 거절로 바꾸면 되돌림)
  Future<void> decideApplicant(String postId, String applicantId, ApplicationStatus status, {required ApplicationStatus previous});

  // ───────────── 공개 프로필 (PublicProfiles/{uid}) — 팀원 프로필 화면에서 다른 사람 정보 보기
  Future<void> savePublicProfile(PublicProfile profile);
  Future<List<PublicProfile>> loadPublicProfiles(List<String> uids);

  // ───────────── 크롤링 데이터 (크롤러 tool/upload_to_firestore.py 가 쓰고, 앱은 읽기만)
  /// STEP 4 채용 공고 (Firestore JobPostings). 마감 지난 공고는 빼고 돌려줍니다.
  Future<List<Opportunity>> loadJobPostings();

  /// 관심기업 공고 기준 (Firestore CompanyCriteria)
  Future<List<PostingCriteria>> loadCompanyCriteria();

  /// "이 회사 공고 기준 가져와 주세요" 요청 (Firestore CrawlRequests/{criteriaKey}). 크롤러가 처리합니다.
  Future<void> requestCrawl(String uid, {required String company, String job = '', String? field});

  /// 요청 상태 ('pending' / 'done' / 'not_found' / 'error'). 요청한 적 없으면 null
  Future<String?> crawlRequestStatus(String key);

  // ───────────── 온통청년 정책 (tool/daily_sync.py 가 하루 한 번 YouthPolicies 에 올리고, 앱은 읽기만)
  /// STEP 3 · 마감 임박 · 새 소식 정책. 서버에 아직 없으면 세 목록 모두 빈 값
  Future<YouthPolicyLists> loadYouthPolicies();
}

/// 서버의 온통청년 정책 묶음 (YouthPolicies 문서의 lists 필드로 나눔, rank 순)
class YouthPolicyLists {
  const YouthPolicyLists({this.step3 = const [], this.deadline = const [], this.fresh = const []});

  final List<ProgramDetail> step3;
  final List<ProgramDetail> deadline;
  final List<ProgramDetail> fresh;

  bool get isEmpty => step3.isEmpty && deadline.isEmpty && fresh.isEmpty;
}

/// 로그인할 때 불러오는 내 데이터 묶음
class UserBundle {
  const UserBundle({
    this.user,
    this.profile,
    this.home = HomeProgress.empty,
    this.records = const [],
    this.scraps = const [],
    this.applications = const [],
  });

  /// Users/{uid} 문서가 아직 없으면 null (처음 로그인)
  final AppUser? user;
  final StoredProfile? profile;
  final HomeProgress home;
  final List<ActivityRecord> records;
  final List<Scrap> scraps;
  final List<TeamApplication> applications;
}

/// 미션 하나의 진행 상태 (미션 목록 자체는 앱 안의 카탈로그)
class MissionProgress {
  const MissionProgress({required this.status, this.due});
  final MissionStatus status;
  final DateTime? due;
}

/// 홈 진행 상황: 활동 완료·그만두기, 홈에 추가한 공고, 미션 상태, 미션 완료 기록
class HomeProgress {
  const HomeProgress({
    this.completed = const {},
    this.stopped = const {},
    this.added = const {},
    this.missions = const {},
    this.missionDoneLog = const [],
    this.doneAt = const {},
  });

  static const empty = HomeProgress();

  /// STEP(2~4) → 완료한 활동 id
  final Map<int, Set<String>> completed;

  /// STEP(2~4) → 그만둔 활동 id
  final Map<int, Set<String>> stopped;

  /// 홈 활동에 추가한 공고 id
  final Set<String> added;

  /// 미션 id → 상태 (todo 는 저장하지 않음)
  final Map<String, MissionProgress> missions;

  /// 미션 완료 시각 (리듬 회복 판단용)
  final List<({String id, DateTime at})> missionDoneLog;

  /// STEP 2~4 활동 완료 시각 ('STEP:id' → 시각) — 내 활동 '완료한 활동'에 날짜로 보여요
  final Map<String, DateTime> doneAt;

  Map<String, dynamic> toJson() => {
        'completed': {for (final e in completed.entries) '${e.key}': e.value.toList()},
        'stopped': {for (final e in stopped.entries) '${e.key}': e.value.toList()},
        'added': added.toList(),
        'missions': {
          for (final e in missions.entries)
            e.key: {
              'status': e.value.status.name,
              if (e.value.due != null) 'due': e.value.due!.toIso8601String(),
            },
        },
        'missionDoneLog': [
          for (final e in missionDoneLog) {'id': e.id, 'at': e.at.toIso8601String()},
        ],
        'doneAt': {for (final e in doneAt.entries) e.key: e.value.toIso8601String()},
      };

  factory HomeProgress.fromJson(Map<String, dynamic> j) {
    Map<int, Set<String>> stepSets(Object? v) => {
          for (final e in asMap(v).entries)
            ?int.tryParse(e.key): asStringList(e.value).toSet(),
        };
    return HomeProgress(
      completed: stepSets(j['completed']),
      stopped: stepSets(j['stopped']),
      added: asStringList(j['added']).toSet(),
      missions: {
        for (final e in asMap(j['missions']).entries)
          e.key: MissionProgress(
            status: enumByName(MissionStatus.values, asMap(e.value)['status'], MissionStatus.todo),
            due: asDate(asMap(e.value)['due']),
          ),
      },
      missionDoneLog: [
        for (final e in asList(j['missionDoneLog']))
          if (asDate(asMap(e)['at']) case final at?) (id: '${asMap(e)['id'] ?? ''}', at: at),
      ],
      doneAt: {
        for (final e in asMap(j['doneAt']).entries) e.key: ?asDate(e.value),
      },
    );
  }
}
