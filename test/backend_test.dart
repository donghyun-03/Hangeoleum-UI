// 서버(Firebase) 연동 테스트 — 진짜 Firebase 없이, 메모리로 흉내 낸 FakeBackend 로 확인합니다.
// flutter test test/backend_test.dart
import 'package:flutter_test/flutter_test.dart';

import 'package:hangeoleum/data/backend.dart';
import 'package:hangeoleum/data/json_codec.dart';
import 'package:hangeoleum/data/local_prefs.dart';
import 'package:hangeoleum/data/mock_data.dart';
import 'package:hangeoleum/data/user_profile_store.dart';
import 'package:hangeoleum/models/diagnosis_profile.dart';
import 'package:hangeoleum/models/models.dart';
import 'package:hangeoleum/models/portfolio.dart';
import 'package:hangeoleum/models/program_applicant.dart';
import 'package:hangeoleum/models/posting_criteria.dart';
import 'package:hangeoleum/models/saved_essay.dart';
import 'package:hangeoleum/models/team_models.dart';
import 'package:hangeoleum/services/report_ai.dart';
import 'package:hangeoleum/state/app_state.dart';
import 'package:hangeoleum/widgets/common.dart';

/// Firestore 대신 Map 에 JSON 으로 저장하는 가짜 서버
class FakeBackend implements Backend {
  final accounts = <String, ({String uid, String password})>{};
  final users = <String, Map<String, dynamic>>{};
  final records = <String, Map<String, Map<String, dynamic>>>{};
  final scraps = <String, Map<String, Map<String, dynamic>>>{};
  final apps = <String, Map<String, Map<String, dynamic>>>{};
  final teamPosts = <String, Map<String, dynamic>>{};
  final programs = <String, Map<String, dynamic>>{};
  final jobPostings = <String, Map<String, dynamic>>{};
  final criteria = <String, Map<String, dynamic>>{};
  final crawlRequests = <String, Map<String, dynamic>>{};
  YouthPolicyLists youthPolicies = const YouthPolicyLists();
  final applicants = <String, Map<String, Map<String, dynamic>>>{}; // postId → 신청자 uid → 신청
  final publicProfiles = <String, Map<String, dynamic>>{};
  final essays = <String, Map<String, Map<String, dynamic>>>{};
  final verified = <String>{};
  int verificationMails = 0;
  String? signedIn;
  int signOutCalls = 0;

  @override
  String? get currentUid => signedIn;

  @override
  Future<String?> restoredUid() async => signedIn;

  @override
  Future<String> signIn(String email, String password) async {
    final a = accounts[email];
    if (a == null || a.password != password) throw const BackendAuthException('이메일 또는 비밀번호가 맞지 않아요.');
    return signedIn = a.uid;
  }

  @override
  Future<String> signUp(String email, String password) async {
    if (accounts.containsKey(email)) throw const BackendAuthException('이미 가입된 이메일이에요.');
    final uid = 'uid-${accounts.length + 1}';
    accounts[email] = (uid: uid, password: password);
    return signedIn = uid;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    signedIn = null;
  }

  @override
  Future<void> sendPasswordReset(String email) async {}

  @override
  bool get emailVerified => verified.contains(signedIn);

  @override
  Future<void> sendEmailVerification() async => verificationMails++;

  @override
  Future<bool> reloadEmailVerified() async => emailVerified;

  @override
  Future<void> sendApplication(TeamApplicant applicant) async {
    (applicants[applicant.postId] ??= {})[applicant.applicantId] = teamApplicantToJson(applicant);
  }

  @override
  Future<void> withdrawApplication(String postId, String applicantId) async {
    applicants[postId]?.remove(applicantId);
  }

  @override
  Future<List<TeamApplicant>> loadApplicants(String postId) async => [
        for (final e in (applicants[postId] ?? {}).entries) teamApplicantFromJson(postId, e.key, e.value),
      ];

  @override
  Future<Map<String, ApplicationStatus>> loadApplicationStatuses(String uid, List<String> postIds) async => {
        for (final id in postIds)
          if (applicants[id]?[uid] case final a?)
            id: enumByName(ApplicationStatus.values, a['status'], ApplicationStatus.pending),
      };

  @override
  Future<void> decideApplicant(String postId, String applicantId, ApplicationStatus status,
      {required ApplicationStatus previous}) async {
    applicants[postId]![applicantId]!['status'] = status.name;
    final post = teamPosts[postId]!;
    final members = asStringList(post['memberIds']);
    if (status == ApplicationStatus.accepted && previous != ApplicationStatus.accepted) {
      post['memberIds'] = [...members, applicantId];
      post['current'] = asInt(post['current']) + 1;
    } else if (status != ApplicationStatus.accepted && previous == ApplicationStatus.accepted) {
      post['memberIds'] = [...members..remove(applicantId)];
      post['current'] = asInt(post['current']) - 1;
    }
  }

  @override
  Future<void> savePublicProfile(PublicProfile profile) async {
    publicProfiles[profile.id] = publicProfileToJson(profile);
  }

  @override
  Future<List<PublicProfile>> loadPublicProfiles(List<String> uids) async => [
        for (final id in uids)
          if (publicProfiles[id] case final p?) publicProfileFromJson(id, p),
      ];

  @override
  Future<UserBundle> loadMine(String uid) async {
    final u = users[uid];
    return UserBundle(
      user: u == null ? null : appUserFromJson(uid, u),
      profile: u?['profile'] == null ? null : StoredProfile.fromJson(asMap(u!['profile'])),
      home: u?['home'] == null ? HomeProgress.empty : HomeProgress.fromJson(asMap(u!['home'])),
      records: [for (final r in (records[uid] ?? {}).values) recordFromJson(r)],
      scraps: [for (final s in (scraps[uid] ?? {}).values) scrapFromJson(s)],
      applications: [for (final a in (apps[uid] ?? {}).values) teamApplicationFromJson(a)],
    );
  }

  @override
  Future<void> saveUser(AppUser user) async {
    users[user.id] = {...?users[user.id], ...appUserToJson(user)};
  }

  @override
  Future<void> saveProfile(String uid, StoredProfile profile) async {
    users[uid] = {...?users[uid], 'profile': profile.toJson()};
  }

  @override
  Future<void> saveHome(String uid, HomeProgress home) async {
    users[uid] = {...?users[uid], 'home': home.toJson()};
  }

  @override
  Future<void> saveRecord(String uid, ActivityRecord record) async {
    (records[uid] ??= {})[record.id] = recordToJson(record);
  }

  @override
  Future<void> deleteRecord(String uid, String recordId) async {
    records[uid]?.remove(recordId);
  }

  @override
  Future<void> saveScrap(String uid, Scrap scrap) async {
    (scraps[uid] ??= {})[scrap.opportunityId] = scrapToJson(scrap);
  }

  @override
  Future<void> deleteScrap(String uid, String opportunityId) async {
    scraps[uid]?.remove(opportunityId);
  }

  @override
  Future<void> saveTeamApplication(String uid, TeamApplication application) async {
    (apps[uid] ??= {})[application.postId] = teamApplicationToJson(application);
  }

  @override
  Future<void> deleteTeamApplication(String uid, String postId) async {
    apps[uid]?.remove(postId);
  }

  @override
  Future<List<SavedEssay>> loadEssays(String uid) async =>
      [for (final e in (essays[uid] ?? {}).entries) savedEssayFromJson(e.key, e.value)];

  @override
  Future<void> saveEssay(String uid, SavedEssay essay) async {
    (essays[uid] ??= {})[essay.id] = savedEssayToJson(essay);
  }

  @override
  Future<void> deleteEssay(String uid, String essayId) async {
    essays[uid]?.remove(essayId);
  }

  @override
  Future<List<TeamPost>> loadTeamPosts() async =>
      [for (final e in teamPosts.entries) teamPostFromJson(e.key, e.value)];

  @override
  Future<void> addTeamPost(TeamPost post) async {
    teamPosts[post.id] = teamPostToJson(post);
  }

  @override
  Future<void> updateTeamPost(TeamPost post) async {
    teamPosts[post.id] = {...?teamPosts[post.id], ...teamPostToJson(post)};
  }

  @override
  Future<void> setTeamPostStatus(String postId, {required TeamRecruitStatus status, required bool isClosed}) async {
    teamPosts[postId]!
      ..['status'] = status.name
      ..['isClosed'] = isClosed;
  }

  @override
  Future<List<Program>> loadPrograms() async => [for (final e in programs.entries) programFromJson(e.key, e.value)];

  @override
  Future<void> addProgram(String ownerUid, Program program) async {
    programs[program.id] = {...programToJson(program), 'ownerUid': ownerUid};
  }

  @override
  Future<void> updateProgram(Program program) async {
    programs[program.id] = {...programs[program.id] ?? {}, ...programToJson(program), 'ownerUid': program.ownerUid};
  }

  /// 활동제공자 활동의 지원자: 활동 id → (지원자 uid → 문서)
  final programApplicants = <String, Map<String, Map<String, dynamic>>>{};

  @override
  Future<void> saveProgramApplicant(ProgramApplicant a) async {
    (programApplicants[a.programId] ??= {})[a.uid] = programApplicantToJson(a);
  }

  @override
  Future<void> deleteProgramApplicant(String programId, String uid) async {
    programApplicants[programId]?.remove(uid);
  }

  @override
  Future<List<ProgramApplicant>> loadProgramApplicants(String programId) async => [
        for (final e in (programApplicants[programId] ?? const <String, Map<String, dynamic>>{}).entries)
          programApplicantFromJson(programId, e.key, e.value),
      ];

  @override
  Future<List<Opportunity>> loadJobPostings() async =>
      [for (final e in jobPostings.entries) ?jobPostingFromJson(e.key, e.value)];

  @override
  Future<List<PostingCriteria>> loadCompanyCriteria() async =>
      [for (final e in criteria.entries) PostingCriteria.fromJson({...e.value, 'key': e.key})];

  @override
  Future<void> requestCrawl(String uid, {required String company, String job = '', String? field}) async {
    crawlRequests[criteriaKey(company, job)] = {'company': company, 'job': job, 'status': 'pending', 'requestedBy': uid};
  }

  @override
  Future<String?> crawlRequestStatus(String key) async => crawlRequests[key]?['status'] as String?;

  @override
  Future<YouthPolicyLists> loadYouthPolicies() async => youthPolicies;
}

/// 뒤에서 도는 저장(unawaited)이 끝날 때까지 기다림
Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  test('JSON 변환: 저장했다가 읽으면 같은 값', () {
    final u = mockUser.copyWith(
      gpa: 3.8,
      languages: const [LanguageScore(exam: 'TOEIC', score: '850', year: 2025)],
      certificates: const [Certificate(name: '컴퓨터활용능력 1급', year: 2024)],
    );
    final u2 = appUserFromJson(u.id, appUserToJson(u));
    expect(u2.name, u.name);
    expect(u2.gpa, 3.8);
    expect(u2.languages.single.score, '850');
    expect(u2.certificates.single.name, '컴퓨터활용능력 1급');
    expect(u2.alerts, u.alerts);

    final r = mockRecords.first;
    final r2 = recordFromJson(recordToJson(r));
    expect(r2.id, r.id);
    expect(r2.star.a, r.star.a);
    expect(r2.attachments.length, r.attachments.length);

    final s = Scrap(opportunityId: 'o1', scrappedAt: DateTime(2026, 11, 1), applied: true, stage: ApplyStage.interview);
    final s2 = scrapFromJson(scrapToJson(s));
    expect(s2.stage, ApplyStage.interview);
    expect(s2.scrappedAt, DateTime(2026, 11, 1));

    final p = mockTeamPosts.first;
    final p2 = teamPostFromJson(p.id, {...teamPostToJson(p), 'createdAt': DateTime(2026, 11, 24, 10)},
        now: DateTime(2026, 11, 24, 13));
    expect(p2.title, p.title);
    expect(p2.postedAgo, '3시간 전');

    final h = HomeProgress(
      completed: const {2: {'tp1'}},
      added: const {'op3'},
      missions: {'m1': MissionProgress(status: MissionStatus.doing, due: DateTime(2026, 12, 1))},
      missionDoneLog: [(id: 'm2', at: DateTime(2026, 11, 20))],
    );
    final h2 = HomeProgress.fromJson(h.toJson());
    expect(h2.completed[2], {'tp1'});
    expect(h2.added, {'op3'});
    expect(h2.missions['m1']?.status, MissionStatus.doing);
    expect(h2.missionDoneLog.single.id, 'm2');

    // 이상한 값이 와도 죽지 않음
    expect(appUserFromJson('x', {'role': '???', 'currentStep': 9}).currentStep, 4);
  });

  test('가입 → 저장 → 로그아웃 → 다시 로그인하면 서버에서 불러온다', () async {
    final server = FakeBackend();
    final state = AppState()..backend = server;

    final err = await state.signUp(
      email: 'a@a.com',
      password: '123456',
      role: UserRole.youth,
      fill: (u) => u.copyWith(name: '한걸음'),
    );
    expect(err, isNull);
    expect(state.signedInToServer, isTrue);
    expect(state.user.name, '한걸음');
    expect(state.user.diagnosed, isFalse);
    expect(state.records, isEmpty, reason: '서버 계정은 샘플 기록 없이 시작');
    expect(server.users['uid-1']?['name'], '한걸음');

    // 화면에서 하는 동작들
    state.updateUser((u) => u.copyWith(diagnosed: true));
    state.saveRecord(mockRecords.first);
    state.toggleScrap('op-x');
    state.toggleHomeActivityDone(step: 2, activityId: 'team-1');
    state.startMission(mockMissions.first.id);
    state.addTeamPost(mockTeamPosts.first);
    await settle();
    expect(server.records['uid-1']?.keys, [mockRecords.first.id]);
    expect(server.scraps['uid-1']?.keys, ['op-x']);
    expect(server.teamPosts.keys, [mockTeamPosts.first.id]);

    state.toggleScrap('op-x'); // 스크랩 해제 → 서버에서도 삭제
    await settle();
    expect(server.scraps['uid-1'], isEmpty);

    state.logout();
    await settle();
    expect(server.signOutCalls, 1);
    expect(state.signedInToServer, isFalse);

    // 같은 앱에서 다시 로그인
    expect(await state.signIn('a@a.com', 'wrong!'), '이메일 또는 비밀번호가 맞지 않아요.');
    expect(await state.signIn('a@a.com', '123456'), isNull);
    expect(state.user.diagnosed, isTrue);
    expect(state.records.single.id, mockRecords.first.id);
    expect(state.isScrapped('op-x'), isFalse);
    expect(state.isHomeActivityDone(step: 2, activityId: 'team-1'), isTrue);
    expect(state.missions.first.status, MissionStatus.doing);
    expect(state.teamPostById(mockTeamPosts.first.id), isNotNull);
  });

  test('서버에 로그인하면 샘플 모집 글은 안 보이고 실제 글만 보인다', () async {
    final server = FakeBackend();
    final state = AppState()..backend = server;
    expect(state.teamPosts, isNotEmpty); // 서버 없이 미리보기일 때는 샘플
    expect(await state.signUp(email: 's@s.com', password: '123456', role: UserRole.youth, fill: (u) => u), isNull);
    final samples = {for (final p in mockTeamPosts) p.id};
    expect(state.teamPosts.where((p) => samples.contains(p.id)), isEmpty);
  });

  test('미리보기 버튼(loginAs)으로 들어오면 서버에 저장하지 않는다', () async {
    final server = FakeBackend();
    final state = AppState()
      ..backend = server
      ..loginAs(UserRole.youth);
    state.saveRecord(mockRecords.first);
    state.toggleScrap('op-y');
    await settle();
    expect(server.records, isEmpty);
    expect(server.scraps, isEmpty);
    expect(server.users, isEmpty);
  });

  test('관심기업 공고 기준이 서버에 있으면 로그인할 때 받아서 준비도에 쓰고, 없으면 요청할 수 있다', () async {
    final server = FakeBackend()
      ..criteria['네이버__백엔드'] = {
        'company': '네이버',
        'job': '백엔드',
        'field': 'IT·데이터',
        'source': '사람인',
        'fetchedAt': '2026-11-30',
        'postingCount': 5,
        'detailCount': 4,
        'education': 'univ',
        'minEnglish': 750,
        'skills': ['Java', 'Spring'],
        'certificates': ['정보처리기사'],
      };
    await server.signUp('c@c.com', '123456');
    await server.saveUser(blankUser('uid-1', email: 'c@c.com').copyWith(name: '공고'));
    await server.saveProfile(
      'uid-1',
      const StoredProfile(
        diagnosis: DiagnosisProfile({
          'interest': 'IT·데이터',
          'company_preference': '대기업',
          'target_clarity': '목표 기업과 직무 모두 있어요',
          'target_company_name': '네이버',
          'target_job_name': '백엔드 개발',
        }),
      ),
    );
    await server.signOut();

    final state = AppState()..backend = server;
    expect(await state.signIn('c@c.com', '123456'), isNull);
    expect(state.targetCriteria?.key, '네이버__백엔드');
    final r = state.readiness;
    expect(r.target.fromPosting, isTrue);
    expect(r.target.toeicCutoff, 750);

    // 관심기업을 공고가 없는 회사로 바꾸면 러프 기준 → 요청
    state.updateDiagnosisAnswer('target_company_name', '한걸음전자');
    expect(state.targetCriteria, isNull);
    expect(state.readiness.target.fromPosting, isFalse);
    expect(await state.requestTargetCriteria(), isNull);
    expect(state.crawlRequestStatus, 'pending');
    expect(server.crawlRequests.keys, contains(criteriaKey('한걸음전자', '백엔드 개발')));
  });

  test('서버에 온통청년 정책이 있으면 STEP 3 카드·알림·상세 조회를 서버 것으로 바꾼다', () async {
    String ymd(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final now = DateTime.now();
    ProgramDetail policy(String id, int endInDays) => ProgramDetail.fromJson({
          'id': id,
          'originalId': id,
          'name': '서버 정책 $id',
          'category': '교육･직업훈련',
          'categories': ['교육･직업훈련'],
          'isNationwide': true,
          'applyPeriodType': '특정기간',
          'applyStart': ymd(now.subtract(const Duration(days: 3))),
          'applyEnd': ymd(now.add(Duration(days: endInDays))),
        });
    final server = FakeBackend()
      ..youthPolicies = YouthPolicyLists(
        step3: [policy('S1', 20), policy('S2', 30)],
        deadline: [policy('D1', 3)],
        fresh: [policy('N1', 40)],
      );
    await server.signUp('p@p.com', '123456');
    await server.saveUser(blankUser('uid-1', email: 'p@p.com').copyWith(name: '정책'));
    await server.signOut();

    final step3Before = mockOpportunities.where((o) => o.step == 3).toList();
    final state = AppState()..backend = server;
    expect(await state.signIn('p@p.com', '123456'), isNull);
    addTearDown(() {
      // 다른 테스트가 원래 목록을 보도록 되돌리기
      mockOpportunities
        ..removeWhere((o) => o.step == 3)
        ..addAll(step3Before);
      serverPolicies.clear();
    });

    expect(state.policiesFromServer, isTrue);
    expect([for (final o in mockOpportunities.where((o) => o.step == 3)) o.id], ['S1', 'S2']);
    expect(findOntongProgram('D1')?.name, '서버 정책 D1');
    final ids = [for (final n in state.notices) n.id];
    expect(ids, containsAll(['nd-D1', 'nn-N1']));
    expect(ids.where((id) => RegExp(r'^n[dn]\d').hasMatch(id)), isEmpty); // 앱에 넣어 둔 정책 알림은 빠짐
    expect(ids, contains('n-step1')); // STEP 1 알림은 그대로
  });

  test('팀 신청 → 팀장이 받은 신청 보고 수락 → 신청자에게 결과 · 팀원 공개 프로필', () async {
    final server = FakeBackend();
    // 팀장 가입 → 모집 글
    final leader = AppState()..backend = server;
    expect(await leader.signUp(email: 'lead@a.com', password: '123456', role: UserRole.youth, fill: (u) => u.copyWith(name: '팀장')), isNull);
    const post = TeamPost(
      id: 'post-1', category: '스터디', title: '엑셀 스터디', desc: '같이 해요', current: 1, max: 2,
      weeks: 4, perWeek: 1, mode: '온라인', leaderId: 'uid-1', postedAgo: '방금 전',
    );
    leader.addTeamPost(post);
    await settle();
    leader.logout();

    // 신청자 가입 → 기록 하나 → 그 기록을 함께 보내며 신청
    final applicant = AppState()..backend = server;
    expect(await applicant.signUp(email: 'mem@a.com', password: '123456', role: UserRole.youth, fill: (u) => u.copyWith(name: '신청자')), isNull);
    applicant.saveRecord(mockRecords.first);
    await settle();
    expect(applicant.teamPostById('post-1'), isNotNull);
    expect(applicant.memberById('uid-1')?.name, '팀장', reason: '팀장 공개 프로필');
    applicant.applyTeam(TeamApplication(
      postId: 'post-1', role: '상관없어요', availableTime: '주말', message: '열심히 할게요!',
      sharedRecordIds: [mockRecords.first.id], appliedAt: DateTime(2026, 12, 1),
    ));
    await settle();
    expect(server.applicants['post-1']?.keys, ['uid-2']);
    expect(asList(server.applicants['post-1']!['uid-2']!['sharedRecords']), hasLength(1));
    expect(asMap(asList(server.applicants['post-1']!['uid-2']!['sharedRecords']).single).containsKey('raw'), isFalse,
        reason: '기록 원문은 보내지 않음');
    applicant.logout();

    // 팀장 다시 로그인 → 새 신청 1건 → 수락
    expect(await leader.signIn('lead@a.com', '123456'), isNull);
    expect(leader.pendingApplicantCount('post-1'), 1);
    final got = leader.applicantsOf('post-1').single;
    expect(got.applicantName, '신청자');
    expect(leader.memberById('uid-2')?.name, '신청자');
    expect(leader.recordsOf('uid-2').single.title, mockRecords.first.title, reason: '함께 보낸 기록만 보임');
    expect(leader.decideApplicant('post-1', 'uid-2', accept: true), isNull);
    expect(leader.teamPostById('post-1')!.memberIds, ['uid-2']);
    expect(leader.teamPostById('post-1')!.current, 2);
    await settle();
    expect(server.teamPosts['post-1']!['memberIds'], ['uid-2']);
    leader.logout();

    // 신청자 다시 로그인 → 참여 확정
    expect(await applicant.signIn('mem@a.com', '123456'), isNull);
    expect(applicant.applicationFor('post-1')?.status, ApplicationStatus.accepted);
    expect(applicant.acceptedTeams.map((p) => p.id), contains('post-1'));
    // 로그인할 때 결과가 바뀐 걸 알게 되면 알림 + 내 신청 목록에도 결과 저장
    expect(applicant.notices.map((n) => n.id), contains('team-post-1-accepted'));
    expect(applicant.notices.firstWhere((n) => n.id == 'team-post-1-accepted').step, 2);
    await settle();
    expect(server.apps['uid-2']?['post-1']?['status'], 'accepted');
    // 정원 2명이 다 차서 모집 완료 → 팀장 활동에도 들어감
    expect(server.teamPosts['post-1']!['status'], 'full');
  });

  test('모집이 끝나면 신청자는 신청을 고치거나 취소할 수 없고, 팀장 글은 모집 중에도 홈 활동에 보인다', () {
    final state = AppState(); // 메모리 모드
    final other = mockTeamPosts.first;
    state.applyTeam(TeamApplication(postId: other.id, role: '상관없어요', availableTime: '주말', message: '처음 신청'));
    state.setTeamPostClosed(other.id, true); // (다른 기기의 팀장이) 모집 마감
    state.cancelTeamApplication(other.id);
    expect(state.applicationFor(other.id), isNotNull, reason: '마감 뒤에는 취소 안 됨');
    state.applyTeam(TeamApplication(postId: other.id, role: '기획', availableTime: '평일 저녁', message: '고친 신청'));
    expect(state.applicationFor(other.id)?.message, '처음 신청', reason: '마감 뒤에는 수정 안 됨');

    final mine = TeamPost(
      id: 'my-post', category: '스터디', title: '내 스터디', desc: '같이', current: 1, max: 3,
      weeks: 4, perWeek: 1, mode: '온라인', leaderId: state.user.id, postedAgo: '방금 전',
    );
    state.addTeamPost(mine);
    expect(state.homeTeams.map((p) => p.id), contains('my-post'), reason: '팀장 글은 모집 중이어도 홈에');
    expect(state.acceptedTeams.map((p) => p.id), isNot(contains('my-post')), reason: '준비도에는 모집이 끝난 뒤에');
  });

  test('모집 상태: 팀장이 마감하면 서버에 남고, 팀장 홈 활동에 들어간다 · 새로고침하면 결과가 바로 보인다', () async {
    final server = FakeBackend();
    final leader = AppState()..backend = server;
    await leader.signUp(email: 'l@l.com', password: '123456', role: UserRole.youth, fill: (u) => u.copyWith(name: '팀장'));
    const post = TeamPost(
      id: 'post-9', category: '스터디', title: '토익 스터디', desc: '같이', current: 1, max: 4,
      weeks: 4, perWeek: 1, mode: '온라인', leaderId: 'uid-1', postedAgo: '방금 전',
    );
    leader.addTeamPost(post);
    expect(leader.acceptedTeams.map((p) => p.id), isNot(contains('post-9')), reason: '모집 중에는 아직 활동 아님');
    leader.setTeamPostClosed('post-9', true);
    await settle();
    expect(server.teamPosts['post-9']!['status'], 'closed');
    expect(teamPostFromJson('post-9', server.teamPosts['post-9']!).isClosed, isTrue, reason: '다시 불러와도 마감 유지');
    expect(leader.acceptedTeams.map((p) => p.id), contains('post-9'));
    leader.setTeamPostClosed('post-9', false);
    await settle();
    expect(server.teamPosts['post-9']!['status'], 'recruiting');

    // 신청자: 로그인해 둔 채로 팀장이 수락 → STEP 2 새로고침하면 바로 반영
    final applicant = AppState()..backend = server;
    leader.logout();
    await applicant.signUp(email: 'a@a.com', password: '123456', role: UserRole.youth, fill: (u) => u.copyWith(name: '신청'));
    applicant.applyTeam(TeamApplication(postId: 'post-9', role: '상관없어요', availableTime: '주말', message: '함께해요'));
    await settle();
    server.applicants['post-9']!['uid-2']!['status'] = 'rejected'; // 팀장이 다른 기기에서 거절
    await applicant.refreshTeams();
    expect(applicant.applicationFor('post-9')?.status, ApplicationStatus.rejected);
    expect(applicant.notices.first.title, contains('아쉽게 마감'));
  });

  test('자동 로그인을 끄고 로그인했으면 다음 실행 때 로그인 화면에 머문다', () async {
    final server = FakeBackend();
    final prefs = MemoryLocalPrefs();
    await server.signUp('c@c.com', '123456');
    await server.saveUser(blankUser('uid-1', email: 'c@c.com').copyWith(name: '수동'));
    await server.signOut();

    final first = AppState()
      ..backend = server
      ..prefs = prefs;
    expect(await first.signIn('c@c.com', '123456', autoLogin: false), isNull);
    await settle();
    expect(await prefs.getBool(AppState.autoLoginKey), isFalse);

    // 앱을 다시 켬 (Firebase 에는 로그인이 남아 있음)
    final again = AppState()
      ..backend = server
      ..prefs = prefs;
    expect(await again.restoreSession(), isFalse);
    expect(again.autoLogin, isFalse);
    expect(server.signedIn, isNull, reason: '남아 있던 로그인을 지움');
  });

  test('가입하면 인증 메일을 보내고, 인증하면 안내가 사라진다', () async {
    final server = FakeBackend();
    final state = AppState()..backend = server;
    await state.signUp(email: 'v@v.com', password: '123456', role: UserRole.youth, fill: (u) => u);
    await settle();
    expect(server.verificationMails, 1);
    expect(state.needsEmailVerification, isTrue);
    expect(await state.sendEmailVerification(), contains('1분'), reason: '바로 또 누르면 안 보냄');
    server.verified.add('uid-1');
    expect(await state.checkEmailVerified(), isTrue);
    expect(state.needsEmailVerification, isFalse);
  });

  test('AI 경험 리포트는 기록이 바뀔 때만 다시 부르고 서버에 저장한다', () async {
    final server = FakeBackend();
    final judge = _FakeReportJudge();
    final state = AppState()
      ..backend = server
      ..reportJudge = judge;
    await state.signUp(email: 'r@r.com', password: '123456', role: UserRole.youth, fill: (u) => u.copyWith(name: '리포트'));
    state.saveRecord(mockRecords.first);
    await state.refreshReport();
    await state.refreshReport();
    expect(judge.calls, 1);
    expect(state.aiReport?.headline, '꾸준함을 갖춘 리포트입니다');
    expect(state.aiReport?.skills.single.recordIds, [mockRecords.first.id]);
    await settle();
    expect(asMap(server.users['uid-1']?['profile'])['report'], isNotNull);

    state.saveRecord(mockRecords[1]);
    expect(state.aiReport, isNull, reason: '기록이 바뀌면 규칙 리포트로');
    await state.refreshReport();
    expect(judge.calls, 2);
  });

  test('저장한 자기소개서는 목표·문항·근거 활동과 함께 서버에 남는다', () async {
    final server = FakeBackend();
    final state = AppState()..backend = server;
    await state.signUp(email: 'e@e.com', password: '123456', role: UserRole.youth, fill: (u) => u.copyWith(name: '자소서'));
    final r = mockRecords.first;
    state.saveRecord(r);
    state.saveEssay(SavedEssay(
      id: 'essay-1',
      createdAt: DateTime(2026, 12, 1),
      company: '한국전력공사',
      job: '사무 행정',
      companyType: '공공기관',
      question: '지원 동기와 입사 후 하고 싶은 일을 적어 주세요.',
      questionKey: '지원 동기',
      limit: 500,
      title: '[꾸준함으로 증명한 성실성]',
      body: '저는 …',
      sources: [EssaySource(recordId: r.id, title: r.title, date: r.date, step: r.step)],
    ));
    await settle();
    expect(server.essays['uid-1']?.keys, ['essay-1']);

    state.logout();
    expect(state.essays, isEmpty);
    expect(await state.signIn('e@e.com', '123456'), isNull);
    final e = state.essays.single;
    expect(e.targetLabel, '한국전력공사 · 사무 행정');
    expect(e.questionKey, '지원 동기');
    expect(e.usedSources.single.title, r.title);

    // 직접 고치기 → 같은 문서에 덮어씀, 지우기
    state.saveEssay(e.copyWith(body: '고친 글', updatedAt: DateTime(2026, 12, 2)));
    await settle();
    expect(server.essays['uid-1']!['essay-1']!['body'], '고친 글');
    state.deleteEssay('essay-1');
    await settle();
    expect(server.essays['uid-1'], isEmpty);
  });

  test('서버 없이 실행해도 가입한 이메일·비밀번호가 맞아야 로그인된다', () {
    final state = AppState(); // backend 없음 (메모리 모드)
    expect(state.signInLocal('nobody@a.com', '123456'), contains('가입된 이메일이 아니에요'));
    expect(
      state.signUpLocal(email: 'm@m.com', password: '123', role: UserRole.youth, fill: (u) => u),
      contains('6자 이상'),
    );
    expect(
      state.signUpLocal(email: 'M@m.com ', password: 'abc123', role: UserRole.youth, fill: (u) => u.copyWith(name: '메모리')),
      isNull,
    );
    expect(state.user.name, '메모리');
    expect(state.user.diagnosed, isFalse);
    state.updateUser((u) => u.copyWith(diagnosed: true));
    expect(state.signUpLocal(email: 'm@m.com', password: 'abc123', role: UserRole.youth, fill: (u) => u), contains('이미 가입된'));
    state.logout();

    expect(state.signInLocal('m@m.com', 'wrong1'), '이메일 또는 비밀번호가 맞지 않아요.');
    expect(state.user.name, isNot('메모리'));
    expect(state.signInLocal('m@m.com', 'abc123'), isNull);
    expect(state.user.name, '메모리');
    expect(state.user.diagnosed, isTrue, reason: '로그아웃 전 상태를 이어서');
  });

  test('앱을 다시 켜면 남아 있는 로그인으로 이어서 들어간다 (한 번만)', () async {
    final server = FakeBackend();
    await server.signUp('b@b.com', '123456');
    await server.saveUser(blankUser('uid-1', email: 'b@b.com').copyWith(name: '자동'));

    final state = AppState()..backend = server;
    expect(await state.restoreSession(), isTrue);
    expect(state.user.name, '자동');
    expect(await state.restoreSession(), isFalse);
  });

  // ───────── 포트폴리오 (활동 기록 화면) · 공개 설정
  ActivityRecord rec(String id, {int step = 1, String title = '기록', String? activityId}) => ActivityRecord(
        id: id,
        step: step,
        title: title,
        date: '2026-12-06',
        raw: '원문 메모',
        star: const Star(s: 's', t: 't', a: 'a', r: 'r'),
        activityId: activityId,
      );

  test('포트폴리오: 완료한 활동은 기록이 없어도 카드로 남고, 기록을 쓰면 그 카드에 묶인다', () {
    final state = AppState()..loginAs(UserRole.youth);
    final me = state.user.id;
    final o = mockOpportunities.firstWhere((o) => o.step == 3);
    state.addHomeOpportunity(id: o.id, step: 3);
    state.toggleHomeActivityDone(step: 3, activityId: o.id);
    final key = PortfolioItem.activityKey(3, o.id);
    expect(state.portfolioItem(me, key)?.hasPortfolio, isFalse, reason: '기록을 안 써도 카드가 남음');

    state.saveRecord(rec('rec-x', step: 3, title: '다른 제목', activityId: o.id));
    expect(state.portfolioItem(me, key)!.records.single.id, 'rec-x');
    expect(state.portfolioItem(me, PortfolioItem.recordKey('rec-x')), isNull, reason: '활동 카드 안에 묶임');

    // 잘못 완료 → 활동중으로 변경: 카드는 빠지고, 쓴 기록은 기록 카드로 남음
    state.undoDone(state.portfolioItem(me, key)!.activity!);
    expect(state.portfolioItem(me, key), isNull);
    expect(state.isHomeActivityDone(step: 3, activityId: o.id), isFalse);
    expect(state.portfolioItem(me, PortfolioItem.recordKey('rec-x')), isNotNull);

    // 다시 완료하고 삭제: 기록도 지워지고, 그만둔 활동이 돼서 홈에도 안 나옴
    state.toggleHomeActivityDone(step: 3, activityId: o.id);
    state.deletePortfolioItem(state.portfolioItem(me, key)!);
    expect(state.portfolioItem(me, key), isNull);
    expect(state.recordById('rec-x'), isNull);
    expect(state.isActivityStopped(step: 3, activityId: o.id), isTrue);
  });

  test('포트폴리오: 예전 기록(활동 id 없음)은 같은 STEP·같은 제목의 완료 활동에 묶인다', () {
    final state = AppState()..loginAs(UserRole.youth);
    final m = state.missions.firstWhere((m) => m.status != MissionStatus.done);
    state.updateMission(m.id, (x) => x.copyWith(status: MissionStatus.done));
    state.saveRecord(rec('old-1', title: m.title));
    final it = state.portfolioItem(state.user.id, PortfolioItem.activityKey(1, m.id))!;
    expect(it.records.map((r) => r.id), contains('old-1'));
  });

  test('공개 설정: 숨긴 기록은 공개 프로필에 안 올라가고, 자기소개서는 켠 것만 (원문 메모는 안 올림)', () async {
    final server = FakeBackend();
    final state = AppState()..backend = server;
    expect(await state.signUp(email: 'pub@p.com', password: '123456', role: UserRole.youth, fill: (u) => u.copyWith(name: '공개')), isNull);
    final uid = state.user.id;
    expect(state.isPublic(PortfolioItem.recordKey('x')), isTrue, reason: '포트폴리오는 기본 공개');
    expect(state.isPublic(PortfolioItem.essayKey('x')), isFalse, reason: '자기소개서는 기본 비공개');

    state.saveRecord(rec('r1', title: '공개 기록'));
    state.saveRecord(rec('r2', title: '숨길 기록'));
    state.setPublic(PortfolioItem.recordKey('r2'), false);
    state.saveEssay(SavedEssay(id: 'e1', createdAt: DateTime(2026, 12, 1), question: '문항', limit: 500, title: '[제목]', body: '본문'));
    await settle();
    var p = publicProfileFromJson(uid, server.publicProfiles[uid]!);
    expect(p.publicRecords.map((r) => r.id).toSet(), {'r1'});
    expect(p.publicRecords.single.raw, isEmpty);
    expect(p.publicEssays, isEmpty);

    state.setPublic(PortfolioItem.essayKey('e1'), true);
    await settle();
    p = publicProfileFromJson(uid, server.publicProfiles[uid]!);
    expect(p.publicEssays.single.id, 'e1');
    expect(p.publicEssays.single.body, '본문');
  });

  test('활동제공자 STEP 4 공고는 크롤링한 공고(JobPostings)와 같은 모양으로 저장 · 표시', () {
    const p = Program(
      id: 'pg-j', step: 4, kind: OpportunityKind.job, title: '2027 신입 백엔드 채용', org: '한걸음회사', region: '구미',
      capacity: '2명', deadline: '2099-12-31', startDate: '', endDate: '', target: '', desc: '서버 개발', link: '',
      job: '백엔드 개발', employment: '정규직', career: '신입', education: '대졸 이상', minGpa: 3.0,
      englishExam: 'TOEIC', englishScore: '700', certificates: ['정보처리기사'], skills: ['Java', 'Spring'],
      experiences: ['웹 서비스 개발 프로젝트 경험'], portfolio: true,
    );
    final j = programToJson(p);
    expect(j['job'], '백엔드 개발');
    expect(j['company'], '한걸음회사');
    expect(asMap(j['requirements'])['skills'], ['Java', 'Spring']);
    expect(asMap(asMap(j['requirements'])['english'])['score'], '700');

    final back = programFromJson('pg-j', j);
    expect(back.requirementLines, p.requirementLines);
    expect(back.requirementLines, contains('기술: Java, Spring'));
    expect(back.requirementLines, contains('어학: TOEIC 700 이상'));

    final o = opportunityOfProgram(back);
    expect(o.field, '백엔드 개발');
    expect(o.employment, '정규직');
    expect(o.career, '신입');
    expect(o.requirements, contains('관련 경험: 웹 서비스 개발 프로젝트 경험'));

    final d = ProgramDetail.fromRegistered(back);
    expect(d.provisionMethod, '정규직');
    expect(d.subCategory, '백엔드 개발');
    expect(d.extraEligibility, contains('학력: 대졸 이상'));
  });

  test('날짜는 숫자만 쳐도 YYYY-MM-DD 로', () {
    expect(normalizeDate('20261231'), '2026-12-31');
    expect(normalizeDate('2026-12-31'), '2026-12-31');
    expect(normalizeDate('2026.1.5'), isNull, reason: '자리수가 모자람');
    expect(normalizeDate('20260230'), isNull, reason: '없는 날짜');
    const f = DateDigitsFormatter();
    TextEditingValue type(String old, String text) =>
        f.formatEditUpdate(TextEditingValue(text: old), TextEditingValue(text: text));
    expect(type('', '202612').text, '2026-12');
    expect(type('2026-12', '2026-123').text, '2026-12-3');
    expect(type('2026-12', '2026-1').text, '2026-1', reason: '숫자 지우기');
    expect(type('2026-12-3', '2026-12').text, '2026-12');
    expect(type('2026-12', '2026-12-').text, '2026-12');
  });

  test('미리보기 활동제공자는 시연용 활동·참가자가 들어 있고, 로그아웃하면 빠진다', () {
    final state = AppState()..loginAs(UserRole.institution);
    expect(state.myPrograms.map((p) => p.id), containsAll(['pg-sample-job', 'pg-sample-camp']));
    final job = state.programApplicantsOf('pg-sample-job');
    expect(job, hasLength(12));
    expect(job.where((a) => a.essay != null), isNotEmpty, reason: '지원 완료한 사람은 제출한 자소서');
    expect(findOpportunity('pg-sample-job')?.requirements, contains('기술: SQL, Python, Excel'));
    state.logout();
    expect(state.myPrograms, isEmpty);
    expect(findOpportunity('pg-sample-job'), isNull);
  });

  test('활동제공자: 로그인하면 일반 화면, 전환 버튼으로 활동제공자 화면', () {
    final state = AppState()..loginAs(UserRole.institution);
    expect(state.isProvider, isTrue);
    expect(state.isInstitution, isFalse, reason: '처음엔 일반 사용자 화면');
    state.setProviderMode(true);
    expect(state.isInstitution, isTrue);
    state.logout();
    expect(state.providerMode, isFalse);
    final youth = AppState()..loginAs(UserRole.youth);
    youth.setProviderMode(true);
    expect(youth.isInstitution, isFalse, reason: '일반 계정은 전환 안 됨');
  });

  test('STEP 4 활동 완료 = 지원 완료: 제출한 자기소개서 · 단계가 지원현황과 AI 재료에 남는다', () {
    final state = AppState()..loginAs(UserRole.youth);
    state.saveEssay(SavedEssay(
      id: 'essay-o7',
      createdAt: DateTime(2026, 12, 1),
      company: '청년재단',
      job: '데이터 모니터링',
      companyType: '중소기업',
      question: '지원 동기',
      questionKey: '지원 동기',
      limit: 500,
      title: '',
      body: '정리하는 일을 좋아해요',
      opportunityId: 'o7',
    ));
    state.addHomeOpportunity(id: 'o7', step: 4);
    state.completeJobApplication('o7', essayId: 'essay-o7');
    expect(state.isHomeActivityDone(step: 4, activityId: 'o7'), isTrue);
    expect(state.isApplied('o7'), isTrue);
    expect(state.submittedEssayId('o7'), 'essay-o7');
    expect(state.applicationSummary.join('\n'), allOf(contains('청년재단'), contains('지원 완료 · 자소서 제출')));

    state.setApplyStage('o7', ApplyStage.interview);
    expect(state.readinessNeedsUpdate, isTrue, reason: '지원 단계도 AI 재료');
    expect(state.applicationSummary.join('\n'), contains('면접'));
    state.setSubmittedEssay('o7', null);
    expect(state.submittedEssayId('o7'), isNull);
  });

  test('활동제공자가 등록한 활동은 STEP 목록에 보이고, 지원자와 제출한 자기소개서를 볼 수 있다', () async {
    final server = FakeBackend();
    final provider = AppState()..backend = server;
    expect(await provider.signUp(email: 'p@p.com', password: '123456', role: UserRole.institution, fill: (u) => u.copyWith(name: '한걸음회사')), isNull);
    addTearDown(() => mockOpportunities.removeWhere((o) => o.id == 'pg-1'));
    provider.addProgram(Program(
      id: 'pg-1', step: 4, kind: OpportunityKind.job, title: '주니어 데이터 분석가', org: '한걸음회사', region: '서울',
      capacity: '1', deadline: '2099-12-31', startDate: '', endDate: '', target: '신입', desc: '데이터 정리', link: '',
      ownerUid: provider.user.id,
    ));
    await settle();
    expect(provider.myPrograms.map((p) => p.id), ['pg-1']);
    // 수정: 서버 문서와 STEP 4 카드가 같이 바뀜
    provider.updateProgram(programFromJson('pg-1', {
      ...server.programs['pg-1']!,
      'title': '주니어 데이터 분석가 (수정)',
      'job': '데이터 분석',
    }));
    await settle();
    expect(server.programs['pg-1']!['title'], '주니어 데이터 분석가 (수정)');
    expect(server.programs['pg-1']!['ownerUid'], provider.user.id);
    expect(findOpportunity('pg-1')?.title, '주니어 데이터 분석가 (수정)');
    expect(findOpportunity('pg-1')?.field, '데이터 분석');
    provider.logout();
    expect(mockOpportunities.where((o) => o.id == 'pg-1'), isEmpty, reason: '로그아웃하면 빠짐');

    final youth = AppState()..backend = server;
    expect(await youth.signUp(email: 'y@y.com', password: '123456', role: UserRole.youth, fill: (u) => u.copyWith(name: '지원자', gender: 'female', age: 25, address: '경상북도 구미시')), isNull);
    expect(mockOpportunities.where((o) => o.id == 'pg-1'), hasLength(1), reason: '다른 사람에게도 한 번만 보임');
    youth.saveEssay(SavedEssay(
      id: 'essay-pg', createdAt: DateTime(2026, 12, 2), company: '한걸음회사', job: '주니어 데이터 분석가',
      companyType: '중소기업', question: '지원 동기', questionKey: '지원 동기', limit: 500, title: '', body: '데이터가 좋아요',
      opportunityId: 'pg-1',
    ));
    youth.toggleScrap('pg-1');
    await settle();
    expect(server.programApplicants['pg-1']![youth.user.id]!['status'], 'scrapped', reason: '스크랩만 해도 현황분석에');
    youth.addHomeOpportunity(id: 'pg-1', step: 4);
    await settle();
    expect(server.programApplicants['pg-1']?.keys, [youth.user.id]);
    expect(server.programApplicants['pg-1']![youth.user.id]!['status'], 'added');
    youth.completeJobApplication('pg-1', essayId: 'essay-pg');
    await settle();
    expect(server.programApplicants['pg-1']![youth.user.id]!['status'], 'done');
    final youthId = youth.user.id;
    youth.logout();

    expect(await provider.signIn('p@p.com', '123456'), isNull);
    await provider.loadProgramApplicants('pg-1');
    final a = provider.programApplicantsOf('pg-1').single;
    expect(a.name, '지원자');
    expect(a.status, ProgramApplicantStatus.done);
    expect(a.essay?.body, '데이터가 좋아요');
    expect((a.genderLabel, a.ageGroup, a.region), ('여', '20-30대', '경상북도 구미시'), reason: '지원현황 통계·분류용');
    expect(provider.memberById(youthId)?.name, '지원자', reason: '지원자 공개 프로필도 받아 둠');
  });
}

class _FakeReportJudge implements ReportJudge {
  int calls = 0;

  @override
  Future<AiReport> write(ReportInput input) async {
    calls++;
    return AiReport.fromJson({
      'headline': '꾸준함을 갖춘 ${input.name}입니다',
      'strength': '기록 ${input.records.length}개에서 꾸준함이 드러나요.',
      'skills': [
        {'name': '꾸준함', 'record_ids': [input.records.first.id, '없는-id']},
      ],
      'jobs': [
        {'name': '사무 보조', 'reason': '꾸준한 기록이 맞아요'},
      ],
      'gaps': [
        {'skill': '협업', 'todo': '팀 프로젝트 참여', 'step': 2},
      ],
    }, recordIds: input.recordIds);
  }
}
