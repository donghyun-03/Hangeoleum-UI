// 저장한 자기소개서 — AI 자기소개서 화면에서 '저장'하면 생겨요. 서버에는 Users/{uid}/Essays/{id}
// 어느 기업·직무를 목표로, 어떤 문항에, 어떤 활동을 근거로 썼는지까지 같이 남깁니다.
// (근거 활동은 쓴 때의 제목·날짜를 복사해 둬서, 나중에 기록을 지워도 무엇으로 썼는지 보여요)

/// 자기소개서에 넣은 활동 하나
class EssaySource {
  const EssaySource({
    required this.recordId,
    required this.title,
    required this.date,
    this.step = 1,
    this.used = true,
  });

  final String recordId;
  final String title;
  final String date;
  final int step;

  /// AI 가 실제로 글에 쓴 활동인지 (false 면 고르기만 하고 글에는 안 들어감)
  final bool used;
}

class SavedEssay {
  const SavedEssay({
    required this.id,
    required this.createdAt,
    this.updatedAt,
    this.company = '',
    this.job = '',
    this.companyType = '아직 모름',
    this.interests = const [],
    required this.question,
    this.questionKey,
    required this.limit,
    required this.title,
    required this.body,
    this.sources = const [],
    this.opportunityId,
  });

  /// 어느 공고를 보고 쓴 글인지 (STEP 4 상세의 'AI 자기소개서 쓰기'에서 쓰면). 없으면 null
  final String? opportunityId;

  final String id;
  final DateTime createdAt;

  /// 직접 고친 시각 (안 고쳤으면 null)
  final DateTime? updatedAt;

  // ── 목표
  final String company; // 희망 기업 (없을 수 있음)
  final String job; // 지원 직무 (없으면 관심 분야로 썼음)
  final String companyType;
  final List<String> interests;

  // ── 문항
  final String question;

  /// 자주 나오는 문항 이름 (직무 역량 / 협업 경험 …). 회사 문항을 직접 넣었으면 null
  final String? questionKey;
  final int limit;

  // ── 글
  final String title;
  final String body;

  /// 고른 순서대로 (앞일수록 중요)
  final List<EssaySource> sources;

  /// 직무가 있으면 직무, 없으면 관심 분야
  String get focus => job.isNotEmpty ? job : interests.join('·');

  /// 목록에 쓰는 한 줄 (예: 카카오 · 서비스 기획)
  String get targetLabel {
    final parts = [if (company.isNotEmpty) company, if (focus.isNotEmpty) focus];
    return parts.isEmpty ? '목표 없이 쓴 글' : parts.join(' · ');
  }

  String get text => title.isEmpty ? body : '$title\n$body';

  /// 공백 포함 글자 수 (한글 기준으로 충분해서 runes 로 셉니다)
  int get length => text.runes.length;

  List<EssaySource> get usedSources => [for (final s in sources) if (s.used) s];
  List<EssaySource> get unusedSources => [for (final s in sources) if (!s.used) s];

  SavedEssay copyWith({String? title, String? body, DateTime? updatedAt}) => SavedEssay(
        id: id,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        company: company,
        job: job,
        companyType: companyType,
        interests: interests,
        question: question,
        questionKey: questionKey,
        limit: limit,
        title: title ?? this.title,
        body: body ?? this.body,
        sources: sources,
        opportunityId: opportunityId,
      );
}
