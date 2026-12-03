// 모델 ↔ Map(JSON) 변환. Firestore 에 저장할 때 씁니다.
// (수업자료의 User.toJson / User.fromJson 과 같은 역할. models.dart 는 여러 명이 고치는 파일이라 따로 뺐습니다)
//
// 규칙
// - 날짜는 ISO 문자열('2026-11-24T17:00:00.000')로 저장합니다. 읽을 때는 DateTime·문자열·밀리초 모두 받습니다.
// - enum 은 이름(name)으로 저장합니다. 모르는 값이면 기본값으로 읽습니다.
// - 필드가 비어 있어도 앱이 죽지 않도록 모든 값에 기본값을 둡니다.
import '../models/models.dart';
import '../models/saved_essay.dart';
import '../models/team_models.dart';

// ───────────────────────── 읽기 도우미
Map<String, dynamic> asMap(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Object?> asList(Object? v) => v is List ? List<Object?>.from(v) : const [];
List<String> asStringList(Object? v) => [for (final e in asList(v)) if (e != null) '$e'];
String asStr(Object? v, [String fallback = '']) => v == null ? fallback : '$v';
String? asStrOrNull(Object? v) => v == null || '$v'.isEmpty ? null : '$v';
int asInt(Object? v, [int fallback = 0]) => v is num ? v.toInt() : int.tryParse('$v') ?? fallback;
int? asIntOrNull(Object? v) => v is num ? v.toInt() : int.tryParse('$v');
double? asDouble(Object? v) => v is num ? v.toDouble() : double.tryParse('$v');

DateTime? asDate(Object? v) {
  if (v is DateTime) return v;
  if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
  if (v is String) return DateTime.tryParse(v);
  return null;
}

T enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
}

String? _date(DateTime? d) => d?.toIso8601String();
int _step(int s) => s < 1 ? 1 : (s > 4 ? 4 : s);

// ───────────────────────── 사용자
Map<String, dynamic> appUserToJson(AppUser u) => {
      'role': u.role.name,
      'email': u.email,
      'name': u.name,
      'age': u.age,
      'birthDate': u.birthDate,
      'gender': u.gender,
      'phone': u.phone,
      'major': u.major,
      'education': u.education,
      'address': u.address,
      'addressDetail': u.addressDetail,
      'interests': u.interests,
      'alerts': u.alerts,
      'diagnosed': u.diagnosed,
      'currentStep': u.currentStep,
      'intro': u.intro,
      'gpa': u.gpa,
      'gpaScale': u.gpaScale,
      'schoolGrade': u.schoolGrade,
      'languages': [
        for (final l in u.languages) {'exam': l.exam, 'score': l.score, 'year': l.year},
      ],
      'certificates': [
        for (final c in u.certificates) {'name': c.name, 'year': c.year},
      ],
    };

/// [id] 는 문서 id (= Firebase Auth uid)
AppUser appUserFromJson(String id, Map<String, dynamic> j) => AppUser(
      id: id,
      role: enumByName(UserRole.values, j['role'], UserRole.youth),
      email: asStr(j['email']),
      name: asStr(j['name']),
      age: asInt(j['age']),
      birthDate: asStr(j['birthDate']),
      gender: asStr(j['gender'], 'female'),
      phone: asStr(j['phone']),
      major: asStr(j['major']),
      education: asStr(j['education']),
      address: asStr(j['address']),
      addressDetail: asStr(j['addressDetail']),
      interests: asStringList(j['interests']),
      alerts: {for (final e in asMap(j['alerts']).entries) e.key: e.value == true},
      diagnosed: j['diagnosed'] == true,
      currentStep: _step(asInt(j['currentStep'], 1)),
      intro: asStr(j['intro']),
      gpa: asDouble(j['gpa']),
      gpaScale: asDouble(j['gpaScale']) ?? 4.5,
      schoolGrade: asDouble(j['schoolGrade']),
      languages: [
        for (final l in asList(j['languages']))
          LanguageScore(exam: asStr(asMap(l)['exam']), score: asStr(asMap(l)['score']), year: asIntOrNull(asMap(l)['year'])),
      ],
      certificates: [
        for (final c in asList(j['certificates']))
          Certificate(name: asStr(asMap(c)['name']), year: asIntOrNull(asMap(c)['year'])),
      ],
    );

/// 처음 가입·로그인한 사람의 빈 사용자 정보
AppUser blankUser(String id, {String email = '', UserRole role = UserRole.youth}) => AppUser(
      id: id,
      role: role,
      email: email,
      name: '',
      age: 0,
      gender: 'female',
      phone: '',
      major: '',
      education: '',
      address: '',
      addressDetail: '',
      interests: const [],
      alerts: const {'policy': true, 'camp': true, 'saving': false, 'project': true},
      diagnosed: role == UserRole.institution,
      currentStep: 1,
    );

// ───────────────────────── 활동 기록
Map<String, dynamic> recordToJson(ActivityRecord r) => {
      'id': r.id,
      'step': r.step,
      'title': r.title,
      'date': r.date,
      'raw': r.raw,
      'star': {'s': r.star.s, 't': r.star.t, 'a': r.star.a, 'r': r.star.r},
      'attachments': [
        for (final a in r.attachments)
          {'id': a.id, 'type': a.type.name, 'name': a.name, 'uri': a.uri, 'size': a.size},
      ],
    };

ActivityRecord recordFromJson(Map<String, dynamic> j) {
  final star = asMap(j['star']);
  return ActivityRecord(
    id: asStr(j['id']),
    step: asInt(j['step'], 1),
    title: asStr(j['title']),
    date: asStr(j['date']),
    raw: asStr(j['raw']),
    star: Star(s: asStr(star['s']), t: asStr(star['t']), a: asStr(star['a']), r: asStr(star['r'])),
    attachments: [
      for (final a in asList(j['attachments']))
        Attachment(
          id: asStr(asMap(a)['id']),
          type: enumByName(AttachmentType.values, asMap(a)['type'], AttachmentType.file),
          name: asStr(asMap(a)['name']),
          uri: asStr(asMap(a)['uri']),
          size: asIntOrNull(asMap(a)['size']),
        ),
    ],
  );
}

// ───────────────────────── 스크랩 · 지원현황
Map<String, dynamic> scrapToJson(Scrap s) => {
      'opportunityId': s.opportunityId,
      'applied': s.applied,
      'scrappedAt': _date(s.scrappedAt),
      'appliedAt': _date(s.appliedAt),
      'stage': s.stage?.name,
      'memo': s.memo,
      'bookmarked': s.bookmarked,
    };

Scrap scrapFromJson(Map<String, dynamic> j) {
  final applied = j['applied'] == true;
  return Scrap(
    opportunityId: asStr(j['opportunityId']),
    applied: applied,
    scrappedAt: asDate(j['scrappedAt']) ?? DateTime.now(),
    appliedAt: asDate(j['appliedAt']),
    stage: j['stage'] == null ? null : enumByName(ApplyStage.values, j['stage'], ApplyStage.applied),
    memo: asStr(j['memo']),
    bookmarked: j['bookmarked'] != false,
  );
}

// ───────────────────────── 팀 모집 글 · 팀 신청
Map<String, dynamic> teamPostToJson(TeamPost p) => {
      'id': p.id,
      'category': p.category,
      'title': p.title,
      'desc': p.desc,
      'current': p.current,
      'max': p.max,
      'weeks': p.weeks,
      'perWeek': p.perWeek,
      'mode': p.mode,
      'leaderId': p.leaderId,
      'memberIds': p.memberIds,
      'description': p.description,
      'wantedRoles': p.wantedRoles,
      'deadline': p.deadline,
      'contactLink': p.contactLink,
      // 모집 상태: recruiting(모집 중) / full(인원 다 참) / closed(팀장이 마감)
      'isClosed': p.isClosed,
      'status': p.recruitStatus.name,
    };

/// [createdAt] 이 있으면 "3시간 전" 같은 표시 문자열을 만들어 postedAgo 에 넣습니다.
TeamPost teamPostFromJson(String id, Map<String, dynamic> j, {DateTime? now}) {
  final created = asDate(j['createdAt']);
  return TeamPost(
    id: id,
    category: asStr(j['category']),
    title: asStr(j['title']),
    desc: asStr(j['desc']),
    current: asInt(j['current'], 1),
    max: asInt(j['max'], 4),
    weeks: asInt(j['weeks'], 4),
    perWeek: asInt(j['perWeek'], 1),
    mode: asStr(j['mode'], '온라인'),
    leaderId: asStr(j['leaderId']),
    postedAgo: created == null ? asStr(j['postedAgo'], '방금 전') : agoLabel(created, now ?? DateTime.now()),
    memberIds: asStringList(j['memberIds']),
    description: asStr(j['description']),
    wantedRoles: asStringList(j['wantedRoles']),
    deadline: asStrOrNull(j['deadline']),
    contactLink: asStrOrNull(j['contactLink']),
    isClosed: j['isClosed'] == true || j['status'] == TeamRecruitStatus.closed.name,
  );
}

String agoLabel(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inMinutes < 1) return '방금 전';
  if (d.inHours < 1) return '${d.inMinutes}분 전';
  if (d.inDays < 1) return '${d.inHours}시간 전';
  if (d.inDays < 30) return '${d.inDays}일 전';
  return '${at.year}.${at.month}.${at.day}';
}

Map<String, dynamic> teamApplicationToJson(TeamApplication a) => {
      'postId': a.postId,
      'role': a.role,
      'availableTime': a.availableTime,
      'message': a.message,
      'sharedRecordIds': a.sharedRecordIds,
      'status': a.status.name,
      'appliedAt': _date(a.appliedAt),
    };

TeamApplication teamApplicationFromJson(Map<String, dynamic> j) => TeamApplication(
      postId: asStr(j['postId']),
      role: asStr(j['role']),
      availableTime: asStr(j['availableTime']),
      message: asStr(j['message']),
      sharedRecordIds: asStringList(j['sharedRecordIds']),
      status: enumByName(ApplicationStatus.values, j['status'], ApplicationStatus.pending),
      appliedAt: asDate(j['appliedAt']),
    );

// ───────────────────────── 크롤링한 채용 공고 (Firestore JobPostings → STEP 4 카드)
/// 마감일이 없으면(상시) [Opportunity.alwaysOpen]. 마감이 지났으면 null (목록에서 뺌)
Opportunity? jobPostingFromJson(String id, Map<String, dynamic> j, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final deadline = asDate(j['deadline']);
  final dday = deadline == null ? 999 : DateTime(deadline.year, deadline.month, deadline.day).difference(today).inDays;
  if (dday < 0) return null;
  final sectors = asStringList(j['sectors']);
  final req = asMap(j['requirements']);
  final english = asMap(req['english']);
  return Opportunity(
    id: id,
    step: 4,
    kind: OpportunityKind.job,
    // 관심 분야별 신입 공고(피드)는 관심 분야 이름(예: 재무/회계)으로 묶어서 '직무' 필터·추천순에 써요
    field: asStrOrNull(j['interest']) ??
        (sectors.isNotEmpty ? sectors.first : (asStrOrNull(j['job']) ?? asStrOrNull(j['field']) ?? '채용')),
    title: asStr(j['title']),
    org: asStrOrNull(j['corp']) ?? asStr(j['company']),
    region: asStrOrNull(j['region']) ?? '지역 정보 없음',
    dday: dday,
    employment: asStrOrNull(j['employment']),
    career: asStrOrNull(j['career']),
    url: asStrOrNull(j['url']),
    sourceName: asStr(j['source'], '채용 사이트'),
    company: asStrOrNull(j['company']),
    alwaysOpen: deadline == null,
    requirements: [
      if (asStrOrNull(j['education']) case final e?) '학력: $e',
      if (asDouble(req['minGpa']) case final g?) '학점: $g / 4.5 이상',
      if (english.isNotEmpty)
        '어학: ${asStr(english['exam'])} ${asStr(english['score'])}${english['required'] == true ? ' 이상' : ' (우대)'}',
      if (asStringList(req['certificates']) case final c when c.isNotEmpty) '자격증: ${c.join(', ')}',
      if (asStringList(req['skills']).where((s) => !s.contains('/')).toList() case final s when s.isNotEmpty)
        '기술: ${s.take(8).join(', ')}',
      if (req['portfolio'] == true) '포트폴리오·깃허브 제출 언급',
    ],
  );
}

// ───────────────────────── 기관 프로그램
Map<String, dynamic> programToJson(Program p) => {
      'id': p.id,
      'step': p.step,
      'kind': p.kind.name,
      'title': p.title,
      'org': p.org,
      'region': p.region,
      'capacity': p.capacity,
      'deadline': p.deadline,
      'startDate': p.startDate,
      'endDate': p.endDate,
      'target': p.target,
      'desc': p.desc,
      'link': p.link,
    };

Program programFromJson(String id, Map<String, dynamic> j) => Program(
      id: id,
      step: asInt(j['step'], 3),
      kind: enumByName(OpportunityKind.values, j['kind'], OpportunityKind.activity),
      title: asStr(j['title']),
      org: asStr(j['org']),
      region: asStr(j['region']),
      capacity: asStr(j['capacity']),
      deadline: asStr(j['deadline']),
      startDate: asStr(j['startDate']),
      endDate: asStr(j['endDate']),
      target: asStr(j['target']),
      desc: asStr(j['desc']),
      link: asStr(j['link']),
    );

// ───────────────────────── 팀장이 받은 신청 (TeamPosts/{postId}/Applications/{applicantId})
/// 함께 보내는 기록은 원문·첨부를 빼고 제목·날짜·STAR 만
Map<String, dynamic> sharedRecordToJson(ActivityRecord r) => {
      'id': r.id,
      'step': r.step,
      'title': r.title,
      'date': r.date,
      'star': {'s': r.star.s, 't': r.star.t, 'a': r.star.a, 'r': r.star.r},
    };

Map<String, dynamic> teamApplicantToJson(TeamApplicant a) => {
      ...teamApplicationToJson(a.application),
      'applicantId': a.applicantId,
      'applicantName': a.applicantName,
      'sharedRecords': [for (final r in a.sharedRecords) sharedRecordToJson(r)],
      'decidedAt': _date(a.decidedAt),
    };

TeamApplicant teamApplicantFromJson(String postId, String applicantId, Map<String, dynamic> j) => TeamApplicant(
      applicantId: applicantId,
      applicantName: asStr(j['applicantName'], '신청자'),
      application: teamApplicationFromJson({...j, 'postId': postId}),
      sharedRecords: [for (final r in asList(j['sharedRecords'])) recordFromJson(asMap(r))],
      decidedAt: asDate(j['decidedAt']),
    );

// ───────────────────────── 공개 프로필 (PublicProfiles/{uid})
Map<String, dynamic> publicProfileToJson(PublicProfile p) => {
      'name': p.name,
      'intro': p.intro,
      'interests': p.interests,
      'step': p.step,
      'missionsDone': p.missionsDone,
      'records': p.records,
      'badges': p.badges,
      'doneMissions': [
        for (final m in p.doneMissions)
          {'step': m.step, 'title': m.title, 'category': m.category, 'minutes': m.minutes, 'doneAt': _date(m.doneAt)},
      ],
    };

PublicProfile publicProfileFromJson(String id, Map<String, dynamic> j) => PublicProfile(
      id: id,
      name: asStr(j['name']),
      intro: asStr(j['intro']),
      interests: asStringList(j['interests']),
      step: _step(asInt(j['step'], 1)),
      missionsDone: asInt(j['missionsDone']),
      records: asInt(j['records']),
      badges: asStringList(j['badges']),
      doneMissions: [
        for (final m in asList(j['doneMissions']))
          DoneMission(
            step: _step(asInt(asMap(m)['step'], 1)),
            title: asStr(asMap(m)['title']),
            category: asStr(asMap(m)['category']),
            minutes: asInt(asMap(m)['minutes']),
            doneAt: asDate(asMap(m)['doneAt']) ?? DateTime(2026),
          ),
      ],
    );

// ───────────────────────── 저장한 자기소개서 (Users/{uid}/Essays/{id})
Map<String, dynamic> savedEssayToJson(SavedEssay e) => {
      'createdAt': e.createdAt.toIso8601String(),
      'updatedAt': _date(e.updatedAt),
      'company': e.company,
      'job': e.job,
      'companyType': e.companyType,
      'interests': e.interests,
      'question': e.question,
      'questionKey': e.questionKey,
      'limit': e.limit,
      'title': e.title,
      'body': e.body,
      'sources': [
        for (final s in e.sources)
          {'recordId': s.recordId, 'title': s.title, 'date': s.date, 'step': s.step, 'used': s.used},
      ],
    };

SavedEssay savedEssayFromJson(String id, Map<String, dynamic> j) => SavedEssay(
      id: id,
      createdAt: asDate(j['createdAt']) ?? DateTime(2026),
      updatedAt: asDate(j['updatedAt']),
      company: asStr(j['company']),
      job: asStr(j['job']),
      companyType: asStr(j['companyType'], '아직 모름'),
      interests: asStringList(j['interests']),
      question: asStr(j['question']),
      questionKey: j['questionKey'] is String ? j['questionKey'] as String : null,
      limit: asInt(j['limit'], 500),
      title: asStr(j['title']),
      body: asStr(j['body']),
      sources: [
        for (final x in asList(j['sources']))
          EssaySource(
            recordId: asStr(asMap(x)['recordId']),
            title: asStr(asMap(x)['title'], '(제목 없음)'),
            date: asStr(asMap(x)['date']),
            step: _step(asInt(asMap(x)['step'], 1)),
            used: asMap(x)['used'] != false,
          ),
      ],
    );
