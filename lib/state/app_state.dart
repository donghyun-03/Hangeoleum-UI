// 앱 전역 상태 (provider 의 ChangeNotifier). 서버(Firebase)에 로그인하면 Firestore 에도 저장되고, 아니면 메모리에만 있습니다.
// 기능별로 섹션을 나눠 두었습니다. 자기 기능 섹션만 수정하면 병합 충돌이 줄어듭니다.
//
// 화면에서 쓰는 법
//   읽기(값이 바뀌면 다시 그림):  final state = context.watch<AppState>();
//   액션 호출(버튼 onPressed 등): context.read<AppState>().toggleScrap(id);
//
// 서버(Firebase): backend 가 있고 signIn/signUp 으로 로그인했으면, 각 액션이 값을 바꾼 뒤 _push 로 서버에도 저장합니다.
//   화면은 지금처럼 동기 액션만 부르면 됩니다. 저장은 뒤에서 하고, 실패하면 콘솔에 [서버 저장 실패] 가 찍힙니다.
//   개발용 미리보기 버튼(loginAs)으로 들어오면 서버에 저장하지 않습니다.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/backend.dart';
import '../data/diagnosis_data.dart';
import '../data/json_codec.dart';
import '../data/byok_store.dart';
import '../data/local_prefs.dart';
import '../data/mock_data.dart';
import '../data/provider_sample_data.dart';
import '../models/models.dart';
import '../models/diagnosis_profile.dart';
import '../models/portfolio.dart';
import '../models/program_applicant.dart';
import '../models/posting_criteria.dart';
import '../models/saved_essay.dart';
import '../models/team_models.dart';
import '../data/user_profile_store.dart';
import '../services/essay_service.dart' show essayService, AiEssayService, FallbackEssayService;
import '../services/llm_config.dart';
import '../services/readiness_ai.dart';
import '../services/readiness_service.dart';
import '../services/recommend_ai.dart';
import '../services/report_ai.dart';
import '../services/star_service.dart' show starService, BazeStarService, FallbackStarService;
import '../data/home_recommendation_data.dart';

class AppState extends ChangeNotifier {
  // ───────────────────────── 사용자 / 인증
  AppUser _user = mockUser;
  AppUser get user => _user;
  /// 활동제공자(기업 관계자·기관) 계정인지. 로그인하면 일반 사용자 화면으로 들어가고, 홈 오른쪽 위에서 활동제공자 화면으로 바꿔요.
  bool get isProvider => _user.role == UserRole.institution;

  /// 지금 활동제공자 화면인지 (활동 추가 · 지원자 보기)
  bool _providerMode = false;
  bool get providerMode => _providerMode;

  /// 활동제공자 화면을 보고 있는지. (예전에는 기관 계정이면 항상 true 였어요)
  /// 일반 화면일 때는 활동제공자도 일반 사용자처럼 진단·준비도·기록을 써요.
  bool get isInstitution => isProvider && _providerMode;

  void setProviderMode(bool on) {
    if (!isProvider || _providerMode == on) return;
    _providerMode = on;
    notifyListeners();
  }

  void updateUser(AppUser Function(AppUser u) change) {
    final before = _readinessMaterials(_user);
    final beforeAddress = _user.address.trim();
    _user = change(_user);
    _pushUser();
    if (_readinessMaterials(_user) != before) {
      _markReadinessStale();
      _saveProfile();
    } else if (_user.address.trim() != beforeAddress) {
      // 지역만 바뀌었으면 준비도는 그대로 두고 홈 추천만 다시 고름
      _recsStale = true;
      _recsFailed = false;
      _saveProfile();
    }
    notifyListeners();
  }

  /// 준비도 판단에 쓰는 사용자 정보 (학력·전공·학점·내신·어학·자격증)
  static String _readinessMaterials(AppUser u) => [
        u.education,
        u.major,
        u.gpa,
        u.gpaScale,
        u.schoolGrade,
        [for (final l in u.languages) '${l.exam}:${l.score}'].join(','),
        [for (final c in u.certificates) c.name].join(','),
      ].join('|');

  // ───────────────────────── 서버 (Firebase) 로그인 · 저장
  /// 서버. null 이면 메모리만 씁니다. (main.dart 에서 넣어 줌, 테스트에서는 가짜를 넣을 수 있음)
  Backend? backend;
  bool get hasBackend => backend != null;

  /// 서버에 로그인한 사용자 uid. null 이면 서버에 저장하지 않습니다. (개발용 미리보기 버튼)
  String? _uid;
  bool get signedInToServer => _uid != null;

  bool _restoreTried = false;

  /// 서버 저장을 뒤에서 실행합니다. 화면을 기다리게 하지 않아요.
  void _push(Future<void> Function(Backend b, String uid) write) {
    final b = backend;
    final uid = _uid;
    if (b == null || uid == null) return;
    unawaited(
      write(b, uid).catchError((Object e) => debugPrint('[서버 저장 실패] $e')),
    );
  }

  void _pushUser() {
    final u = _user;
    _push((b, _) => b.saveUser(u));
    _pushPublicProfile();
  }

  void _pushHome() {
    final home = _homeSnapshot();
    _push((b, uid) => b.saveHome(uid, home));
    _pushPublicProfile();
  }

  // ── 자동 로그인 (이 기기에만 저장: data/local_prefs.dart)
  /// 기기 저장소. main.dart 에서 SharedLocalPrefs 를 넣고, 테스트는 메모리 그대로 씁니다.
  LocalPrefs prefs = MemoryLocalPrefs();
  static const autoLoginKey = 'autoLogin';

  /// 앱을 다시 켤 때 로그인을 이어 갈지. 저장된 값이 없으면 true (Firebase 기본 동작과 같음)
  bool _autoLogin = true;
  bool get autoLogin => _autoLogin;

  // ── 이메일 인증
  /// 미리보기·메모리 모드에서는 인증 안내를 띄우지 않도록 기본값 true
  bool _emailVerified = true;
  bool get emailVerified => _emailVerified;

  /// 서버 계정인데 아직 메일 인증을 안 했는지 (내 정보 화면 안내)
  bool get needsEmailVerification =>
      signedInToServer && !_emailVerified && !isInstitution;
  DateTime? _verificationSentAt;

  /// 인증 메일 (다시) 보내기. 1분 안에 또 누르면 보내지 않아요. 성공하면 null
  Future<String?> sendEmailVerification() async {
    final b = backend;
    if (b == null || _uid == null) return '서버에 로그인한 계정만 인증할 수 있어요.';
    final last = _verificationSentAt;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 1)) {
      return '방금 보냈어요. 1분 뒤에 다시 보낼 수 있어요.';
    }
    try {
      await b.sendEmailVerification();
      _verificationSentAt = DateTime.now();
      return null;
    } on BackendAuthException catch (e) {
      return e.message;
    } catch (e) {
      debugPrint('[인증 메일 실패] $e');
      return '메일을 보내지 못했어요. 잠시 후 다시 해 주세요.';
    }
  }

  /// 메일의 링크를 누른 뒤 "인증했어요" → 서버에서 다시 확인
  Future<bool> checkEmailVerified() async {
    final b = backend;
    if (b == null || _uid == null) return _emailVerified;
    try {
      _emailVerified = await b.reloadEmailVerified();
    } catch (e) {
      debugPrint('[인증 확인 실패] $e');
    }
    notifyListeners();
    return _emailVerified;
  }

  /// 이메일 로그인. 성공하면 null, 실패하면 화면에 띄울 문장.
  /// [autoLogin] 을 주면 이 기기에 저장해서 다음 실행 때 로그인을 이어 갈지 정합니다.
  Future<String?> signIn(
    String email,
    String password, {
    bool? autoLogin,
  }) async {
    final b = backend;
    if (b == null) return '서버가 연결되어 있지 않아요. (firebase_options.dart 확인)';
    if (autoLogin != null) {
      _autoLogin = autoLogin;
      unawaited(
        prefs
            .setBool(autoLoginKey, autoLogin)
            .catchError((Object e) => debugPrint('[설정 저장 실패] $e')),
      );
    }
    try {
      final uid = await b.signIn(email.trim(), password);
      await _enterServer(uid, email: email.trim());
      return null;
    } on BackendAuthException catch (e) {
      return e.message;
    } catch (e) {
      debugPrint('[로그인 실패] $e');
      return '내 정보를 불러오지 못했어요. 잠시 후 다시 해 주세요.';
    }
  }

  /// 이메일 회원가입. [fill] 로 가입 화면에서 받은 정보를 채웁니다. 성공하면 null.
  Future<String?> signUp({
    required String email,
    required String password,
    required UserRole role,
    required AppUser Function(AppUser u) fill,
  }) async {
    final b = backend;
    if (b == null) return '서버가 연결되어 있지 않아요. (firebase_options.dart 확인)';
    try {
      final uid = await b.signUp(email.trim(), password);
      _resetSession();
      _clearMine();
      _uid = uid;
      _user = fill(blankUser(uid, email: email.trim(), role: role));
      profileStore = MemoryUserProfileStore();
      await b.saveUser(_user);
      // 가입하자마자 인증 메일 (실패해도 가입은 끝난 것. 내 정보 화면에서 다시 보낼 수 있어요)
      _emailVerified = false;
      unawaited(sendEmailVerification());
      await _loadShared();
      await _loadTeamSide();
      _pushPublicProfile();
      notifyListeners();
      return null;
    } on BackendAuthException catch (e) {
      return e.message;
    } catch (e) {
      debugPrint('[가입 실패] $e');
      return '가입 정보를 저장하지 못했어요. 잠시 후 다시 해 주세요.';
    }
  }

  /// 앱을 켰을 때 이미 로그인된 계정이 있으면 이어서 들어갑니다. (앱 실행당 한 번만)
  Future<bool> restoreSession() async {
    if (_restoreTried) return false;
    _restoreTried = true;
    try {
      _autoLogin = await prefs.getBool(autoLoginKey) ?? true;
    } catch (_) {
      // 설정을 못 읽으면 기본값(true)
    }
    final b = backend;
    if (b == null) return false;
    final uid = await b.restoredUid(); // 웹은 저장된 로그인을 불러올 때까지 기다려야 해요
    if (uid == null) return false;
    if (!_autoLogin) {
      // 자동 로그인을 끄고 로그인했던 기기: 남아 있는 로그인을 지우고 로그인 화면에 머뭅니다.
      await b.signOut().catchError((Object e) => debugPrint('[로그아웃 실패] $e'));
      return false;
    }
    try {
      await _enterServer(uid);
      return true;
    } catch (e) {
      debugPrint('[자동 로그인 실패] $e');
      return false;
    }
  }

  /// 비밀번호 재설정 메일. 성공하면 null
  Future<String?> sendPasswordReset(String email) async {
    final b = backend;
    if (b == null) return '서버가 연결되어 있지 않아요.';
    try {
      await b.sendPasswordReset(email.trim());
      return null;
    } on BackendAuthException catch (e) {
      return e.message;
    }
  }

  /// 서버에서 내 데이터를 불러와 상태를 바꿉니다.
  Future<void> _enterServer(String uid, {String email = ''}) async {
    final b = backend!;
    _restoreTried = true;
    final mine = await b.loadMine(uid);
    _resetSession();
    _uid = uid;
    _user = mine.user ?? blankUser(uid, email: email);
    if (mine.user == null) _pushUser(); // 처음 로그인: Users/{uid} 문서 만들기
    _records
      ..clear()
      ..addAll(mine.records);
    _scraps
      ..clear()
      ..addAll(mine.scraps);
    _applications
      ..clear()
      ..addAll(mine.applications);
    _applyHome(mine.home);
    // 같이 보는 데이터(팀 글·공고·관심기업 기준)를 먼저 받아야 준비도가 공고 기준으로 계산돼요.
    await _loadShared();
    await _loadTeamSide();
    try {
      _essays
        ..clear()
        ..addAll(await b.loadEssays(uid));
    } catch (e) {
      debugPrint('[자기소개서 불러오기 실패] $e');
    }
    _emailVerified = b.emailVerified;
    // 진단 답·준비도·튜토리얼은 기존 저장소(profileStore)에 넣어 두고 _loadProfile 로 읽습니다.
    profileStore = MemoryUserProfileStore();
    if (mine.profile != null) profileStore.save(uid, mine.profile!);
    _loadProfile();
    await _loadMyLlm(); // 이 계정이 이 기기에 넣어 둔 AI 키 (없으면 실행할 때 넣은 키)
    _pushPublicProfile(); // 예전에 가입해서 공개 프로필이 없는 계정도 만들어 둠
    await _refreshCrawlStatus();
    notifyListeners();
  }

  /// 팀 모집 글 · 기관 프로그램 (모두 같이 보는 데이터). 실패해도 로그인은 계속합니다.
  Future<void> _loadShared() async {
    final b = backend;
    if (b == null) return;
    await _loadTeamPosts(b);
    try {
      final programs = await b.loadPrograms();
      _programs
        ..clear()
        ..addAll(programs);
      _syncProgramOpportunities();
    } catch (e) {
      debugPrint('[프로그램 불러오기 실패] $e');
    }
    await loadCrawledData();
  }

  Future<void> _loadTeamPosts(Backend b) async {
    try {
      final posts = await b.loadTeamPosts();
      // 서버에 로그인하면 실제 모집 글만 보여요. (샘플 글은 서버 없이 미리보기로 들어갈 때만)
      _teamPosts
        ..clear()
        ..addAll(posts);
    } catch (e) {
      debugPrint('[팀 모집 글 불러오기 실패] $e');
      // 못 받아도 샘플 글이 실제 글처럼 보이지 않게
      final samples = {for (final p in mockTeamPosts) p.id};
      _teamPosts.removeWhere((p) => samples.contains(p.id));
    }
  }

  bool _teamsRefreshing = false;
  bool get teamsRefreshing => _teamsRefreshing;

  /// STEP 2 를 열 때·당겨서 새로고침할 때: 새 모집 글, 내 신청의 결과(수락·거절), 내 글에 들어온 신청을 다시 받아요.
  /// 서버에 로그인하지 않았으면 아무것도 안 해요.
  Future<void> refreshTeams() async {
    final b = backend;
    if (b == null || _uid == null || _teamsRefreshing) return;
    _teamsRefreshing = true;
    notifyListeners();
    try {
      await _loadTeamPosts(b);
      await _loadTeamSide(notifyChanges: true);
    } finally {
      _teamsRefreshing = false;
      notifyListeners();
    }
  }

  // ───────────────────────── 크롤링 데이터 (STEP 4 공고 · 관심기업 공고 기준)
  // 크롤러(tool/crawl_postings.py → tool/upload_to_firestore.py)가 Firestore 에 올리고, 앱은 읽기만 합니다.

  final List<PostingCriteria> _criteria = [];
  List<PostingCriteria> get companyCriteria => List.unmodifiable(_criteria);

  int _jobPostingCount = 0;

  /// STEP 4 가 서버 공고(크롤링)인지. false 면 샘플 공고
  bool get jobPostingsFromServer => _jobPostingCount > 0;

  /// 내 관심기업·희망 직무에 맞는 공고 기준. 없으면 null → 준비도는 러프 기준
  PostingCriteria? get targetCriteria {
    final d = effectiveDiagnosis;
    return matchCriteria(
      _criteria,
      company: d.targetCompanyName,
      job: d.targetJobName,
    );
  }

  String? _crawlStatus;

  /// 내 관심기업 공고 기준 요청 상태 ('pending' / 'done' / 'not_found' / 'error' / null=요청 안 함)
  String? get crawlRequestStatus => _crawlStatus;

  /// STEP 4 공고와 관심기업 기준을 서버에서 다시 받습니다. (로그인할 때, 자세히 보기에서 새로고침)
  /// 공고가 하나도 없으면 STEP 4 는 샘플을 그대로 둡니다.
  Future<void> loadCrawledData() async {
    final b = backend;
    if (b == null) return;
    try {
      final postings = await b.loadJobPostings();
      if (postings.isNotEmpty) {
        // STEP 4 공고 목록(mockOpportunities 의 STEP 4 부분)을 서버 공고로 바꿉니다.
        // 같은 목록을 홈 추천·스크랩·전체 탭·프로그램 상세가 함께 보므로 한 곳만 바꾸면 돼요.
        mockOpportunities
          ..removeWhere((o) => o.step == 4)
          ..addAll(postings);
        _syncProgramOpportunities();
      }
      _jobPostingCount = postings.length;
    } catch (e) {
      debugPrint('[채용 공고 불러오기 실패] $e');
    }
    try {
      _criteria
        ..clear()
        ..addAll(await b.loadCompanyCriteria());
    } catch (e) {
      debugPrint('[관심기업 기준 불러오기 실패] $e');
    }
    await loadYouthPolicies(notify: false);
    notifyListeners();
  }

  // ───────────────────────── 온통청년 정책 (STEP 3 · 마감 임박 · 새 소식 알림)
  // tool/daily_sync.py 가 하루 한 번 Firestore YouthPolicies 에 올립니다. 서버에 아직 없으면
  // 앱에 넣어 둔 정책(lib/data/ontong_programs.dart, 만든 날 기준)을 그대로 씁니다.

  int _policyCount = 0;

  /// STEP 3 가 서버 정책(매일 갱신)인지. false 면 앱에 넣어 둔 정책
  bool get policiesFromServer => _policyCount > 0;

  Future<void> loadYouthPolicies({bool notify = true}) async {
    final b = backend;
    if (b == null) return;
    try {
      final lists = await b.loadYouthPolicies();
      if (lists.isEmpty) return;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      serverPolicies
        ..clear()
        ..addEntries(
          [
            ...lists.step3,
            ...lists.deadline,
            ...lists.fresh,
          ].map((p) => MapEntry(p.id, p)),
        );
      if (lists.step3.isNotEmpty) {
        // STEP 3 카드(mockOpportunities 의 STEP 3 부분)를 서버 정책으로. 홈 추천·스크랩·전체 탭이 같은 목록을 봐요
        mockOpportunities
          ..removeWhere((o) => o.step == 3)
          ..addAll([
            for (final p in lists.step3)
              if (!p.isClosedOn(today)) opportunityOfPolicy(p),
          ]);
      }
      // 정책 알림(마감 임박·새 소식)을 서버 것으로. 이미 읽은 알림은 읽음 상태를 유지해요
      final read = {
        for (final n in _notices)
          if (n.read) n.id,
      };
      final fromServer = [
        for (final p in lists.deadline) ?policyNotice(p, deadline: true),
        for (final p in lists.fresh) ?policyNotice(p, deadline: false),
      ];
      _notices
        ..removeWhere((n) => n.programId != null && n.step == null)
        ..insertAll(0, [
          for (final n in fromServer) read.contains(n.id) ? n.markRead() : n,
        ]);
      _policyCount = lists.step3.length;
    } catch (e) {
      debugPrint('[온통청년 정책 불러오기 실패] $e');
    }
    _syncProgramOpportunities(); // 위에서 STEP 3 목록을 바꿨으면 활동제공자 활동을 다시 넣어요
    if (notify) notifyListeners();
  }

  /// 테스트·시연용: 관심기업 기준을 직접 넣습니다.
  @visibleForTesting
  void setCompanyCriteria(List<PostingCriteria> list) {
    _criteria
      ..clear()
      ..addAll(list);
    notifyListeners();
  }

  /// 상태를 묻는 중에 새 요청을 넣으면 늦게 온 옛 답이 덮어쓰지 않게 하는 번호
  int _crawlGen = 0;

  Future<void> _refreshCrawlStatus() async {
    final gen = ++_crawlGen;
    final b = backend;
    final company = effectiveDiagnosis.targetCompanyName;
    if (b == null || company == null || targetCriteria != null) {
      _crawlStatus = null;
      return;
    }
    String? status;
    try {
      status = await b.crawlRequestStatus(
        criteriaKey(company, effectiveDiagnosis.targetJobName ?? ''),
      );
    } catch (_) {
      status = null;
    }
    if (gen == _crawlGen) _crawlStatus = status;
  }

  /// 내 관심기업 공고 기준이 없을 때 크롤러에게 요청합니다. 성공하면 null, 실패하면 화면에 띄울 문장.
  /// 요청은 팀이 크롤러를 돌릴 때(GitHub Actions '공고 수집' → requests) 처리돼요.
  Future<String?> requestTargetCriteria() async {
    final b = backend;
    final uid = _uid;
    final d = effectiveDiagnosis;
    final company = d.targetCompanyName;
    if (company == null) return '먼저 관심기업 이름을 정해 주세요.';
    if (b == null || uid == null) return '서버에 로그인해야 요청할 수 있어요.';
    _crawlGen++;
    try {
      await b.requestCrawl(
        uid,
        company: company,
        job: d.targetJobName ?? '',
        field: d.interestGroup,
      );
      _crawlStatus = 'pending';
      notifyListeners();
      return null;
    } catch (e) {
      debugPrint('[공고 기준 요청 실패] $e');
      // 이미 처리 대기 중인 요청이면 규칙상 다시 쓸 수 없어요.
      _crawlStatus = 'pending';
      notifyListeners();
      return '이미 요청했거나 지금은 요청할 수 없어요.';
    }
  }

  /// 로그인한 사람마다 새로 시작하는 값 (AI 판단, 튜토리얼, 끌리는 것 …)
  void _resetSession() {
    _diagnosis = DiagnosisProfile.empty;
    _aiReadiness = null;
    _aiPostingKey = null;
    _readinessAt = null;
    _readinessStale = false;
    _readinessFailed = false;
    _readinessError = null;
    _tutorialClosed = false;
    _tutorialSkipped.clear();
    _likes.clear();
    _recPicks = null;
    _recsStale = false;
    _recsFailed = false;
    _visibility.clear();
    _providerMode = false;
    _programApplicants.clear();
    _stageAskSnoozedAt = null;
    _aiReport = null;
    _aiReportSignature = null;
    _failedReportSignature = null;
  }

  /// 내 데이터 비우기 (서버 계정으로 들어갈 때 샘플 데이터 대신)
  void _clearMine() {
    _records.clear();
    _scraps.clear();
    _applications.clear();
    _applicants.clear();
    _publicProfiles.clear();
    _publicSignature = null;
    _essays.clear();
    _applyHome(HomeProgress.empty);
  }

  /// 서버 계정에서 나올 때 샘플 데이터로 되돌리기 (미리보기 버튼이 예전처럼 보이도록)
  void _restoreMocks() {
    _records
      ..clear()
      ..addAll(mockRecords);
    _scraps
      ..clear()
      ..addAll(mockScraps);
    _applications.clear();
    _applicants.clear();
    _publicProfiles.clear();
    _publicSignature = null;
    _essays.clear();
    _emailVerified = true;
    _missions
      ..clear()
      ..addAll(mockMissions);
    _missionDoneLog.clear();
    for (final ids in [
      ..._completedHomeActivityIds.values,
      ..._stoppedActivityIds.values,
    ]) {
      ids.clear();
    }
    _homeAddedOpportunityIds.clear();
    _homeDoneAt.clear();
    _teamPosts
      ..clear()
      ..addAll(mockTeamPosts);
    _programs.clear();
    _syncProgramOpportunities();
  }

  HomeProgress _homeSnapshot() => HomeProgress(
    completed: {
      for (final e in _completedHomeActivityIds.entries) e.key: {...e.value},
    },
    stopped: {
      for (final e in _stoppedActivityIds.entries) e.key: {...e.value},
    },
    added: {..._homeAddedOpportunityIds},
    missions: {
      for (final m in _missions)
        if (m.status != MissionStatus.todo)
          m.id: MissionProgress(status: m.status, due: m.due),
    },
    missionDoneLog: [..._missionDoneLog],
    doneAt: {..._homeDoneAt},
  );

  void _applyHome(HomeProgress h) {
    _homeDoneAt
      ..clear()
      ..addAll(h.doneAt);
    for (final step in const [2, 3, 4]) {
      _completedHomeActivityIds[step] = {...?h.completed[step]};
      _stoppedActivityIds[step] = {...?h.stopped[step]};
    }
    _homeAddedOpportunityIds
      ..clear()
      ..addAll(h.added);
    _missions
      ..clear()
      ..addAll([
        for (final m in mockMissions)
          switch (h.missions[m.id]) {
            final p? => m.copyWith(
              status: p.status,
              due: p.due,
              clearDue: p.due == null,
            ),
            null => m.copyWith(status: MissionStatus.todo, clearDue: true),
          },
      ]);
    _missionDoneLog
      ..clear()
      ..addAll(h.missionDoneLog);
  }

  /// 홈에서 최소 활동 수를 완료한 뒤 다음 STEP으로 이동합니다.
  ///
  /// 완료 수는 홈에서 각 STEP 활동의 done 상태로 집계합니다.
  /// 연속 클릭으로 여러 단계를 건너뛰지 않도록 현재 STEP을 확인합니다.
  bool advanceHomeStep({
    required int expectedStep,
    required int completedCount,
  }) {
    final currentStep = _user.currentStep;

    if (currentStep != expectedStep) return false;
    if (currentStep < 1 || currentStep >= 4) return false;

    final requiredCount = currentStep == 1 ? 3 : 1;

    if (completedCount < requiredCount) return false;

    _user = _user.copyWith(currentStep: currentStep + 1);
    _pushUser();

    notifyListeners();
    return true;
  }

  /// 개발용 미리보기 로그인 (샘플 사용자, 서버에 저장하지 않음). 실제 로그인은 [signIn]
  // ── 서버 없이 실행할 때(메모리 모드)의 이메일 계정
  // firebase_options.dart 가 없거나 Firebase 연결에 실패하면 backend 가 null 이에요.
  // 그때도 가입한 이메일·비밀번호가 맞아야 로그인되게, 이 실행 동안만 계정을 기억합니다. (앱을 끄면 사라짐)
  final Map<String, ({String password, AppUser user})> _localAccounts = {};
  String? _localEmail;
  int _localSeq = 0;

  static String _emailKey(String email) => email.trim().toLowerCase();

  /// 메모리 모드 회원가입. 성공하면 null, 실패하면 화면에 띄울 문장
  String? signUpLocal({
    required String email,
    required String password,
    required UserRole role,
    required AppUser Function(AppUser u) fill,
  }) {
    final key = _emailKey(email);
    if (_localAccounts.containsKey(key)) return '이미 가입된 이메일이에요.';
    if (password.length < 6) return '비밀번호는 6자 이상으로 정해 주세요.';
    _saveProfile();
    _saveLocalAccount();
    _resetSession(); // 진단·AI 결과는 계정마다 따로
    _user = fill(
      blankUser('local-${++_localSeq}', email: email.trim(), role: role),
    );
    _localAccounts[key] = (password: password, user: _user);
    _localEmail = key;
    _loadProfile();
    unawaited(_loadMyLlm());
    notifyListeners();
    return null;
  }

  /// 메모리 모드 로그인. 가입한 이메일이고 비밀번호가 맞아야 들어가요. 성공하면 null
  String? signInLocal(String email, String password) {
    final key = _emailKey(email);
    final account = _localAccounts[key];
    if (account == null) return '가입된 이메일이 아니에요. 회원가입을 먼저 해 주세요.';
    if (account.password != password) return '이메일 또는 비밀번호가 맞지 않아요.';
    _saveProfile();
    _saveLocalAccount();
    _resetSession(); // 진단·AI 결과는 계정마다 따로
    _user = account.user;
    _localEmail = key;
    _loadProfile();
    unawaited(_loadMyLlm());
    notifyListeners();
    return null;
  }

  /// 지금 들어와 있는 메모리 계정의 정보(진단 여부·이름 등)를 계정에 남겨 둬요. (다시 로그인할 때 이어서)
  void _saveLocalAccount() {
    final key = _localEmail;
    final account = key == null ? null : _localAccounts[key];
    if (key == null || account == null) return;
    _localAccounts[key] = (password: account.password, user: _user);
  }

  void loginAs(UserRole role, {bool diagnosed = true}) {
    _saveLocalAccount();
    _localEmail = null;
    _providerMode = false; // 활동제공자도 처음엔 일반 화면
    _user = _user.copyWith(
      role: role,
      diagnosed: diagnosed,
      name: role == UserRole.institution ? '서울청년센터' : mockUser.name,
    );
    _loadProfile();
    _seedProviderSamples(role == UserRole.institution);
    // 시연용: 진단을 마친 계정인데 저장된 진단이 없으면 샘플 진단 답을 넣어 둡니다.
    if (diagnosed && _diagnosis.isEmpty && role == UserRole.youth) {
      _diagnosis = mockDiagnosis;
      _saveProfile();
    }
    unawaited(_loadMyLlm());
    notifyListeners();
  }

  void logout() {
    _seedProviderSamples(false);
    _saveProfile();
    _saveLocalAccount();
    _localEmail = null;
    final b = backend;
    if (_uid != null && b != null) {
      unawaited(
        b.signOut().catchError((Object e) => debugPrint('[로그아웃 실패] $e')),
      );
      _uid = null;
      _restoreMocks();
    }
    _user = mockUser;
    if (userLlm != null) {
      // 내 AI 키는 이 계정 것이라 로그아웃하면 내려놓음 (기기에는 남아서 다시 로그인하면 이어서 씀)
      userLlm = null;
      _applyLlm();
    }
    _diagnosis = DiagnosisProfile.empty;
    _aiReadiness = null;
    _aiPostingKey = null;
    _readinessAt = null;
    _readinessStale = false;
    _readinessFailed = false;
    _tutorialClosed = false;
    _tutorialSkipped.clear();
    _likes.clear();
    _recPicks = null;
    _recsStale = false;
    _recsFailed = false;
    _visibility.clear();
    _providerMode = false;
    _programApplicants.clear();
    _aiReport = null;
    _aiReportSignature = null;
    _failedReportSignature = null;
    notifyListeners();
  }

  // ───────────────────────── 미션 (STEP 1, 미션 수정)
  final List<Mission> _missions = [...mockMissions];
  List<Mission> get missions => List.unmodifiable(_missions);

  void updateMission(String id, Mission Function(Mission m) change) {
    final i = _missions.indexWhere((m) => m.id == id);
    if (i < 0) return;
    final before = _missions[i];
    _missions[i] = change(before);
    // 리듬 회복 판단용: 미션을 완료한 시각을 남깁니다.
    if (before.status != MissionStatus.done &&
        _missions[i].status == MissionStatus.done) {
      _missionDoneLog.add((id: id, at: DateTime.now()));
    } else if (before.status == MissionStatus.done &&
        _missions[i].status != MissionStatus.done) {
      final j = _missionDoneLog.lastIndexWhere((e) => e.id == id);
      if (j >= 0) _missionDoneLog.removeAt(j);
    }
    if ((before.status == MissionStatus.done) != (_missions[i].status == MissionStatus.done)) {
      _pushPublicProfile(); // 완료한 미션이 바뀌면 공개 프로필도
    }
    _pushHome();
    notifyListeners();
  }

  void startMission(String id) => updateMission(
    id,
    (m) => m.status == MissionStatus.todo
        ? m.copyWith(status: MissionStatus.doing)
        : m,
  );

  /// 진행 중 미션 [fromId] 를 그만두고 [toId] 미션을 같은 마감일로 시작
  void swapMission(String fromId, String toId) {
    final from = _missions.firstWhere((m) => m.id == fromId);
    updateMission(
      fromId,
      (m) => m.copyWith(status: MissionStatus.todo, clearDue: true),
    );
    updateMission(
      toId,
      (m) => m.copyWith(status: MissionStatus.doing, due: from.due),
    );
  }

  // ───────────────────────── 활동 그만두기

  // STEP 2~4에서 사용자가 그만둔 활동을 기록합니다.
  // STEP 1은 기존 MissionStatus.todo로 복귀시킵니다.
  final Map<int, Set<String>> _stoppedActivityIds = {
    2: <String>{},
    3: <String>{},
    4: <String>{},
  };

  bool isActivityStopped({required int step, required String activityId}) {
    return _stoppedActivityIds[step]?.contains(activityId) ?? false;
  }

  void stopActivity({required int step, required String activityId}) {
    if (activityId.isEmpty) return;

    if (step == 1) {
      updateMission(activityId, (mission) {
        // 완료한 미션은 그만두기 처리하지 않습니다.
        if (mission.status == MissionStatus.done) {
          return mission;
        }

        return mission.copyWith(status: MissionStatus.todo, clearDue: true);
      });
      return;
    }

    final stoppedIds = _stoppedActivityIds[step];

    if (stoppedIds == null) return;

    // STEP 2~4도 완료한 활동은 그만두기 처리하지 않습니다.
    if (isHomeActivityDone(step: step, activityId: activityId)) {
      return;
    }

    if (stoppedIds.add(activityId)) {
      _pushHome();
      if (step >= 3) _syncProgramApplicant(activityId);
      notifyListeners();
    }
  }

  /// 향후 프로젝트 재참여 또는 STEP 3·4의 + 버튼에서 사용합니다.
  /// 이 메서드는 중단 상태만 해제합니다.
  /// 신청 승인이나 홈 활동 추가 처리는 해당 기능에서 별도로 수행합니다.
  void clearActivityStopped({required int step, required String activityId}) {
    final changed = _stoppedActivityIds[step]?.remove(activityId) ?? false;

    if (changed) {
      _pushHome();
      notifyListeners();
    }
  }

  // ───────────────────────── 활동 기록
  final List<ActivityRecord> _records = [...mockRecords];
  List<ActivityRecord> get records => List.unmodifiable(_records);

  void saveRecord(ActivityRecord r) {
    final old = recordById(r.id);
    _records.removeWhere((x) => x.id == r.id);
    _records.insert(0, r);
    _push((b, uid) => b.saveRecord(uid, r));
    _pushPublicProfile();
    // 새 기록이거나 준비도에 쓰는 내용(제목·날짜·행동·결과·첨부)이 바뀌었으면 다음에 홈을 열 때 다시 판단
    if (old == null || _recordEvidence(old) != _recordEvidence(r)) {
      _markReadinessStale();
      _saveProfile();
    }
    notifyListeners();
  }

  void removeRecord(String id) {
    final had = _records.any((x) => x.id == id);
    _records.removeWhere((x) => x.id == id);
    _push((b, uid) => b.deleteRecord(uid, id));
    _pushPublicProfile();
    if (had) {
      _markReadinessStale();
      _saveProfile();
    }
    notifyListeners();
  }

  static String _recordEvidence(ActivityRecord r) =>
      '${r.date}|${r.title}|${r.star.a}|${r.star.r}|${r.attachments.length}';

  ActivityRecord? recordById(String id) {
    for (final r in _records) {
      if (r.id == id) return r;
    }
    return null;
  }

  // ───────────────────────── 저장한 자기소개서 (서버: Users/{uid}/Essays)
  // 미리보기(메모리) 모드에서는 앱을 끄면 사라져요.
  final List<SavedEssay> _essays = [];

  /// 최근에 저장(또는 고친) 순
  List<SavedEssay> get essays => [..._essays]
    ..sort(
      (a, b) =>
          (b.updatedAt ?? b.createdAt).compareTo(a.updatedAt ?? a.createdAt),
    );

  SavedEssay? essayById(String id) {
    for (final e in _essays) {
      if (e.id == id) return e;
    }
    return null;
  }

  /// 새로 저장하거나(같은 id 면) 고친 내용으로 바꿉니다.
  void saveEssay(SavedEssay e) {
    final i = _essays.indexWhere((x) => x.id == e.id);
    if (i >= 0) {
      _essays[i] = e;
    } else {
      _essays.add(e);
    }
    _push((b, uid) => b.saveEssay(uid, e));
    _pushPublicProfile();
    notifyListeners();
  }

  void deleteEssay(String id) {
    _essays.removeWhere((e) => e.id == id);
    _push((b, uid) => b.deleteEssay(uid, id));
    if (_visibility.remove(PortfolioItem.essayKey(id)) != null) _saveProfile();
    _pushPublicProfile();
    notifyListeners();
  }

  // ───────────────────────── 포트폴리오 (활동 기록 화면) · 공개 설정
  // 포트폴리오 탭 = 완료한 활동 카드 (+ 그 활동을 끝내고 쓴 기록) + 활동 없이 쓴 기록 카드
  // 카드마다 눈 표시로 다른 사람(팀원·활동제공자)에게 보일지 정해요. 공개한 것만 공개 프로필(PublicProfiles)에 올라가요.
  //  - 목록 카드의 눈: 활동 자체를 숨겨요 (활동 + 그 포트폴리오)
  //  - 상세 화면의 눈: 포트폴리오 내용(기록)만 숨겨요 (활동 이름은 보여요)

  /// 카드 공개 여부 (키 → 공개). 없으면 기본값: 포트폴리오는 공개, 자기소개서는 비공개
  final Map<String, bool> _visibility = {};

  bool isPublic(String key) => _visibility[key] ?? !key.startsWith('essay:');

  void setPublic(String key, bool public) {
    _visibility[key] = public;
    _saveProfile();
    _pushPublicProfile();
    notifyListeners();
  }

  /// 기록이 어느 완료 활동에 속하는지: activityId 가 같거나, (예전 기록) 같은 STEP 에 제목이 같으면
  static bool _recordOf(ActivityRecord r, DoneMission a) {
    if (r.activityId != null) return a.id.isNotEmpty && r.activityId == a.id;
    return r.step == a.step && r.title.trim() == a.title.trim();
  }

  /// [memberId] 의 포트폴리오 카드 (최근 것 먼저). 다른 사람이면 공개한 것만 (공개 프로필에 올라온 것)
  List<PortfolioItem> portfolioOf(String memberId) {
    final acts = [...doneMissionsOf(memberId)]..sort((a, b) => b.doneAt.compareTo(a.doneAt));
    final recs = recordsOf(memberId);
    final used = <String>{};
    final items = <PortfolioItem>[];
    for (final a in acts) {
      final linked = [
        for (final r in recs)
          if (!used.contains(r.id) && _recordOf(r, a)) r,
      ]..sort((x, y) => recordDate(y.date).compareTo(recordDate(x.date)));
      used.addAll(linked.map((r) => r.id));
      items.add(PortfolioItem(
        key: PortfolioItem.activityKey(a.step, a.id.isEmpty ? a.title : a.id),
        title: a.title,
        step: a.step,
        date: a.doneAt,
        activity: a,
        records: linked,
      ));
    }
    for (final r in recs) {
      if (used.contains(r.id)) continue;
      items.add(PortfolioItem(
        key: PortfolioItem.recordKey(r.id),
        title: r.title,
        step: r.step,
        date: recordDate(r.date),
        records: [r],
      ));
    }
    items.sort((a, b) => b.date.compareTo(a.date));
    return items;
  }

  /// 포트폴리오 카드 하나 다시 찾기 (상세 화면에서 바뀐 내용을 바로 보이게)
  PortfolioItem? portfolioItem(String memberId, String key) {
    for (final it in portfolioOf(memberId)) {
      if (it.key == key) return it;
    }
    return null;
  }

  /// [memberId] 의 자기소개서. 다른 사람이면 공개한 것만
  List<SavedEssay> essaysOf(String memberId) {
    if (memberId == _user.id) return essays;
    return _publicProfiles[memberId]?.publicEssays ?? const [];
  }

  /// 포트폴리오 카드 지우기 (오른쪽으로 밀기 · 휴지통)
  /// - 활동 카드: 활동 완료를 풀고 '그만둔 활동'으로 돌려서 홈에도 다시 안 나오게 + 그 활동의 기록도 같이 지움
  ///   (STEP 1 미션은 처음 상태로 돌아가요)
  /// - 기록만 있는 카드: 기록을 지움
  void deletePortfolioItem(PortfolioItem item) {
    final a = item.activity;
    if (a != null && a.id.isNotEmpty) {
      if (a.step == 1) {
        updateMission(a.id, (m) => m.copyWith(status: MissionStatus.todo, clearDue: true));
      } else {
        if (isHomeActivityDone(step: a.step, activityId: a.id)) {
          toggleHomeActivityDone(step: a.step, activityId: a.id);
        }
        stopActivity(step: a.step, activityId: a.id);
      }
    }
    for (final r in item.records) {
      removeRecord(r.id);
    }
    _visibility.remove(item.key);
    _visibility.remove(PortfolioItem.contentKey(item.key));
    _saveProfile();
    _pushPublicProfile();
    notifyListeners();
  }

  // ───────────────────────── 스크랩 · 지원 현황
  // 스크랩과 지원 내역을 한 목록(_scraps)으로 관리합니다.
  // 지원한 공고는 스크랩을 지워도 지원현황에 남아야 해서, 목록에서 빼지 않고 bookmarked 만 false 로 바꿉니다.
  final List<Scrap> _scraps = [...mockScraps];

  /// 스크랩 탭에 보이는 항목 (북마크한 것만)
  List<Scrap> get scraps =>
      List.unmodifiable(_scraps.where((s) => s.bookmarked));

  /// 지원한 공고만 (취업 지원현황 화면). 최근 지원 순
  List<Scrap> get appliedScraps {
    final v = _scraps.where((s) => s.applied).toList();
    v.sort(
      (a, b) =>
          (b.appliedAt ?? b.scrappedAt).compareTo(a.appliedAt ?? a.scrappedAt),
    );
    return v;
  }

  /// 스크랩 하나를 서버와 맞춥니다. 목록에 있으면 저장, 없으면 삭제
  void _pushScrap(String opportunityId) {
    final i = _scraps.indexWhere((s) => s.opportunityId == opportunityId);
    if (i < 0) {
      _push((b, uid) => b.deleteScrap(uid, opportunityId));
    } else {
      final s = _scraps[i];
      _push((b, uid) => b.saveScrap(uid, s));
    }
  }

  bool isScrapped(String opportunityId) =>
      _scraps.any((s) => s.opportunityId == opportunityId && s.bookmarked);

  /// 지원한 공고인지 (스크랩을 지웠어도 지원현황에 있으면 true)
  bool isApplied(String opportunityId) =>
      _scraps.any((s) => s.opportunityId == opportunityId && s.applied);

  /// 북마크 켜기/끄기. 지원한 공고는 스크랩만 지우고 지원현황에는 남깁니다.
  void toggleScrap(String opportunityId) {
    final i = _scraps.indexWhere((s) => s.opportunityId == opportunityId);
    if (i < 0) {
      _scraps.insert(
        0,
        Scrap(opportunityId: opportunityId, scrappedAt: DateTime.now()),
      );
    } else if (!_scraps[i].bookmarked) {
      _scraps[i] = _scraps[i].copyWith(bookmarked: true);
    } else if (_scraps[i].applied) {
      _scraps[i] = _scraps[i].copyWith(bookmarked: false);
    } else {
      _scraps.removeAt(i);
    }
    _pushScrap(opportunityId);
    _syncProgramApplicant(opportunityId); // 활동제공자 현황분석의 '스크랩'
    notifyListeners();
  }

  /// 지원 여부 변경. 지원하면 '지원 완료' 단계부터 시작
  void setApplied(String opportunityId, bool applied) {
    final i = _scraps.indexWhere((s) => s.opportunityId == opportunityId);
    if (i < 0) {
      // 스크랩하지 않은 공고도 상세 화면에서 '지원했어요'를 누를 수 있어요 (스크랩 탭에는 안 보이고 지원현황에만)
      if (!applied) return;
      final now = DateTime.now();
      _scraps.insert(
        0,
        Scrap(
          opportunityId: opportunityId,
          scrappedAt: now,
          bookmarked: false,
          applied: true,
          appliedAt: now,
          stage: ApplyStage.applied,
        ),
      );
      _pushScrap(opportunityId);
      _syncProgramApplicant(opportunityId);
      notifyListeners();
      return;
    }
    final s = _scraps[i];
    if (!applied && !s.bookmarked) {
      // 스크랩을 지운 뒤 지원까지 취소하면 남길 이유가 없음
      _scraps.removeAt(i);
    } else {
      _scraps[i] = applied
          ? s.copyWith(
              applied: true,
              appliedAt: s.appliedAt ?? DateTime.now(),
              stage: s.stage ?? ApplyStage.applied,
            )
          : s.copyWith(applied: false, clearApply: true);
    }
    _pushScrap(opportunityId);
    _syncProgramApplicant(opportunityId);
    notifyListeners();
  }

  /// 이 공고에 제출한 자기소개서 id (없으면 null)
  String? submittedEssayId(String opportunityId) {
    for (final s in _scraps) {
      if (s.opportunityId == opportunityId) return s.essayId;
    }
    return null;
  }

  /// 제출한 자기소개서 고르기 · 바꾸기 (지원한 공고만). null 이면 '자기소개서 없이 지원'
  void setSubmittedEssay(String opportunityId, String? essayId) {
    final i = _scraps.indexWhere((s) => s.opportunityId == opportunityId);
    if (i < 0) return;
    _scraps[i] = essayId == null ? _scraps[i].copyWith(clearEssay: true) : _scraps[i].copyWith(essayId: essayId);
    _pushScrap(opportunityId);
    _syncProgramApplicant(opportunityId);
    notifyListeners();
  }

  /// STEP 4 공고 '활동 완료' = 지원 완료: 완료 체크 + 취업 지원현황에 추가 + 제출한 자기소개서
  void completeJobApplication(String opportunityId, {String? essayId}) {
    if (!isHomeActivityDone(step: 4, activityId: opportunityId)) {
      toggleHomeActivityDone(step: 4, activityId: opportunityId);
    }
    if (!isApplied(opportunityId)) setApplied(opportunityId, true);
    setSubmittedEssay(opportunityId, essayId);
    _markReadinessStale();
    _saveProfile();
  }

  /// 취업 지원 현황 요약 (AI 재료): '네이버 · 백엔드 신입 · 서류 심사 · 자소서 제출'
  List<String> get applicationSummary => [
        for (final s in appliedScraps)
          if (findOpportunity(s.opportunityId) case final o?)
            '${o.org} · ${o.title} · ${(s.stage ?? ApplyStage.applied).label}${s.essayId != null ? ' · 자소서 제출' : ''}',
      ].take(10).toList();

  /// 지원현황: 진행 단계 변경 (서류 심사 → 면접 → 합격/불합격)
  void setApplyStage(String opportunityId, ApplyStage stage) {
    final i = _scraps.indexWhere((s) => s.opportunityId == opportunityId);
    if (i < 0) return;
    _scraps[i] = _scraps[i].copyWith(
      applied: true,
      appliedAt: _scraps[i].appliedAt ?? DateTime.now(),
      stage: stage,
    );
    _pushScrap(opportunityId);
    _syncProgramApplicant(opportunityId);
    _markReadinessStale(); // 지원 단계(서류·면접·합격)도 준비도·추천 AI 재료예요
    _saveProfile();
    notifyListeners();
  }

  void setApplyMemo(String opportunityId, String memo) {
    final i = _scraps.indexWhere((s) => s.opportunityId == opportunityId);
    if (i < 0) return;
    _scraps[i] = _scraps[i].copyWith(memo: memo);
    _pushScrap(opportunityId);
    notifyListeners();
  }

  // ───────────────────────── 팀 모집 글 · 팀 신청 (STEP 2)
  final List<TeamPost> _teamPosts = [...mockTeamPosts];
  List<TeamPost> get teamPosts => List.unmodifiable(_teamPosts);

  TeamPost? teamPostById(String id) {
    for (final p in _teamPosts) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// 팀원 정보. 내 id 면 현재 사용자 정보, 샘플 팀원이면 샘플, 그 밖에는 서버 공개 프로필(PublicProfiles)
  TeamMember? memberById(String id) {
    if (id == _user.id) return _myPublicProfile().toMember();
    return findMember(id) ?? _publicProfiles[id]?.toMember();
  }

  /// 팀원의 완료한 미션 (내 id 면 내 데이터)
  List<DoneMission> doneMissionsOf(String memberId) {
    if (memberId == _user.id) return _myDoneMissions();
    final m = findMember(memberId);
    if (m != null) return mockDoneMissionsOf(m);
    return _publicProfiles[memberId]?.doneMissions ?? const [];
  }

  /// 팀원의 활동 기록 (내 id 면 내 기록). 다른 실제 사용자는 나에게 팀 신청하며 함께 보낸 기록만 보여요.
  List<ActivityRecord> recordsOf(String memberId) {
    if (memberId == _user.id) return records;
    final m = findMember(memberId);
    if (m != null) return mockRecordsOf(m);
    // 공개로 둔 기록 + 나에게 팀 신청하며 함께 보낸 기록 (같은 기록은 한 번만)
    final seen = <String>{};
    return [
      for (final r in _publicProfiles[memberId]?.publicRecords ?? const <ActivityRecord>[])
        if (seen.add(r.id)) r,
      for (final list in _applicants.values)
        for (final a in list)
          if (a.applicantId == memberId)
            for (final r in a.sharedRecords)
              if (seen.add(r.id)) r,
    ];
  }

  /// 내 활동에서 완료 체크를 풀기 (잘못 체크했을 때) → 홈 '나의 활동'에 다시 진행 중으로 보여요
  void undoDone(DoneMission d) {
    if (d.step == 1) {
      updateMission(d.id, (m) => m.status == MissionStatus.done ? m.copyWith(status: MissionStatus.doing) : m);
    } else if (isHomeActivityDone(step: d.step, activityId: d.id)) {
      toggleHomeActivityDone(step: d.step, activityId: d.id);
    }
  }

  /// STEP 1 완료 미션 + 홈에서 완료 체크한 STEP 2~4 활동
  List<DoneMission> _myDoneMissions() {
    DateTime missionDoneAt(Mission m) {
      final j = _missionDoneLog.lastIndexWhere((e) => e.id == m.id);
      return j >= 0 ? _missionDoneLog[j].at : (m.due ?? DateTime.now());
    }

    return [
      for (final m in _missions.where((m) => m.status == MissionStatus.done))
        DoneMission(
          id: m.id,
          step: 1,
          title: m.title,
          category: m.category,
          minutes: m.minutes,
          doneAt: missionDoneAt(m),
        ),
      for (final id in _completedHomeActivityIds[2] ?? const <String>{})
        if (_teamPosts.where((p) => p.id == id).firstOrNull case final p?)
          DoneMission(
            id: id,
            step: 2,
            title: p.title,
            category: p.category,
            minutes: 0,
            doneAt: _homeDoneAt['2:$id'] ?? DateTime.now(),
          ),
      for (final step in const [3, 4])
        for (final id in _completedHomeActivityIds[step] ?? const <String>{})
          if (findOpportunity(id) case final o?)
            DoneMission(
              id: id,
              step: step,
              title: o.title,
              category: kindLabel[o.kind] ?? '',
              minutes: 0,
              doneAt: _homeDoneAt['$step:$id'] ?? DateTime.now(),
            ),
    ];
  }

  // ── 공개 프로필 (PublicProfiles/{uid}) — 다른 사람의 팀원 프로필 화면에 보이는 내 정보
  final Map<String, PublicProfile> _publicProfiles = {};
  String? _publicSignature;

  PublicProfile _myPublicProfile() {
    final allDone = _myDoneMissions();
    // 눈 표시로 숨긴 활동 · 기록 · 자기소개서는 빼고 올려요
    final items = portfolioOf(_user.id);
    final hiddenActs = {
      for (final it in items)
        if (it.activity != null && !isPublic(it.key)) '${it.activity!.step}:${it.activity!.id}',
    };
    final done = [
      for (final d in allDone)
        if (!hiddenActs.contains('${d.step}:${d.id}')) d,
    ];
    final publicRecords = [
      for (final it in items)
        if (isPublic(it.key) && isPublic(PortfolioItem.contentKey(it.key))) ...it.records,
    ].take(40).toList();
    return PublicProfile(
      id: _user.id,
      name: _user.name,
      intro: _user.intro,
      interests: _user.interests,
      step: _user.currentStep,
      missionsDone: allDone.length,
      records: _records.length,
      doneMissions: done.length > 20 ? done.sublist(done.length - 20) : done,
      publicRecords: publicRecords,
      publicEssays: [
        for (final e in _essays)
          if (isPublic(PortfolioItem.essayKey(e.id))) e,
      ],
    );
  }

  /// 내 공개 정보가 바뀌었을 때만 서버에 씁니다. (Firestore 쓰기 아끼기)
  void _pushPublicProfile() {
    if (_uid == null || isInstitution) return;
    final p = _myPublicProfile();
    final sig = jsonEncode(
      publicProfileToJson(p)
        ..remove('doneMissions')
        // 완료 날짜는 매번 조금씩 달라질 수 있어서 서명에서는 빼요
        ..['m'] = [for (final m in p.doneMissions) '${m.step}:${m.id}:${m.title}'],
    );
    if (sig == _publicSignature) return;
    _publicSignature = sig;
    _push((b, _) => b.savePublicProfile(p));
  }

  /// 화면에 보이는 사람들 중 샘플이 아닌 실제 사용자의 공개 프로필을 받아 둡니다.
  Future<void> _loadPublicProfiles() async {
    final b = backend;
    if (b == null || _uid == null) return;
    final ids =
        <String>{
          for (final p in _teamPosts) ...[p.leaderId, ...p.memberIds],
          for (final list in _applicants.values)
            for (final a in list) a.applicantId,
        }..removeWhere(
          (id) =>
              id.isEmpty ||
              id == _user.id ||
              findMember(id) != null ||
              _publicProfiles.containsKey(id),
        );
    if (ids.isEmpty) return;
    try {
      for (final p in await b.loadPublicProfiles(ids.toList())) {
        _publicProfiles[p.id] = p;
      }
    } catch (e) {
      debugPrint('[공개 프로필 불러오기 실패] $e');
    }
  }

  /// 지정한 사람들의 공개 프로필을 받아 둬요 (활동제공자가 지원자 프로필을 볼 때)
  Future<void> loadPublicProfilesFor(Iterable<String> uids) async {
    final b = backend;
    if (b == null || _uid == null) return;
    final ids = {
      for (final id in uids)
        if (id.isNotEmpty && id != _user.id && findMember(id) == null && !_publicProfiles.containsKey(id)) id,
    };
    if (ids.isEmpty) return;
    try {
      for (final p in await b.loadPublicProfiles(ids.toList())) {
        _publicProfiles[p.id] = p;
      }
    } catch (e) {
      debugPrint('[공개 프로필 불러오기 실패] $e');
    }
  }

  /// 내가 쓴 모집 글인지
  bool isMyPost(TeamPost p) => p.leaderId == _user.id;

  /// 모집 글 등록 (서버에 로그인했으면 TeamPosts 컬렉션에도 저장)
  void addTeamPost(TeamPost p) {
    _teamPosts.insert(0, p);
    _push((b, _) => b.addTeamPost(p));
    notifyListeners();
  }

  /// 모집 글 수정
  void updateTeamPost(TeamPost updated) {
    final i = _teamPosts.indexWhere((p) => p.id == updated.id);
    if (i < 0) return;
    _teamPosts[i] = updated;
    _push((b, _) => b.updateTeamPost(updated)); // 작성 시각은 그대로
    notifyListeners();
  }

  /// 모집 마감 / 재오픈 상태 변경
  void setTeamPostClosed(String postId, bool closed) {
    final i = _teamPosts.indexWhere((p) => p.id == postId);
    if (i < 0) return;
    final next = _teamPosts[i].copyWith(isClosed: closed);
    _teamPosts[i] = next;
    _pushPostStatus(next);
    notifyListeners();
  }

  /// 모집 상태(status · isClosed)만 서버에 저장
  void _pushPostStatus(TeamPost p) =>
      _push((b, _) => b.setTeamPostStatus(p.id, status: p.recruitStatus, isClosed: p.isClosed));

  final List<TeamApplication> _applications = [];
  List<TeamApplication> get applications => List.unmodifiable(_applications);

  TeamApplication? applicationFor(String postId) {
    for (final a in _applications) {
      if (a.postId == postId) return a;
    }
    return null;
  }

  /// 팀 신청. 서버에는 내 신청 목록(Users/{uid}/TeamApplications)과,
  /// 팀장이 볼 수 있게 글 아래(TeamPosts/{postId}/Applications/{uid})에 함께 저장합니다.
  /// 이미 수락·거절된 신청을 고치면 상태는 그대로 두고 내 목록만 고쳐요. (팀장 결정은 바꿀 수 없음)
  void applyTeam(TeamApplication a) {
    if (teamPostById(a.postId)?.isFull ?? false) return; // 모집이 끝난 팀은 신청·수정 불가
    final prevStatus =
        applicationFor(a.postId)?.status ?? ApplicationStatus.pending;
    final decided = prevStatus != ApplicationStatus.pending;
    final next = decided ? a.withStatus(prevStatus) : a;
    _applications.removeWhere((x) => x.postId == a.postId);
    _applications.add(next);
    _push((b, uid) => b.saveTeamApplication(uid, next));
    if (!decided) {
      final shared = {...next.sharedRecordIds};
      final applicant = TeamApplicant(
        applicantId: _user.id,
        applicantName: _user.name,
        application: next,
        sharedRecords: [
          for (final r in _records)
            if (shared.contains(r.id)) r,
        ],
      );
      _push((b, _) => b.sendApplication(applicant));
    }
    notifyListeners();
  }

  void cancelTeamApplication(String postId) {
    if (teamPostById(postId)?.isFull ?? false) return; // 모집이 끝난 팀은 취소 불가
    _applications.removeWhere((x) => x.postId == postId);
    _push((b, uid) => b.deleteTeamApplication(uid, postId));
    _push((b, uid) => b.withdrawApplication(postId, uid));
    notifyListeners();
  }

  // ── 팀장: 내 글에 들어온 신청 (TeamPosts/{postId}/Applications)
  final Map<String, List<TeamApplicant>> _applicants = {};
  final Set<String> _applicantsLoading = {};

  /// 내 글에 들어온 신청 (불러오기 전이면 빈 목록)
  List<TeamApplicant> applicantsOf(String postId) =>
      List.unmodifiable(_applicants[postId] ?? const []);
  bool applicantsLoading(String postId) => _applicantsLoading.contains(postId);

  /// 아직 수락·거절하지 않은 신청 수 (STEP 2 '내가 쓴 글' 카드 배지)
  int pendingApplicantCount(String postId) => (_applicants[postId] ?? const [])
      .where((a) => a.status == ApplicationStatus.pending)
      .length;

  /// 내 글의 신청을 서버에서 다시 받기. 서버에 로그인하지 않았으면 아무것도 안 해요.
  Future<void> loadApplicants(String postId) async {
    final b = backend;
    final post = teamPostById(postId);
    if (b == null ||
        _uid == null ||
        post == null ||
        !isMyPost(post) ||
        _applicantsLoading.contains(postId)) {
      return;
    }
    _applicantsLoading.add(postId);
    notifyListeners();
    try {
      _applicants[postId] = await b.loadApplicants(postId);
      await _loadPublicProfiles();
    } catch (e) {
      debugPrint('[팀 신청 불러오기 실패] $e');
    } finally {
      _applicantsLoading.remove(postId);
      notifyListeners();
    }
  }

  /// 팀장이 수락(accept: true)·거절. 수락하면 팀원 목록과 인원에 바로 반영돼요.
  /// 모집 인원이 다 찼으면 수락하지 않고 메시지를 돌려줍니다.
  String? decideApplicant(
    String postId,
    String applicantId, {
    required bool accept,
  }) {
    final list = _applicants[postId];
    final i = list?.indexWhere((a) => a.applicantId == applicantId) ?? -1;
    final post = teamPostById(postId);
    if (list == null || i < 0 || post == null) return '신청을 찾을 수 없어요.';
    final previous = list[i].status;
    final status = accept
        ? ApplicationStatus.accepted
        : ApplicationStatus.rejected;
    if (previous == status) return null;
    if (accept && post.isFull) return '모집 인원이 다 찼어요.';
    list[i] = list[i].withStatus(status, at: DateTime.now());

    // 글의 팀원·인원도 화면에서 바로 바꿔 둡니다 (서버는 decideApplicant 가 함께 바꿈)
    final members = [...post.memberIds];
    var current = post.current;
    if (accept && !members.contains(applicantId)) {
      members.add(applicantId);
      current++;
    } else if (!accept && previous == ApplicationStatus.accepted) {
      members.remove(applicantId);
      current--;
    }
    final next = post.copyWith(memberIds: members, current: current);
    final pi = _teamPosts.indexWhere((p) => p.id == postId);
    if (pi >= 0) _teamPosts[pi] = next;

    _push(
      (b, _) =>
          b.decideApplicant(postId, applicantId, status, previous: previous),
    );
    // 수락으로 인원이 다 찼거나(모집 완료), 빼서 다시 자리가 났으면(모집 중) 모집 상태도 저장
    if (next.recruitStatus != post.recruitStatus) _pushPostStatus(next);
    notifyListeners();
    return null;
  }

  /// 로그인 직후·새로고침: 내가 보낸 신청의 결과, 내 글에 들어온 신청, 화면에 보일 사람들의 공개 프로필
  /// 팀장이 수락·거절해서 결과가 바뀌었으면 알림을 하나 넣고, 내 신청 목록(Users/{uid}/TeamApplications)에도 결과를 남겨요.
  /// [notifyChanges] 가 true(새로고침)면 내 글에 새로 들어온 신청도 알림으로 알려 줘요.
  Future<void> _loadTeamSide({bool notifyChanges = false}) async {
    final b = backend;
    final uid = _uid;
    if (b == null || uid == null) return;
    try {
      final statuses = await b.loadApplicationStatuses(uid, [
        for (final a in _applications) a.postId,
      ]);
      for (final (i, a) in _applications.indexed.toList()) {
        final s = statuses[a.postId];
        if (s == null || s == a.status) continue;
        final updated = a.withStatus(s);
        _applications[i] = updated;
        _push((bk, id) => bk.saveTeamApplication(id, updated));
        if (s != ApplicationStatus.pending) {
          final title = teamPostById(a.postId)?.title ?? '팀 프로젝트';
          _addTeamNotice(
            'team-${a.postId}-${s.name}',
            s == ApplicationStatus.accepted ? '「$title」 팀 신청이 수락됐어요' : '「$title」 팀 신청이 아쉽게 마감됐어요',
            s == ApplicationStatus.accepted ? '참여 확정 · 홈 나의 활동에 추가됐어요' : '다른 모집 글에도 신청해 보세요',
          );
        }
      }
    } catch (e) {
      debugPrint('[팀 신청 결과 불러오기 실패] $e');
    }
    final before = {
      for (final e in _applicants.entries) e.key: {for (final a in e.value) a.applicantId},
    };
    _applicants.clear();
    for (final p in _teamPosts.where((p) => p.leaderId == uid)) {
      try {
        final list = await b.loadApplicants(p.id);
        _applicants[p.id] = list;
        final old = before[p.id];
        if (notifyChanges && old != null) {
          final fresh = list.where((a) => a.status == ApplicationStatus.pending && !old.contains(a.applicantId)).length;
          if (fresh > 0) {
            _addTeamNotice('team-new-${p.id}-${list.length}', '「${p.title}」에 새 팀 신청이 $fresh건 왔어요', '내 모집 글에서 수락·거절할 수 있어요');
          }
        }
      } catch (e) {
        debugPrint('[팀 신청 불러오기 실패] $e');
      }
    }
    await _loadPublicProfiles();
  }

  /// STEP 2 팀 알림 (알림을 누르면 STEP 2 로 가요)
  void _addTeamNotice(String id, String title, String meta) {
    if (_notices.any((n) => n.id == id)) return;
    _notices.insert(0, Notice(id: id, group: 'new', category: '팀 프로젝트', title: title, meta: meta, step: 2));
  }

  // ───────────────────────── 기관 프로그램 등록
  final List<Program> _programs = [];
  List<Program> get programs => List.unmodifiable(_programs);

  void addProgram(Program p) {
    _programs.insert(0, p);
    _push((b, uid) => b.addProgram(uid, p));
    _syncProgramOpportunities();
    notifyListeners();
  }

  // ───────────────────────── 활동제공자: 내가 등록한 활동 · 지원자
  /// 내가 등록한 활동 (활동제공자 화면)
  List<Program> get myPrograms => [
        for (final p in _programs)
          if (p.ownerUid == _user.id) p,
      ];

  bool isProviderActivity(String id) => _programs.any((p) => p.id == id);

  /// 활동 수정 (내가 등록한 것만). STEP 은 못 바꿔요 (STEP 4 는 공고 칸이 달라서)
  void updateProgram(Program p) {
    final i = _programs.indexWhere((x) => x.id == p.id);
    if (i < 0 || _programs[i].ownerUid != _user.id) return;
    _programs[i] = p;
    if (!p.id.startsWith(sampleProgramPrefix)) _push((b, _) => b.updateProgram(p));
    _syncProgramOpportunities();
    notifyListeners();
  }

  /// 미리보기 '활동제공자 → 홈': 시연용 활동 2개 + 참가자를 넣어요 (서버에는 안 올라가요). [on] 이 false 면 빼요.
  void _seedProviderSamples(bool on) {
    _programs.removeWhere((p) => p.id.startsWith(sampleProgramPrefix));
    _programApplicants.removeWhere((id, _) => id.startsWith(sampleProgramPrefix));
    if (on && _uid == null) {
      final samples = sampleProviderPrograms(ownerUid: _user.id, org: _user.name);
      _programs.insertAll(0, samples);
      for (final p in samples) {
        _programApplicants[p.id] = sampleProgramApplicants(p);
      }
    }
    _syncProgramOpportunities();
  }

  /// 활동제공자 활동을 STEP 3·4 목록(mockOpportunities)에 넣어 둔 id
  final Set<String> _programOppIds = {};

  /// 활동제공자가 등록한 활동도 STEP 3·4 목록·홈 추천·스크랩에 보이게 (검수 없이 바로)
  void _syncProgramOpportunities() {
    final old = {..._programOppIds, for (final p in _programs) p.id};
    mockOpportunities.removeWhere((o) => old.contains(o.id));
    _programOppIds.clear();
    final today = DateTime.now();
    for (final p in _programs) {
      if (p.step != 3 && p.step != 4) continue;
      mockOpportunities.add(opportunityOfProgram(p, today: today));
      _programOppIds.add(p.id);
    }
  }

  final Map<String, List<ProgramApplicant>> _programApplicants = {};
  final Set<String> _applicantsLoadingIds = {};

  /// 내 활동에 앱에서 지원·참여한 사람 (불러온 것)
  List<ProgramApplicant> programApplicantsOf(String programId) => _programApplicants[programId] ?? const [];
  bool programApplicantsLoading(String programId) => _applicantsLoadingIds.contains(programId);

  /// 지원자 목록과 그 사람들의 공개 프로필을 받아 와요. 서버 없이 실행하면 아무것도 안 해요.
  Future<void> loadProgramApplicants(String programId) async {
    final b = backend;
    if (b == null || _uid == null || _applicantsLoadingIds.contains(programId)) return;
    _applicantsLoadingIds.add(programId);
    notifyListeners();
    try {
      final list = await b.loadProgramApplicants(programId);
      list.sort((a, c) => (c.updatedAt ?? DateTime(2000)).compareTo(a.updatedAt ?? DateTime(2000)));
      _programApplicants[programId] = list;
      await loadPublicProfilesFor([for (final a in list) a.uid]);
    } catch (e) {
      debugPrint('[지원자 불러오기 실패] $e');
    } finally {
      _applicantsLoadingIds.remove(programId);
      notifyListeners();
    }
  }

  /// 활동제공자 활동이면 내 지원·참여 상태를 그 활동의 지원자 목록에 남겨요 (활동제공자가 볼 수 있게)
  /// 활동 추가 → 지원 → 완료 순으로 바뀌고, 그만두거나 빼면 지워요.
  void _syncProgramApplicant(String id) {
    final uid = _uid;
    if (uid == null || backend == null || !isProviderActivity(id)) return;
    final step = findOpportunity(id)?.step ?? 3;
    // 그만둔 활동이면 스크랩만 남았는지 봐요
    final stopped = isActivityStopped(step: step, activityId: id);
    final done = !stopped && isHomeActivityDone(step: step, activityId: id);
    final applied = !stopped && isApplied(id);
    final added = !stopped && isHomeOpportunityAdded(id);
    final scrapped = isScrapped(id);
    if (!(done || applied || added || scrapped)) {
      _push((b, _) => b.deleteProgramApplicant(id, uid));
      return;
    }
    final essayId = submittedEssayId(id);
    final a = ProgramApplicant(
      programId: id,
      uid: uid,
      name: _user.name,
      status: done
          ? ProgramApplicantStatus.done
          : applied
              ? ProgramApplicantStatus.applied
              : added
                  ? ProgramApplicantStatus.added
                  : ProgramApplicantStatus.scrapped,
      essay: essayId == null ? null : essayById(essayId),
      updatedAt: DateTime.now(),
      // 활동제공자 지원현황(통계 · 분류)용: 연락처·성적 같은 건 보내지 않아요
      gender: _user.gender,
      age: _user.age,
      region: _user.address.trim(),
      job: effectiveDiagnosis.targetJobName ??
          effectiveDiagnosis.interest ??
          (_user.interests.isEmpty ? '' : _user.interests.first),
    );
    _push((b, _) => b.saveProgramApplicant(a));
  }

  // ───────────────────────── 알림
  final List<Notice> _notices = [...mockNotices];
  List<Notice> get notices => List.unmodifiable(_notices);
  int get unreadCount => _notices.where((n) => !n.read).length;

  /// [id] 가 없으면 모두 읽음
  void markRead([String? id]) {
    for (var i = 0; i < _notices.length; i++) {
      if (id == null || _notices[i].id == id) {
        _notices[i] = _notices[i].markRead();
      }
    }
    notifyListeners();
  }

  // ───────────────────────── 홈 활동 완료 상태 (STEP 2~4)

  // STEP별로 완료한 활동 ID를 저장합니다.
  // 목록에 ID가 있으면 완료, 없으면 미완료입니다.
  /// STEP 2~4 완료 시각 ('STEP:id')
  final Map<String, DateTime> _homeDoneAt = {};

  final Map<int, Set<String>> _completedHomeActivityIds = {
    2: <String>{},
    3: <String>{},
    4: <String>{},
  };

  bool isHomeActivityDone({required int step, required String activityId}) {
    return _completedHomeActivityIds[step]?.contains(activityId) ?? false;
  }

  void toggleHomeActivityDone({required int step, required String activityId}) {
    final completedIds = _completedHomeActivityIds[step];

    if (completedIds == null || activityId.isEmpty) return;

    // 그만둔 활동은 완료 처리할 수 없습니다.
    if (isActivityStopped(step: step, activityId: activityId)) {
      return;
    }

    final key = '$step:$activityId';
    if (completedIds.contains(activityId)) {
      completedIds.remove(activityId);
      _homeDoneAt.remove(key);
    } else {
      completedIds.add(activityId);
      _homeDoneAt[key] = DateTime.now();
    }
    _pushHome();
    _pushPublicProfile();
    if (step >= 3) _syncProgramApplicant(activityId);
    // 팀 프로젝트·교육·공모전·공고를 완료(또는 완료 취소)하면 준비도를 다시 판단
    _markReadinessStale();
    _saveProfile();

    notifyListeners();
  }

  // ───────────────────────── 홈에 추가한 공고 (STEP 3·4)

  // 홈의 AI 추천에서 "활동에 추가"한 공고 ID입니다.
  // 지원한 공고(appliedScraps)와 별개로 홈 활동에 표시됩니다.
  final Set<String> _homeAddedOpportunityIds = <String>{};

  bool isHomeOpportunityAdded(String opportunityId) =>
      _homeAddedOpportunityIds.contains(opportunityId);

  /// 공고를 홈 활동에 추가합니다. 그만둔 공고였다면 그만둠 상태도 해제합니다.
  void addHomeOpportunity({required String id, required int step}) {
    final added = _homeAddedOpportunityIds.add(id);
    final cleared = _stoppedActivityIds[step]?.remove(id) ?? false;

    if (added || cleared) {
      _pushHome();
      _syncProgramApplicant(id);
      notifyListeners();
    }
  }

  /// 추가를 취소합니다. (추천 카드의 "실행 취소"용)
  void removeHomeOpportunity({required String id, required int step}) {
    if (_homeAddedOpportunityIds.remove(id)) {
      _pushHome();
      _syncProgramApplicant(id);
      notifyListeners();
    }
  }

  // ───────────────────────── 니즈 진단 결과
  DiagnosisProfile _diagnosis = DiagnosisProfile.empty;
  DiagnosisProfile get diagnosis => _diagnosis;

  void saveDiagnosis(DiagnosisProfile p) {
    final old = effectiveDiagnosis;
    _diagnosis = p;
    _reopenTutorialIfNeeded(old, p, all: true);
    _markReadinessStale();
    _saveProfile();
    notifyListeners();
  }

  /// 진단을 안 했으면 기본값([DiagnosisProfile.fallback])을 씁니다. 준비도·추천은 이 값을 봅니다.
  DiagnosisProfile get effectiveDiagnosis => _diagnosis.isEmpty
      ? DiagnosisProfile.fallback(interests: _user.interests)
      : _diagnosis;

  bool get hasDiagnosis => !_diagnosis.isEmpty;

  // ───────────────────────── AI 연결 (BYOK: 사용자가 자기 AI 키를 넣어 씀)
  // 키는 이 기기에만 저장해요 (data/byok_store.dart). 서버(Firebase)에는 올리지 않아요.
  // 어떤 키를 쓰는지: 내 키 → 실행할 때 넣은 키 → AI 없음 (services/llm_config.dart activeLlm)

  /// 이 계정이 넣은 AI 설정 (없으면 null)
  LlmConfig? get myLlm => userLlm;

  /// 지금 AI 가 어디서 오는지 한 줄 (AI 연결 화면·내 정보)
  String get aiSourceLabel {
    final mine = userLlm;
    if (mine != null && mine.ready) return '내 키 · ${mine.label} · ${mine.model}';
    final build = buildLlm;
    if (build != null) {
      return '실행할 때 넣은 키 · ${build.label}${build.model.isEmpty ? '' : ' · ${build.model}'}';
    }
    return '연결 안 됨 (AI 없이 기본 계산·예시 문장으로 동작)';
  }

  Future<void> _loadMyLlm() async {
    LlmConfig? cfg;
    try {
      cfg = await ByokStore(prefs).load(_user.id);
    } catch (e) {
      debugPrint('[AI 키 불러오기 실패] $e');
    }
    _setMyLlm(cfg);
  }

  void _setMyLlm(LlmConfig? cfg) {
    final before = userLlm;
    if (before == null && cfg == null) return;
    if (cfg != null && cfg.sameAs(before)) return;
    userLlm = cfg;
    _applyLlm();
    notifyListeners();
  }

  /// 내 AI 키 저장 (이 기기에만). 쓸 수 없는 설정이면 이유 한 줄, 성공하면 null
  Future<String?> saveMyLlm(LlmConfig cfg) async {
    final problem = cfg.problem;
    if (problem != null) return problem;
    try {
      await ByokStore(prefs).save(_user.id, cfg);
    } catch (e) {
      debugPrint('[AI 키 저장 실패] $e');
      return '이 기기에 저장하지 못했어요. 다시 해 주세요.';
    }
    _setMyLlm(cfg);
    return null;
  }

  /// 내 AI 키 지우기 (이 기기에서)
  Future<void> clearMyLlm() async {
    try {
      await ByokStore(prefs).clear(_user.id);
    } catch (e) {
      debugPrint('[AI 키 지우기 실패] $e');
    }
    _setMyLlm(null);
  }

  /// AI 키가 생기거나 없어지면 AI 를 쓰는 곳(준비도·추천·리포트·STAR·자기소개서)을 다시 맞춥니다.
  /// 키만 바뀐 경우에도 다시 만들어 두면 지난 실패 표시가 풀려서 새 키로 바로 다시 시도해요.
  void _applyLlm() {
    final on = hasLlmKey;
    readinessJudge = on ? BazeReadinessJudge() : null;
    recommendJudge = on ? BazeRecommendJudge() : null;
    reportJudge = on ? BazeReportJudge() : null;
    starService = on ? BazeStarService() : FallbackStarService();
    essayService = on ? AiEssayService() : FallbackEssayService();
    _readinessFailed = false;
    _readinessError = null;
    _recsFailed = false;
    _failedReportSignature = null;
  }

  // ───────────────────────── 준비도 · 단계 (홈 3안)

  /// 미션 완료 기록 (최근 리듬 판단용)
  final List<({String id, DateTime at})> _missionDoneLog = [];

  /// "다음 단계로 바꿀까요?"를 '아직이요'로 미룬 날짜
  DateTime? _stageAskSnoozedAt;

  /// 홈 '나의 활동'에 보일 팀: 내가 팀장인 글(모집 중이어도) + 수락된 팀 (그만둔 것 제외)
  List<TeamPost> get homeTeams => [
    for (final p in _teamPosts)
      if ((isMyPost(p) || applicationFor(p.id)?.status == ApplicationStatus.accepted) &&
          !isActivityStopped(step: 2, activityId: p.id))
        p,
  ];

  /// 내 팀 프로젝트 (그만둔 것 제외) — 준비도 · 내 정보 '참여 중인 프로젝트'
  ///  - 팀원: 팀장이 내 신청을 수락했을 때
  ///  - 팀장: 내 모집 글의 모집이 끝났을 때 (인원이 다 찼거나 직접 마감)
  List<TeamPost> get acceptedTeams => [
    for (final p in _teamPosts)
      if ((applicationFor(p.id)?.status == ApplicationStatus.accepted || (isMyPost(p) && p.recruitDone)) &&
          !isActivityStopped(step: 2, activityId: p.id))
        p,
  ];

  Set<String> get doneTeamIds => {
    ..._completedHomeActivityIds[2] ?? const <String>{},
  };

  ReadinessInput get _readinessInput => ReadinessInput(
    user: _user,
    diagnosis: effectiveDiagnosis,
    records: _records,
    acceptedTeams: acceptedTeams,
    doneTeamIds: doneTeamIds,
    doneActivities: [
      for (final o in mockOpportunities)
        if ((o.step == 3 || o.step == 4) && isHomeActivityDone(step: o.step, activityId: o.id))
          o.org.isEmpty ? o.title : '${o.title} (${o.org})',
    ],
    applications: applicationSummary,
    likes: _likes,
    needsDirection: needsDirection,
    posting: targetCriteria, // 관심기업 공고를 가져왔으면 공고 기준, 아니면 러프 기준
  );

  /// AI 판단기. 키 없이 실행하면 null → 규칙 계산만 씁니다. (테스트에서 가짜로 바꿔 끼울 수 있어요)
  ReadinessJudge? readinessJudge = hasLlmKey ? BazeReadinessJudge() : null;

  ReadinessResult? _aiReadiness;
  bool _readinessLoading = false;
  String? _readinessError;

  /// 재료가 바뀌어서 다음에 홈을 열 때 AI 에게 다시 물어봐야 하는지 (서버 프로필에 같이 저장)
  bool _readinessStale = false;

  /// 마지막 판단에 쓴 관심기업 공고 기준 key ('-' = 없음)
  String? _aiPostingKey;
  DateTime? _readinessAt;

  /// 이번 실행에서 같은 재료로 실패했으면 반복 호출하지 않음 (재료가 다시 바뀌면 풀림)
  bool _readinessFailed = false;

  /// 판단하는 동안 재료가 또 바뀌었는지 알아보는 번호
  int _readinessGen = 0;

  bool get readinessLoading => _readinessLoading;
  String? get readinessError => _readinessError;

  /// 마지막 AI 판단 시각 (없으면 null)
  DateTime? get readinessUpdatedAt => _readinessAt;

  String get _postingKeyNow => targetCriteria?.key ?? '-';

  /// 준비도 재료가 바뀌었다고 표시합니다. AI 는 다음에 홈이 보일 때 한 번만 불러요.
  /// (기록을 여러 개 써도 홈에 돌아왔을 때 한 번)
  void _markReadinessStale() {
    _readinessGen++;
    _readinessStale = true;
    _readinessFailed = false;
    _recsFailed = false;
  }

  /// AI 에게 다시 물어봐야 하는지
  /// - 처음 들어와서 저장된 판단이 없을 때
  /// - 학점·어학·자격증·진단 답이 바뀌었을 때, 활동을 완료했을 때, 활동 기록을 썼을 때 ([_markReadinessStale])
  /// - 관심기업 공고 기준이 새로 들어왔거나 다른 기업으로 바뀌었을 때
  bool get readinessNeedsUpdate =>
      _aiReadiness == null || _readinessStale || _aiPostingKey != _postingKeyNow;

  /// 준비도: 저장된 AI 판단이 있으면 그것을 보여 줍니다. (다시 판단하는 동안에도 이전 값)
  /// AI 판단이 없거나, AI 키 없이 실행했는데 재료가 바뀌었으면 규칙 계산.
  ReadinessResult get readiness {
    final ai = _aiReadiness;
    if (ai != null && !(readinessJudge == null && _readinessStale)) return ai;
    return _readinessInput.ruleResult();
  }

  /// 다시 판단할 때만 AI 를 부릅니다. 홈이 보일 때 부르고, 필요 없으면 아무것도 안 해요.
  Future<void> refreshReadiness({bool force = false}) async {
    final judge = readinessJudge;
    if (judge == null || _readinessLoading || isInstitution) return;
    if (!force && (!readinessNeedsUpdate || _readinessFailed)) return;
    final input = _readinessInput;
    final postingKey = _postingKeyNow;
    final gen = _readinessGen;

    _readinessLoading = true;
    _readinessError = null;
    notifyListeners();
    try {
      // 준비도와 홈 추천 활동을 한 번에 물어봅니다. (2번 부르면 느려서)
      final candidates = recommendJudge == null
          ? const <HomeRecommendation>[]
          : aiHomeCandidates(this);
      final result = await judge.judge(input.withCandidates(candidates));
      _aiReadiness = result;
      _aiPostingKey = postingKey;
      _readinessAt = DateTime.now();
      // 판단하는 사이에 재료가 또 바뀌었으면 표시를 남겨 두고 다음에 한 번 더
      if (gen == _readinessGen) _readinessStale = false;
      if (result.picks.isNotEmpty && _picksToRecs(result.picks).isNotEmpty) {
        _recPicks = result.picks;
        _recsStale = false;
      } else if (recommendJudge != null) {
        _recsStale = true; // 고른 게 후보에 없으면 refreshRecommendations 가 따로 물어봅니다.
      }
      _saveProfile();
    } catch (e) {
      _readinessError = '$e';
      _readinessFailed = true;
    } finally {
      _readinessLoading = false;
      notifyListeners();
    }
  }

  // ───────────────────────── 끌리는 것 (관심 찾기 카드)
  final List<String> _likes = [];
  List<String> get likes => List.unmodifiable(_likes);

  /// 분야·기업·직무를 아직 모르는 사람인지 (관심 찾기 카드·AI 방향 추천 대상)
  /// 진단에서 "모르겠어요 / 고민 중 / 아직 없어요 / 찾아가는 중"이라고 답한 것이 있을 때만 true.
  /// 직무·기업을 정했다고 답했으면 이름 칸을 비워 뒀어도 false 입니다.
  bool get needsDirection {
    final d = effectiveDiagnosis;
    return d.interests.isEmpty ||
        d.companyPreference == '아직 고민 중이에요' ||
        d.hasDesiredJob == false;
  }

  void setLikes(List<String> likes) {
    _likes
      ..clear()
      ..addAll(likes.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet());
    _markReadinessStale(); // 끌리는 것은 AI 방향 추천 재료
    _saveProfile();
    notifyListeners();
  }

  // ───────────────────────── AI 추천 활동
  /// AI 추천기. 키 없이 실행하면 null → 규칙 추천만 씁니다.
  RecommendJudge? recommendJudge = hasLlmKey ? BazeRecommendJudge() : null;

  /// AI 가 고른 홈 추천 (후보 id, 이유). 준비도와 같이 저장하고, 준비도를 다시 판단할 때만 바뀌어요.
  List<({String id, String reason})>? _recPicks;

  /// 준비도 판단에서 추천을 못 받아서 따로 물어봐야 하는지
  bool _recsStale = false;
  bool _recsFailed = false;
  bool _recsLoading = false;
  bool get recommendationsLoading => _recsLoading;

  RecommendInput get _recommendInput => RecommendInput(
    readiness: readiness,
    diagnosis: effectiveDiagnosis,
    candidates: aiHomeCandidates(this),
    likes: _likes,
    region: _user.address.trim(),
    applications: applicationSummary,
  );

  /// 저장된 AI 추천을 지금 후보와 맞춰 봅니다. 이미 홈에 넣었거나 사라진 후보는 빠져요.
  List<HomeRecommendation> _picksToRecs(List<({String id, String reason})> picks) {
    try {
      return BazeRecommendJudge.parse({
        'picks': [
          for (final p in picks) {'id': p.id, 'reason': p.reason},
        ],
      }, allHomeCandidates(this));
    } catch (_) {
      return const [];
    }
  }

  List<HomeRecommendation> get _aiRecs {
    final picks = _recPicks;
    return picks == null || picks.isEmpty ? const [] : _picksToRecs(picks);
  }

  /// 홈 추천 활동: 저장된 AI 추천(모자라면 규칙 추천으로 채움), 없으면 규칙 추천
  List<HomeRecommendation> get homeRecommendations {
    final ai = _aiRecs;
    if (ai.isEmpty) return buildHomeRecommendations(this);
    if (ai.length >= BazeRecommendJudge.maxPicks) return ai;
    final ids = {for (final r in ai) r.id};
    return [
      ...ai,
      ...buildHomeRecommendations(this).where((r) => !ids.contains(r.id)),
    ].take(BazeRecommendJudge.maxPicks).toList();
  }

  bool get recommendationsFromAi => _aiRecs.isNotEmpty;

  /// 준비도 판단에서 추천을 같이 못 받았을 때만 따로 물어봅니다.
  Future<void> refreshRecommendations() async {
    final judge = recommendJudge;
    if (judge == null || _recsLoading || isInstitution || _readinessLoading) {
      return;
    }
    if (_recsFailed) return;
    if (!_recsStale && _recPicks != null) return;
    if (readinessJudge != null && _aiReadiness == null) return; // 준비도 판단이 같이 골라 줄 거예요
    final input = _recommendInput;
    if (input.candidates.isEmpty) return;
    _recsLoading = true;
    notifyListeners();
    try {
      final picked = await judge.pick(input);
      _recPicks = [for (final r in picked) (id: r.id, reason: r.reason)];
      _recsStale = false;
      _saveProfile();
    } catch (_) {
      _recsFailed = true;
    } finally {
      _recsLoading = false;
      notifyListeners();
    }
  }

  UserStage get stage => stageOf(effectiveDiagnosis);

  /// 지금 단계에서 다음 단계로 넘어가도 될 것 같으면 다음 단계를, 아니면 null.
  /// - 리듬 → 교류: 최근 7일 동안 미션을 3번 이상 완료
  /// - 교류 → 탐색: 팀 프로젝트 참여 확정, 또는 '모임' 미션 2개 완료
  /// - 탐색 → 취업 준비: 준비도 60점 이상
  /// 사용자에게 물어보고 '네'를 눌러야 바뀝니다. '아직이요'를 누르면 그날은 다시 묻지 않습니다.
  UserStage? get suggestedNextStage {
    if (_diagnosis.isEmpty) return null;
    final snoozed = _stageAskSnoozedAt;
    final now = DateTime.now();
    if (snoozed != null && now.difference(snoozed).inHours < 24) return null;

    switch (stage) {
      case UserStage.rhythm:
        final week = now.subtract(const Duration(days: 7));
        final recent = _missionDoneLog.where((e) => e.at.isAfter(week)).length;
        return recent >= 3 ? UserStage.social : null;
      case UserStage.social:
        final meetups = _missions
            .where((m) => m.category == '모임' && m.status == MissionStatus.done)
            .length;
        return (acceptedTeams.isNotEmpty || meetups >= 2)
            ? UserStage.explore
            : null;
      case UserStage.explore:
        return readiness.score >= 60 ? UserStage.ready : null;
      case UserStage.ready:
        return null;
    }
  }

  /// 단계 올리기: 진단 1번 답을 다음 단계 답으로 바꿉니다.
  void moveToStage(UserStage next) {
    _diagnosis = effectiveDiagnosis.withAnswer(
      'current_status',
      stageAnswers[next]!,
    );
    _markReadinessStale();
    _saveProfile();
    notifyListeners();
  }

  void snoozeStageAsk() {
    _stageAskSnoozedAt = DateTime.now();
    notifyListeners();
  }

  /// 진단 답 하나 바꾸기 (내 기준 바꾸기). 관심 분야는 사용자 정보에도 반영합니다.
  void updateDiagnosisAnswer(String slotKey, String value) {
    final old = effectiveDiagnosis;
    _diagnosis = old.withAnswer(slotKey, value);
    _reopenTutorialIfNeeded(old, _diagnosis);
    if (slotKey == 'interest') {
      _user = _user.copyWith(interests: _diagnosis.interests);
      _pushUser();
    }
    if (slotKey == 'target_company_name' || slotKey == 'target_job_name') {
      unawaited(_refreshCrawlStatus().then((_) => notifyListeners()));
    }
    if (_diagnosis.answers[slotKey] != old.answers[slotKey]) _markReadinessStale();
    _saveProfile();
    notifyListeners();
  }

  /// 희망 직무 정하기 (고민 중 카드에서 직무를 고를 때).
  /// 6번 분기 답을 "직무 있음"으로 맞춘 뒤 직무 이름을 저장합니다.
  /// [field] 를 주면 관심 분야가 비어 있을 때 먼저 채웁니다. (직무는 관심 분야가 있어야 저장할 수 있어요)
  void setTargetJob(String job, {String? field}) {
    var d = effectiveDiagnosis;
    if (d.interests.isEmpty) {
      d = d.withAnswer(
        'interest',
        field ?? fieldFromMajor(_user.major) ?? 'IT·데이터',
      );
      _user = _user.copyWith(interests: d.interests);
      _pushUser();
    }
    final visible = visibleQuestions(d.answers).map((q) => q.slotKey).toSet();
    if (visible.contains('target_clarity')) {
      d = d.withAnswer(
        'target_clarity',
        d.targetCompanyName != null ? '목표 기업과 직무 모두 있어요' : '직무만 정해뒀어요',
      );
    } else if (visible.contains('desired_job_only')) {
      d = d.withAnswer('desired_job_only', '있어요');
    }
    _diagnosis = d.withAnswer('target_job_name', job);
    _markReadinessStale();
    _saveProfile();
    notifyListeners();
  }

  // ───────────────────────── 홈 튜토리얼 박스
  /// 진단 답이 바뀌어서 새로 해야 할 일이 생기면(예: 포트폴리오 "있음"으로 바꿈) 닫았던 시작 가이드를 다시 엽니다.
  /// [all] 이면(진단을 처음부터 다시 함) 진단에 따라 나오는 카드를 모두 다시 보여 줍니다.
  void _reopenTutorialIfNeeded(
    DiagnosisProfile old,
    DiagnosisProfile now, {
    bool all = false,
  }) {
    final again = <String>{
      if (all) ...['portfolio', 'language', 'likes', 'certificate', 'record'],
      if (now.hasPortfolio == true && old.hasPortfolio != true) 'portfolio',
      if (now.hasLanguageScore == true && old.hasLanguageScore != true)
        'language',
    };
    if (again.isEmpty) return;
    _tutorialSkipped.removeAll(again);
    _tutorialClosed = false;
  }

  bool _tutorialClosed = false;
  final Set<String> _tutorialSkipped = {};

  bool get tutorialClosed => _tutorialClosed;
  bool isTutorialSkipped(String step) => _tutorialSkipped.contains(step);

  void skipTutorialStep(String step) {
    if (_tutorialSkipped.add(step)) {
      _saveProfile();
      notifyListeners();
    }
  }

  void closeTutorial() {
    _tutorialClosed = true;
    _saveProfile();
    notifyListeners();
  }

  // ───────────────────────── 사람마다 저장 (진단 답 · 준비도 · 튜토리얼)
  /// 저장소. 지금은 메모리, 서버를 붙이면 이 값만 바꿉니다. (data/user_profile_store.dart)
  UserProfileStore profileStore = MemoryUserProfileStore();

  void _saveProfile() {
    if (isInstitution) return;
    final p = StoredProfile(
      diagnosis: _diagnosis,
      readinessJson: _aiReadiness?.toJson(),
      readinessStale: _readinessStale,
      readinessPostingKey: _aiPostingKey,
      readinessAt: _readinessAt,
      recPicks: _recPicks,
      visibility: {..._visibility},
      tutorialClosed: _tutorialClosed,
      tutorialSkipped: {..._tutorialSkipped},
      likes: [..._likes],
      reportJson: _aiReport?.toJson(),
      reportSignature: _aiReportSignature,
    );
    profileStore.save(_user.id, p);
    _push((b, uid) => b.saveProfile(uid, p));
  }

  void _loadProfile() {
    final p = profileStore.load(_user.id);
    if (p == null || isInstitution) return;
    _diagnosis = p.diagnosis;
    _tutorialClosed = p.tutorialClosed;
    _tutorialSkipped
      ..clear()
      ..addAll(p.tutorialSkipped);
    _likes
      ..clear()
      ..addAll(p.likes);
    _visibility
      ..clear()
      ..addAll(p.visibility);
    final j = p.readinessJson;
    if (j != null) {
      final rule = _readinessInput.ruleResult();
      _aiReadiness = ReadinessResult.fromJson(
        j,
        target: rule.target,
        stage: rule.stage,
        eligibility: rule.eligibility,
      );
      _readinessStale = p.readinessStale;
      // 예전에 저장한 판단(공고 key 없음)은 지금 공고 기준으로 판단한 것으로 봐요. (불러오자마자 다시 부르지 않게)
      _aiPostingKey = p.readinessPostingKey ?? _postingKeyNow;
      _readinessAt = p.readinessAt;
      _recPicks = p.recPicks;
    } else {
      // 판단은 없지만 재료가 바뀐 표시만 있는 경우 (처음 들어왔을 때는 어차피 판단해요)
      _readinessStale = p.readinessStale;
    }
    final rj = p.reportJson;
    if (rj != null) {
      try {
        _aiReport = AiReport.fromJson(
          rj,
          recordIds: {for (final r in _records) r.id},
        );
        _aiReportSignature = p.reportSignature;
      } catch (_) {
        // 저장한 리포트가 깨졌으면 다음에 다시 받음
      }
    }
  }

  // ───────────────────────── AI 경험 리포트 (활동 기록 → 강점 · 추천 직무 · 보완할 점)
  /// AI 리포트 작성기. 키 없이 실행하면 null → 화면은 규칙 리포트를 씁니다.
  ReportJudge? reportJudge = hasLlmKey ? BazeReportJudge() : null;

  AiReport? _aiReport;
  String? _aiReportSignature;
  String? _failedReportSignature;
  bool _reportLoading = false;
  bool get reportLoading => _reportLoading;

  ReportInput get _reportInput {
    final d = effectiveDiagnosis;
    return ReportInput(
      name: _user.name,
      interests: _user.interests,
      goal: [?d.targetCompanyName, ?d.targetJobName].join(' '),
      records: [..._records]..sort((a, b) => a.date.compareTo(b.date)),
    );
  }

  /// 기록이 그대로면 마지막 AI 리포트, 바뀌었거나 AI 가 없으면 null (화면은 규칙 리포트)
  AiReport? get aiReport =>
      _aiReportSignature == _reportInput.signature ? _aiReport : null;

  /// 경험 리포트 화면이 열릴 때 부릅니다. 재료가 바뀌었을 때만 AI 를 다시 불러요.
  Future<void> refreshReport({bool force = false}) async {
    final judge = reportJudge;
    if (judge == null || _reportLoading || isInstitution || _records.isEmpty) {
      return;
    }
    final input = _reportInput;
    final sig = input.signature;
    if (!force && _aiReportSignature == sig && _aiReport != null) return;
    if (!force && _failedReportSignature == sig) {
      return; // 같은 재료로 실패했으면 반복 호출하지 않음
    }
    _reportLoading = true;
    notifyListeners();
    try {
      _aiReport = await judge.write(input);
      _aiReportSignature = sig;
      _saveProfile();
    } catch (e) {
      debugPrint('[AI 리포트 실패] $e');
      _failedReportSignature = sig;
    } finally {
      _reportLoading = false;
      notifyListeners();
    }
  }
}
