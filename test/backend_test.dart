// 서버(Firebase) 연동 테스트 — 진짜 Firebase 없이, 메모리로 흉내 낸 FakeBackend 로 확인합니다.
// flutter test test/backend_test.dart
import 'package:flutter_test/flutter_test.dart';

import 'package:hangeoleum/data/backend.dart';
import 'package:hangeoleum/data/json_codec.dart';
import 'package:hangeoleum/data/mock_data.dart';
import 'package:hangeoleum/data/user_profile_store.dart';
import 'package:hangeoleum/models/diagnosis_profile.dart';
import 'package:hangeoleum/models/models.dart';
import 'package:hangeoleum/models/posting_criteria.dart';
import 'package:hangeoleum/state/app_state.dart';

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
  String? signedIn;
  int signOutCalls = 0;

  @override
  String? get currentUid => signedIn;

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
  Future<List<TeamPost>> loadTeamPosts() async =>
      [for (final e in teamPosts.entries) teamPostFromJson(e.key, e.value)];

  @override
  Future<void> addTeamPost(TeamPost post) async {
    teamPosts[post.id] = teamPostToJson(post);
  }

  @override
  Future<List<Program>> loadPrograms() async => [for (final e in programs.entries) programFromJson(e.key, e.value)];

  @override
  Future<void> addProgram(String ownerUid, Program program) async {
    programs[program.id] = {...programToJson(program), 'ownerUid': ownerUid};
  }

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

  test('앱을 다시 켜면 남아 있는 로그인으로 이어서 들어간다 (한 번만)', () async {
    final server = FakeBackend();
    await server.signUp('b@b.com', '123456');
    await server.saveUser(blankUser('uid-1', email: 'b@b.com').copyWith(name: '자동'));

    final state = AppState()..backend = server;
    expect(await state.restoreSession(), isTrue);
    expect(state.user.name, '자동');
    expect(await state.restoreSession(), isFalse);
  });
}
