// 관심기업 채용 공고에서 모은 지원 기준 (크롤링 버전)
// 서버: Firestore CompanyCriteria/{criteriaKey} — tool/crawl_postings.py → tool/upload_to_firestore.py 가 만듭니다.
// 준비도 계산(readiness_service.dart)이 이 기준이 있으면 공고 기준으로, 없으면 러프 기준(기업 유형별 앱 기준값)으로 봅니다.
// 판단 기준 정리: docs/readiness-criteria.md

/// 학력 단계 (크롤러 tool/posting_requirements.py 의 EDU_RANK 와 같은 이름·순서)
enum EduLevel {
  none('학력무관'),
  high('고졸 이상'),
  college('초대졸 이상'),
  univ('대졸 이상'),
  graduate('석사 이상');

  const EduLevel(this.label);
  final String label;

  static EduLevel? fromName(Object? name) {
    for (final e in values) {
      if (e.name == name) return e;
    }
    return null;
  }
}

/// 회원 정보의 학력 문구('대학 재학', '대졸 예정', '대학교 졸업', '고교 졸업' …) → 지원할 수 있는 학력 단계.
/// 졸업 예정자는 보통 지원할 수 있어서 졸업으로 봅니다. 대학 재학·휴학이면 고졸로 봅니다. 모르면 null.
EduLevel? eduLevelOfUser(String education) {
  final e = education.replaceAll(' ', '');
  if (e.isEmpty || e == '기타') return null;
  if (e.contains('석') || e.contains('박사')) return EduLevel.graduate;
  final college = e.contains('전문대') || e.contains('초대졸');
  final univ = e.contains('대학') || e.contains('대졸');
  final graduated = e.contains('졸업') || e.contains('대졸') || e.contains('예정');
  if (univ && graduated) return college ? EduLevel.college : EduLevel.univ;
  if (univ) return EduLevel.high; // 재학·휴학: 졸업 전이라 대졸 조건은 아직 못 맞춤
  if (e.contains('미만')) return EduLevel.none;
  if (e.contains('고졸') || e.contains('고교졸업') || e.contains('고등학교졸업')) return EduLevel.high;
  if (e.contains('고교') || e.contains('고등학교')) return EduLevel.none;
  return null;
}

/// 문서 id 규칙. tool/upload_to_firestore.py 의 criteria_key 와 반드시 같아야 합니다.
/// '네이버(주)', '백엔드 개발' → '네이버__백엔드개발'
String criteriaKey(String company, [String job = '']) => '${_norm(company)}__${_norm(job)}';

final _corpNoise = RegExp(r'\(주\)|㈜|주식회사|\(유\)|\(재\)|\(사\)|유한회사');
final _keyNoise = RegExp(r'[\s/.#\[\]]+');
String _norm(String v) => v.replaceAll(_corpNoise, '').replaceAll(_keyNoise, '').toLowerCase();

/// 회사 이름이 같은지 (괄호·주식회사·띄어쓰기 무시, 한쪽이 다른 쪽을 포함하면 같음)
bool sameCompany(String a, String b) {
  final x = _norm(a), y = _norm(b);
  return x.isNotEmpty && y.isNotEmpty && (x.contains(y) || y.contains(x));
}

class PostingCriteria {
  const PostingCriteria({
    required this.key,
    required this.company,
    this.job = '',
    this.field,
    this.source = '사람인',
    this.fetchedAt = '',
    required this.postingCount,
    this.detailCount = 0,
    this.education,
    this.minGpa,
    this.minEnglish,
    this.englishPreferred = false,
    this.portfolioRate = 0,
    this.teamworkRate = 0,
    this.skills = const [],
    this.certificates = const [],
    this.careers = const [],
    this.postingIds = const [],
    this.experiences = const [],
    this.experienceRates = const {},
  });

  final String key;
  final String company;

  /// 수집할 때 쓴 직무 검색어 (없으면 회사 전체 공고)
  final String job;

  /// 앱의 관심 분야 묶음 (IT·데이터 / 디자인·영상 / 사무·행정 / 기타)
  final String? field;
  final String source;

  /// 수집한 날 'YYYY-MM-DD'
  final String fetchedAt;

  /// 모은 공고 수 / 그중 본문 글을 읽을 수 있었던 수 (이미지 공고는 본문 X)
  final int postingCount;
  final int detailCount;

  /// 필수 학력 (가장 많이 나온 값)
  final EduLevel? education;

  /// 필수 학점 하한 (4.5 만점 환산). 공고 3건 중 1건 이상이 적었을 때만
  final double? minGpa;

  /// 필수 어학 하한 (토익 환산). 공고 3건 중 1건 이상이 적었을 때만
  final int? minEnglish;

  /// 어학은 필수가 아니라 우대로만 나왔는지
  final bool englishPreferred;

  /// 포트폴리오·깃허브를 언급한 공고 비율 (0~1)
  final double portfolioRate;

  /// 협업·팀 프로젝트를 언급한 공고 비율 (0~1)
  final double teamworkRate;

  /// 2건 이상 나온 기술 키워드 · 자격증
  final List<String> skills;
  final List<String> certificates;

  /// 경력 조건 ('신입', '경력무관', '경력 3년↑' …) 많이 나온 순
  final List<String> careers;
  final List<String> postingIds;

  /// 공고가 원하는 관련 경험 구절 (예: 'Python 을 활용한 데이터 분석 경험', '관련 직무 인턴 경험'). 최대 8개
  final List<String> experiences;

  /// 경험 종류별로 언급한 공고 비율 (예: {'인턴': 0.6, '프로젝트': 0.4}). 많이 나온 순
  final Map<String, double> experienceRates;

  /// '인턴 60% · 프로젝트 40%' (많이 나온 순)
  String get experienceRateLabel => [
        for (final e in experienceRates.entries) '${e.key} ${(e.value * 100).round()}%',
      ].join(' · ');

  /// 근거가 약한지 (공고 1건뿐이거나 본문을 하나도 못 읽음) — 화면에 "참고용"으로 표시
  bool get isThin => postingCount < 2 || detailCount == 0;

  /// 신입이 지원할 수 있는 공고가 없는지 (모두 경력직)
  bool get experiencedOnly =>
      careers.isNotEmpty && careers.every((c) => c.contains('경력') && !c.contains('무관') && !c.contains('신입'));

  /// "네이버 백엔드 공고 7건 (사람인, 2026-11-30)"
  String get basisLabel =>
      '$company${job.isEmpty ? '' : ' $job'} 공고 $postingCount건 ($source${fetchedAt.isEmpty ? '' : ', $fetchedAt'})';

  factory PostingCriteria.fromJson(Map<String, dynamic> j) {
    List<String> strs(Object? v) => [for (final x in (v is List ? v : const [])) if (x != null) '$x'];
    double? dbl(Object? v) => v is num ? v.toDouble() : null;
    return PostingCriteria(
      key: '${j['key'] ?? ''}',
      company: '${j['company'] ?? ''}',
      job: '${j['job'] ?? ''}',
      field: j['field'] as String?,
      source: '${j['source'] ?? '사람인'}',
      fetchedAt: '${j['fetchedAt'] ?? ''}',
      postingCount: (j['postingCount'] as num?)?.toInt() ?? 0,
      detailCount: (j['detailCount'] as num?)?.toInt() ?? 0,
      education: EduLevel.fromName(j['education']),
      minGpa: dbl(j['minGpa']),
      minEnglish: (j['minEnglish'] as num?)?.toInt(),
      englishPreferred: j['englishPreferred'] == true,
      portfolioRate: dbl(j['portfolioRate']) ?? 0,
      teamworkRate: dbl(j['teamworkRate']) ?? 0,
      skills: strs(j['skills']),
      certificates: strs(j['certificates']),
      careers: strs(j['careers']),
      postingIds: strs(j['postingIds']),
      experiences: strs(j['experiences']),
      experienceRates: {
        if (j['experienceRates'] is Map)
          for (final e in (j['experienceRates'] as Map).entries)
            if (e.value is num) '${e.key}': (e.value as num).toDouble(),
      },
    );
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'company': company,
        'job': job,
        'field': field,
        'source': source,
        'fetchedAt': fetchedAt,
        'postingCount': postingCount,
        'detailCount': detailCount,
        'education': education?.name,
        'minGpa': minGpa,
        'minEnglish': minEnglish,
        'englishPreferred': englishPreferred,
        'portfolioRate': portfolioRate,
        'teamworkRate': teamworkRate,
        'skills': skills,
        'certificates': certificates,
        'careers': careers,
        'postingIds': postingIds,
        'experiences': experiences,
        'experienceRates': experienceRates,
      };
}

/// 사용자의 관심기업·희망 직무에 맞는 공고 기준을 고릅니다. 없으면 null (→ 러프 기준).
///   1) 회사가 같고 직무 검색어가 희망 직무와 겹치는 것
///   2) 회사가 같고 직무 없이(회사 전체로) 모은 것
///   3) 회사가 같은 것 중 공고가 가장 많은 것
PostingCriteria? matchCriteria(List<PostingCriteria> all, {String? company, String? job}) {
  if (company == null || company.trim().isEmpty) return null;
  final same = all.where((c) => c.postingCount > 0 && sameCompany(c.company, company)).toList();
  if (same.isEmpty) return null;
  final wanted = _norm(job ?? '');
  bool jobHit(PostingCriteria c) {
    final cj = _norm(c.job);
    if (cj.isEmpty || wanted.isEmpty) return false;
    if (cj.contains(wanted) || wanted.contains(cj)) return true;
    // '데이터 분석' ↔ '데이터' 처럼 낱말 하나라도 겹치면
    final words = (job ?? '').split(RegExp(r'[\s·/]+')).where((w) => w.length > 1).map(_norm);
    return words.any(cj.contains);
  }

  same.sort((a, b) => b.postingCount.compareTo(a.postingCount));
  return same.where(jobHit).firstOrNull ?? same.where((c) => c.job.isEmpty).firstOrNull ?? same.first;
}
