// Firebase(Authentication + Cloud Firestore) 로 만든 Backend.
//
// Firestore 구조 (컬렉션은 대문자·복수, 문서는 소문자·단수 — 수업자료 규칙)
//   Users/{uid}                        사용자 정보 + profile(진단·준비도·튜토리얼) + home(활동 진행 상황)
//     Records/{recordId}               활동 기록 (STAR)
//     Essays/{essayId}                 저장한 자기소개서 (목표 기업·직무, 문항, 근거 활동)
//     Scraps/{opportunityId}           스크랩 · 지원현황
//     TeamApplications/{postId}        내가 보낸 팀 신청
//   TeamPosts/{postId}                 팀원 모집 글 (로그인한 사람 모두 읽기, 글쓴이만 수정)
//     Applications/{신청자 uid}        들어온 신청 (신청자가 쓰고, 팀장·신청자만 읽음, 팀장은 상태만 바꿈)
//   PublicProfiles/{uid}               팀원 프로필에 보이는 공개 정보 (로그인한 사람 모두 읽기, 본인만 씀)
//   Programs/{programId}               기관이 등록한 프로그램 (로그인한 사람 모두 읽기, 등록한 기관만 수정)
//   JobPostings/{saramin_공고번호}     STEP 4 채용 공고 (크롤러가 씀, 앱은 읽기만)
//   CompanyCriteria/{회사__직무}       관심기업 공고 기준 (크롤러가 씀, 앱은 읽기만)
//   CrawlRequests/{회사__직무}         앱 → 크롤러 공고 기준 요청
//
// 보안 규칙은 저장소 루트의 firestore.rules 에 있습니다. (Firebase 콘솔 → Firestore → 규칙 에 붙여 넣기)
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';
import '../models/program_applicant.dart';
import '../models/models.dart';
import '../models/posting_criteria.dart';
import '../models/saved_essay.dart';
import '../models/team_models.dart';
import 'backend.dart';
import 'json_codec.dart';
import 'user_profile_store.dart';

/// 앱 시작 때 한 번 부릅니다. 연결에 실패하면 null → 앱은 메모리 모드(샘플 데이터)로 동작합니다.
/// 일부러 끄려면: flutter run --dart-define=USE_FIREBASE=false
Future<Backend?> initFirebaseBackend() async {
  if (!const bool.fromEnvironment('USE_FIREBASE', defaultValue: true)) return null;
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    return FirebaseBackend();
  } catch (e) {
    debugPrint('[Firebase] 연결하지 않고 메모리 모드로 실행합니다: $e');
    return null;
  }
}

/// Firebase Auth 오류 코드 → 화면에 띄울 문장
String authErrorMessage(String code) => switch (code) {
      'invalid-email' => '이메일 형식이 올바르지 않아요.',
      'user-not-found' || 'wrong-password' || 'invalid-credential' => '이메일 또는 비밀번호가 맞지 않아요.',
      'email-already-in-use' => '이미 가입된 이메일이에요.',
      'weak-password' => '비밀번호는 6자 이상으로 정해 주세요.',
      'user-disabled' => '사용이 중지된 계정이에요.',
      'too-many-requests' => '시도가 너무 많아요. 잠시 후 다시 해 주세요.',
      'network-request-failed' => '인터넷 연결을 확인해 주세요.',
      'operation-not-allowed' => 'Firebase 콘솔에서 이메일/비밀번호 로그인을 사용 설정해 주세요.',
      _ => '인증 오류가 났어요. ($code)',
    };

class FirebaseBackend implements Backend {
  FirebaseAuth get _auth => FirebaseAuth.instance;
  FirebaseFirestore get _db => FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) => _db.collection('Users').doc(uid);
  CollectionReference<Map<String, dynamic>> _mine(String uid, String name) => _userDoc(uid).collection(name);

  // ───────────── 인증
  @override
  String? get currentUid => _auth.currentUser?.uid;

  @override
  Future<String?> restoredUid() async {
    if (_auth.currentUser != null) return _auth.currentUser!.uid;
    try {
      // 첫 인증 상태(저장된 로그인을 다 불러온 뒤)를 기다려요. 오래 걸리면 로그인 화면으로
      final user = await _auth.authStateChanges().first.timeout(const Duration(seconds: 5));
      return user?.uid;
    } catch (_) {
      return _auth.currentUser?.uid;
    }
  }

  @override
  Future<String> signIn(String email, String password) async {
    try {
      final cred = await _auth.signInWithEmailAndPassword(email: email, password: password);
      return cred.user!.uid;
    } on FirebaseAuthException catch (e) {
      throw BackendAuthException(authErrorMessage(e.code));
    }
  }

  @override
  Future<String> signUp(String email, String password) async {
    try {
      final cred = await _auth.createUserWithEmailAndPassword(email: email, password: password);
      return cred.user!.uid;
    } on FirebaseAuthException catch (e) {
      throw BackendAuthException(authErrorMessage(e.code));
    }
  }

  /// 아직 보내지 못한 저장이 있으면 (최대 5초) 기다렸다가 로그아웃합니다.
  /// 먼저 로그아웃하면 보안 규칙 때문에 남은 저장이 거절될 수 있어요.
  @override
  Future<void> signOut() async {
    try {
      await _db.waitForPendingWrites().timeout(const Duration(seconds: 5));
    } catch (_) {
      // 오프라인 등으로 못 보냈어도 로그아웃은 진행
    }
    await _auth.signOut();
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    try {
      await _auth.setLanguageCode('ko');
      await _auth.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (e) {
      throw BackendAuthException(authErrorMessage(e.code));
    }
  }

  @override
  bool get emailVerified => _auth.currentUser?.emailVerified ?? false;

  @override
  Future<void> sendEmailVerification() async {
    final user = _auth.currentUser;
    if (user == null || user.emailVerified) return;
    try {
      await _auth.setLanguageCode('ko');
      await user.sendEmailVerification();
    } on FirebaseAuthException catch (e) {
      throw BackendAuthException(authErrorMessage(e.code));
    }
  }

  @override
  Future<bool> reloadEmailVerified() async {
    final user = _auth.currentUser;
    if (user == null) return false;
    await user.reload();
    return _auth.currentUser?.emailVerified ?? false;
  }

  // ───────────── 내 데이터
  @override
  Future<UserBundle> loadMine(String uid) async {
    // 네 가지를 동시에 요청하고 한꺼번에 기다립니다.
    final (doc, recordSnap, scrapSnap, appSnap) = await (
      _userDoc(uid).get(),
      _mine(uid, 'Records').get(),
      _mine(uid, 'Scraps').get(),
      _mine(uid, 'TeamApplications').get(),
    ).wait;

    final raw = doc.data();
    final data = raw == null ? null : _plain(raw);
    final records = [for (final d in recordSnap.docs) recordFromJson(_plain(d.data()))]
      ..sort((a, b) => b.date.compareTo(a.date));
    final scraps = [for (final d in scrapSnap.docs) scrapFromJson(_plain(d.data()))]
      ..sort((a, b) => b.scrappedAt.compareTo(a.scrappedAt));
    final apps = [for (final d in appSnap.docs) teamApplicationFromJson(_plain(d.data()))];

    return UserBundle(
      user: data == null ? null : appUserFromJson(uid, data),
      profile: data?['profile'] is Map ? StoredProfile.fromJson(asMap(data!['profile'])) : null,
      home: data?['home'] is Map ? HomeProgress.fromJson(asMap(data!['home'])) : HomeProgress.empty,
      records: records,
      scraps: scraps,
      applications: apps,
    );
  }

  /// 사용자 필드만 덮어쓰고 profile·home 필드는 건드리지 않습니다. (mergeFields)
  @override
  Future<void> saveUser(AppUser user) {
    final data = {...appUserToJson(user), 'updatedAt': FieldValue.serverTimestamp()};
    return _userDoc(user.id).set(data, SetOptions(mergeFields: data.keys.toList()));
  }

  @override
  Future<void> saveProfile(String uid, StoredProfile profile) =>
      _userDoc(uid).set({'profile': profile.toJson()}, SetOptions(mergeFields: ['profile']));

  @override
  Future<void> saveHome(String uid, HomeProgress home) =>
      _userDoc(uid).set({'home': home.toJson()}, SetOptions(mergeFields: ['home']));

  @override
  Future<void> saveRecord(String uid, ActivityRecord record) =>
      _mine(uid, 'Records').doc(record.id).set(recordToJson(record));

  @override
  Future<void> deleteRecord(String uid, String recordId) => _mine(uid, 'Records').doc(recordId).delete();

  @override
  Future<List<SavedEssay>> loadEssays(String uid) async {
    final snap = await _mine(uid, 'Essays').get();
    return [for (final d in snap.docs) savedEssayFromJson(d.id, _plain(d.data()))];
  }

  @override
  Future<void> saveEssay(String uid, SavedEssay essay) => _mine(uid, 'Essays').doc(essay.id).set(savedEssayToJson(essay));

  @override
  Future<void> deleteEssay(String uid, String essayId) => _mine(uid, 'Essays').doc(essayId).delete();

  @override
  Future<void> saveScrap(String uid, Scrap scrap) =>
      _mine(uid, 'Scraps').doc(scrap.opportunityId).set(scrapToJson(scrap));

  @override
  Future<void> deleteScrap(String uid, String opportunityId) => _mine(uid, 'Scraps').doc(opportunityId).delete();

  @override
  Future<void> saveTeamApplication(String uid, TeamApplication application) =>
      _mine(uid, 'TeamApplications').doc(application.postId).set(teamApplicationToJson(application));

  @override
  Future<void> deleteTeamApplication(String uid, String postId) =>
      _mine(uid, 'TeamApplications').doc(postId).delete();

  // ───────────── 같이 보는 데이터
  @override
  Future<List<TeamPost>> loadTeamPosts() async {
    final snap = await _db.collection('TeamPosts').orderBy('createdAt', descending: true).limit(100).get();
    return [for (final d in snap.docs) teamPostFromJson(d.id, _plain(d.data()))];
  }

  @override
  Future<void> addTeamPost(TeamPost post) => _db
      .collection('TeamPosts')
      .doc(post.id)
      .set({...teamPostToJson(post), 'createdAt': FieldValue.serverTimestamp()});

  @override
  Future<void> updateTeamPost(TeamPost post) =>
      _db.collection('TeamPosts').doc(post.id).set(teamPostToJson(post), SetOptions(merge: true));

  @override
  Future<void> setTeamPostStatus(String postId, {required TeamRecruitStatus status, required bool isClosed}) =>
      _db.collection('TeamPosts').doc(postId).update({'status': status.name, 'isClosed': isClosed});

  // ───────────── 팀 신청 받기
  CollectionReference<Map<String, dynamic>> _applicants(String postId) =>
      _db.collection('TeamPosts').doc(postId).collection('Applications');

  @override
  Future<void> sendApplication(TeamApplicant applicant) => _applicants(applicant.postId)
      .doc(applicant.applicantId)
      .set({...teamApplicantToJson(applicant), 'updatedAt': FieldValue.serverTimestamp()});

  @override
  Future<void> withdrawApplication(String postId, String applicantId) =>
      _applicants(postId).doc(applicantId).delete();

  @override
  Future<List<TeamApplicant>> loadApplicants(String postId) async {
    final snap = await _applicants(postId).get();
    final list = [for (final d in snap.docs) teamApplicantFromJson(postId, d.id, _plain(d.data()))];
    list.sort((a, b) => (b.application.appliedAt ?? DateTime(2000)).compareTo(a.application.appliedAt ?? DateTime(2000)));
    return list;
  }

  @override
  Future<Map<String, ApplicationStatus>> loadApplicationStatuses(String uid, List<String> postIds) async {
    final result = <String, ApplicationStatus>{};
    // 신청한 글마다 내 신청 문서 하나씩 (읽기 = 신청한 글 수)
    final docs = await Future.wait([
      for (final id in postIds)
        _applicants(id).doc(uid).get().then<DocumentSnapshot<Map<String, dynamic>>?>((d) => d, onError: (_) => null),
    ]);
    for (final (i, d) in docs.indexed) {
      final data = d?.data();
      if (data == null) continue;
      result[postIds[i]] = enumByName(ApplicationStatus.values, data['status'], ApplicationStatus.pending);
    }
    return result;
  }

  @override
  Future<void> decideApplicant(String postId, String applicantId, ApplicationStatus status,
      {required ApplicationStatus previous}) async {
    final batch = _db.batch();
    batch.update(_applicants(postId).doc(applicantId), {
      'status': status.name,
      'decidedAt': DateTime.now().toIso8601String(),
    });
    final post = _db.collection('TeamPosts').doc(postId);
    if (status == ApplicationStatus.accepted && previous != ApplicationStatus.accepted) {
      batch.update(post, {'memberIds': FieldValue.arrayUnion([applicantId]), 'current': FieldValue.increment(1)});
    } else if (status != ApplicationStatus.accepted && previous == ApplicationStatus.accepted) {
      batch.update(post, {'memberIds': FieldValue.arrayRemove([applicantId]), 'current': FieldValue.increment(-1)});
    }
    await batch.commit();
  }

  // ───────────── 공개 프로필
  @override
  Future<void> savePublicProfile(PublicProfile profile) => _db
      .collection('PublicProfiles')
      .doc(profile.id)
      .set({...publicProfileToJson(profile), 'updatedAt': FieldValue.serverTimestamp()});

  @override
  Future<List<PublicProfile>> loadPublicProfiles(List<String> uids) async {
    final ids = uids.where((u) => u.isNotEmpty).toSet().toList();
    final out = <PublicProfile>[];
    // whereIn 은 한 번에 30개까지
    for (var i = 0; i < ids.length; i += 30) {
      final chunk = ids.sublist(i, i + 30 > ids.length ? ids.length : i + 30);
      final snap = await _db.collection('PublicProfiles').where(FieldPath.documentId, whereIn: chunk).get();
      out.addAll([for (final d in snap.docs) publicProfileFromJson(d.id, _plain(d.data()))]);
    }
    return out;
  }

  @override
  Future<List<Program>> loadPrograms() async {
    final snap = await _db.collection('Programs').orderBy('createdAt', descending: true).limit(100).get();
    return [for (final d in snap.docs) programFromJson(d.id, _plain(d.data()))];
  }

  @override
  Future<void> addProgram(String ownerUid, Program program) => _db.collection('Programs').doc(program.id).set({
        ...programToJson(program),
        'ownerUid': ownerUid,
        'createdAt': FieldValue.serverTimestamp(),
      });

  @override
  Future<void> updateProgram(Program program) => _db.collection('Programs').doc(program.id).update({
        ...programToJson(program),
        'ownerUid': program.ownerUid,
        'updatedAt': FieldValue.serverTimestamp(),
      });

  @override
  Future<void> saveProgramApplicant(ProgramApplicant a) => _db
      .collection('Programs')
      .doc(a.programId)
      .collection('Applicants')
      .doc(a.uid)
      .set({...programApplicantToJson(a), 'updatedAt': FieldValue.serverTimestamp()});

  @override
  Future<void> deleteProgramApplicant(String programId, String uid) =>
      _db.collection('Programs').doc(programId).collection('Applicants').doc(uid).delete();

  @override
  Future<List<ProgramApplicant>> loadProgramApplicants(String programId) async {
    final snap = await _db.collection('Programs').doc(programId).collection('Applicants').get();
    return [for (final d in snap.docs) programApplicantFromJson(programId, d.id, _plain(d.data()))];
  }

  // ───────────── 크롤링 데이터
  @override
  Future<List<Opportunity>> loadJobPostings() async {
    // 마감일 문자열('YYYY-MM-DD')이 없는 상시 공고도 있어서 서버에서 거르지 않고, 앱에서 마감 지난 것만 뺍니다.
    final snap = await _db.collection('JobPostings').limit(300).get();
    final list = [for (final d in snap.docs) ?jobPostingFromJson(d.id, _plain(d.data()))]
      ..sort((a, b) => a.dday.compareTo(b.dday));
    return list;
  }

  @override
  Future<List<PostingCriteria>> loadCompanyCriteria() async {
    final snap = await _db.collection('CompanyCriteria').limit(200).get();
    return [for (final d in snap.docs) PostingCriteria.fromJson({..._plain(d.data()), 'key': d.id})];
  }

  @override
  Future<void> requestCrawl(String uid, {required String company, String job = '', String? field}) =>
      _db.collection('CrawlRequests').doc(criteriaKey(company, job)).set({
        'company': company.trim(),
        'job': job.trim(),
        'field': field,
        'status': 'pending',
        'requestedBy': uid,
        'requestedAt': FieldValue.serverTimestamp(),
      });

  @override
  Future<String?> crawlRequestStatus(String key) async {
    final doc = await _db.collection('CrawlRequests').doc(key).get();
    return doc.data()?['status'] as String?;
  }

  // ───────────── 온통청년 정책
  @override
  Future<YouthPolicyLists> loadYouthPolicies() async {
    // 하루 한 번 서버 스크립트가 고른 70건 안팎이라 한 번에 받습니다. (읽기 = 문서 수)
    final snap = await _db.collection('YouthPolicies').limit(200).get();
    final byList = <String, List<(int, ProgramDetail)>>{};
    for (final d in snap.docs) {
      final j = _plain(d.data());
      final p = ProgramDetail.fromJson({...j, 'id': d.id});
      final rank = j['rank'] is Map ? j['rank'] as Map : const {};
      for (final name in (j['lists'] as List? ?? const [])) {
        byList.putIfAbsent('$name', () => []).add(((rank[name] as num?)?.toInt() ?? 999, p));
      }
    }
    List<ProgramDetail> sorted(String name) {
      final rows = [...?byList[name]]..sort((a, b) => a.$1.compareTo(b.$1));
      return [for (final (_, p) in rows) p];
    }
    return YouthPolicyLists(step3: sorted('step3'), deadline: sorted('deadline'), fresh: sorted('new'));
  }

  /// Firestore 의 Timestamp 를 DateTime 으로 바꿔서 json_codec 이 읽을 수 있게 합니다. (맨 위 단계만)
  Map<String, dynamic> _plain(Map<String, dynamic> m) => {
        for (final e in m.entries) e.key: e.value is Timestamp ? (e.value as Timestamp).toDate() : e.value,
      };
}
