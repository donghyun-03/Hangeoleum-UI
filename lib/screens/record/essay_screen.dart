// AI 자기소개서 쓰기 — 경험 리포트의 'AI로 자기소개서 쓰기' 에서 진입
// ① 목표(희망 기업·직무, 없으면 관심 분야) → ② 활동 고르기(AI 추천은 미리 체크, 사용자가 바꿈) → ③ 문항·글자 수 고르고 쓰기
// 사용자가 최종 선택을 하고, AI 는 이유·보완 팁·부족한 경험을 알려 준 뒤 고른 활동으로 글을 써요.
// 다 쓴 글은 '저장'하면 목표 기업·직무·문항·근거 활동과 함께 남아요 (saved_essays_screen.dart). 저장 안 하고 나가면 한 번 물어봐요.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../data/job_catalog.dart';
import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../models/posting_criteria.dart';
import '../../models/saved_essay.dart';
import '../../services/essay_service.dart';
import '../../services/star_service.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

const _companyTypes = ['스타트업', '중소기업', '중견기업', '대기업', '공기업·공공기관', '아직 고민 중이에요'];
const _stepLabels = ['목표', '활동 고르기', '자소서'];
const _limits = [300, 500, 800, 1000];

class EssayScreen extends StatefulWidget {
  const EssayScreen({super.key, this.opportunityId});

  /// STEP 4 공고 상세에서 들어오면 그 공고 id. 목표(기업·직무)가 공고 그대로 채워지고,
  /// 그 공고의 요건(기술·관련 경험·자격증)이 AI 에게 같이 가요. 저장한 글도 이 공고에 묶여요.
  final String? opportunityId;

  @override
  State<EssayScreen> createState() => _EssayScreenState();
}

class _EssayScreenState extends State<EssayScreen> {
  int _step = 0;
  final _company = TextEditingController();
  final _job = TextEditingController();
  String _companyType = _companyTypes.last;
  bool _showJobs = false;

  // ② 활동 고르기
  Recommendation? _rec;
  final List<String> _picked = []; // 고른 순서 = 글에서 중요한 순서

  // ③ 자소서
  String _questionKey = essayQuestions.keys.first;
  final _customQuestion = TextEditingController(); // 회사 문항 직접 입력 (있으면 이걸 써요)
  bool _isCustomQuestion = false;
  int _limit = 500;
  Essay? _essay;
  ({
    String question,
    String? questionKey,
    int limit,
    List<String> picked,
    EssayTarget target,
  })?
  _written; // 마지막으로 쓴 조건
  Essay? _savedOf; // 마지막으로 저장한 글 (지금 글과 같으면 저장된 상태)
  String? _savedId; // 그 글의 저장 id (다시 쓴 글은 새 글로 따로 저장돼요)
  final Map<String, TextEditingController> _answers = {}; // AI 질문 → 답

  bool _loading = false;
  String? _error;

  EssayTarget get _target {
    final state = context.read<AppState>();
    final diagInterests = state.effectiveDiagnosis.interests;
    final interests = diagInterests.isNotEmpty
        ? diagInterests
        : state.user.interests;

    return EssayTarget(
      company: _company.text.trim(),
      job: _job.text.trim(),
      companyType: _companyType,
      interests: interests,
      postingNotes: _postingNotes(state),
    );
  }

  /// AI 에게 같이 줄 공고 사실 (공고 본문은 없고 뽑은 값만)
  ///  - 공고에서 들어왔으면: 그 공고의 요건 (직무 관련 컨텍스트)
  ///  - 직접 적었으면: 우리 DB 의 그 회사 공고 중 적은 직무와 관련된 것 (최대 2건)
  ///  - 둘 다: 그 회사(·직무) 공고를 모은 기준 (기술·관련 경험·자격증)
  List<String> _postingNotes(AppState state) {
    final company = _company.text.trim();
    final job = _job.text.trim();
    final notes = <String>[];
    final id = widget.opportunityId;
    final from = id == null ? null : findOpportunity(id);
    if (from != null && from.org == company) {
      notes.add('지원하는 공고: ${from.org} · ${from.title}');
      for (final r in from.requirements) {
        notes.add('이 공고 요건 - $r');
      }
    } else if (company.isNotEmpty) {
      final words = job.split(RegExp(r'[\s·/]+')).where((w) => w.length > 1).toList();
      final related = [
        for (final o in mockOpportunities)
          if (o.step == 4 &&
              o.requirements.isNotEmpty &&
              sameCompany(o.org, company) &&
              (words.isEmpty || words.any((w) => o.title.contains(w) || o.field.contains(w))))
            o,
      ].take(2);
      for (final o in related) {
        notes.add('이 회사의 관련 공고: ${o.title}');
        for (final r in o.requirements.take(5)) {
          notes.add('이 공고 요건 - $r');
        }
      }
    }
    notes.addAll(essayPostingNotes(matchCriteria(state.companyCriteria, company: company, job: job)));
    return notes;
  }

  String get _question => _customQuestion.text.trim().isNotEmpty
      ? _customQuestion.text.trim()
      : essayQuestions[_questionKey]!;

  /// 글을 쓴 뒤 문항·글자 수·활동을 바꿨는지
  bool get _changed {
    final w = _written;
    return w != null &&
        (w.question != _question ||
            w.limit != _limit ||
            w.picked.join() != _picked.join());
  }

  @override
  void initState() {
    super.initState();
    final diag = context.read<AppState>().effectiveDiagnosis;

    final company = diag.targetCompanyName;
    if (company != null && company.isNotEmpty) {
      _company.text = company;
    }

    final job = diag.targetJobName;
    if (job != null && job.isNotEmpty) {
      _job.text = job;
    }

    final pref = diag.companyPreference;
    if (pref != null && _companyTypes.contains(pref)) {
      _companyType = pref;
    }

    // 공고에서 왔으면 그 공고의 회사 · 직무(공고에 나온 이름 그대로)로 채워요
    final id = widget.opportunityId;
    if (id != null) {
      if (findOpportunity(id) case final o?) {
        _company.text = o.org;
        _job.text = o.title;
      }
    }

    for (final c in [_job, _company, _customQuestion]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _job.dispose();
    _company.dispose();
    _customQuestion.dispose();
    for (final c in _answers.values) {
      c.dispose();
    }
    super.dispose();
  }

  // 답을 적으면 '답 넣고 다시 쓰기' 버튼이 바로 보이게 다시 그려요
  TextEditingController _answerOf(String q) => _answers.putIfAbsent(
    q,
    () => TextEditingController()..addListener(() => setState(() {})),
  );

  /// AI 를 부르는 곳은 모두 여기를 거쳐요 (로딩·오류 표시를 한 곳에서)
  Future<void> _run(Future<void> Function() job) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await job();
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'AI가 답하지 못했어요. 잠시 뒤 다시 눌러 주세요. ($e)');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ① → ② : AI 추천을 받고, 추천한 활동을 미리 체크해 둬요
  Future<void> _recommend({bool keepPicked = false}) => _run(() async {
    final records = context.read<AppState>().records;
    final rec = await essayService.recommend(_target, records);
    if (!mounted) return;
    setState(() {
      _rec = rec;
      _step = 1;
      if (!keepPicked) {
        _picked
          ..clear()
          ..addAll(rec.recommendedIds);
      }
    });
  });

  // ③ 고른 활동으로 자소서 쓰기 (답을 넣으면 그 답까지 써요)
  Future<void> _write({bool withAnswers = false}) => _run(() async {
    final records = context.read<AppState>().records;
    final picked = [
      for (final id in _picked)
        for (final r in records)
          if (r.id == id) r,
    ];
    final answers = withAnswers
        ? {for (final e in _answers.entries) e.key: e.value.text}
        : const <String, String>{};
    final question = _question,
        limit = _limit,
        ids = [..._picked],
        target = _target;
    final questionKey = _customQuestion.text.trim().isEmpty
        ? _questionKey
        : null;
    final essay = await essayService.write(
      target,
      picked,
      question: question,
      limit: limit,
      answers: answers,
    );
    if (!mounted) return;
    setState(() {
      _essay = essay;
      _written = (
        question: question,
        questionKey: questionKey,
        limit: limit,
        picked: ids,
        target: target,
      );
      _savedId = null;
      for (final c in _answers.values) {
        c.dispose();
      }
      _answers.clear();
    });
  });

  void _toggle(String id) => setState(
    () => _picked.contains(id) ? _picked.remove(id) : _picked.add(id),
  );

  void _move(String id, int by) => setState(() {
    final i = _picked.indexOf(id), j = i + by;
    if (i < 0 || j < 0 || j >= _picked.length) return;
    _picked
      ..removeAt(i)
      ..insert(j, id);
  });

  /// 쓴 글을 아직 저장하지 않았는지
  bool get _unsaved => _essay != null && !identical(_essay, _savedOf);

  /// 지금 글을 저장 (목표·문항·근거 활동까지). 저장한 id 를 돌려줘요
  String? _save() {
    final essay = _essay, w = _written;
    if (essay == null || w == null) return null;
    final state = context.read<AppState>();
    final used = essay.usedIds.toSet();
    final now = DateTime.now();
    final id = _savedId ?? 'essay-${now.microsecondsSinceEpoch}';
    state.saveEssay(
      SavedEssay(
        id: id,
        createdAt: now,
        company: w.target.company,
        job: w.target.job,
        companyType: w.target.companyType,
        interests: w.target.interests,
        question: w.question,
        questionKey: w.questionKey,
        limit: w.limit,
        title: essay.title,
        body: essay.body,
        opportunityId: widget.opportunityId,
        sources: [
          for (final rid in w.picked)
            if (state.recordById(rid) case final r?)
              EssaySource(
                recordId: r.id,
                title: r.title,
                date: r.date,
                step: r.step,
                // AI 가 쓴 활동 id 를 안 알려 주면 고른 활동을 모두 쓴 것으로 봐요
                used: used.isEmpty || used.contains(r.id),
              ),
        ],
      ),
    );
    setState(() {
      _savedOf = essay;
      _savedId = id;
    });
    return id;
  }

  /// 저장하지 않은 글이 있으면 나가기 전에 물어봐요. 나가도 되면 true
  Future<bool> _confirmLeave() async {
    if (!_unsaved) return true;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('저장하지 않은 자기소개서가 있어요'),
        content: const Text('나가면 지금 쓴 글이 사라져요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'leave'),
            child: const Text('그냥 나가기'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'save'),
            child: const Text('저장하고 나가기'),
          ),
        ],
      ),
    );
    if (choice == 'save') _save();
    return choice == 'save' || choice == 'leave';
  }

  /// ③ 자소서 단계 상태 초기화
  void _resetEssayStep() {
    _questionKey = essayQuestions.keys.first;
    _customQuestion.clear();
    _isCustomQuestion = false;
    _limit = 500;
    _essay = null;
    _written = null;
    _savedOf = null;
    _savedId = null;
    for (final c in _answers.values) {
      c.dispose();
    }
    _answers.clear();
    _error = null;
  }

  Future<void> _back() async {
    if (_loading) return;
    if (!await _confirmLeave()) return;
    if (mounted) Navigator.pop(context);
  }

  /// 부족한 경험을 이 화면에서 바로 적기 (AI 가 STAR 로 정리해서 저장)
  Future<void> _addExperience(ExperienceGap? gap) async {
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.paper,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
      ),
      builder: (_) => _QuickRecordSheet(gap: gap),
    );
    if (added == true && mounted) {
      showToast(context, '경험을 기록했어요. 추천을 다시 받아요.');
      await _recommend(keepPicked: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return PopScope(
      canPop: !_unsaved && !_loading,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('AI 자기소개서'),
        ),
        bottomNavigationBar: BottomBar(child: _bottom(state)),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            _StepHeader(step: _step),
            const SizedBox(height: 16),
            if (essayService is FallbackEssayService)
              const TodoBox(
                '지금은 AI 키가 없어서 예시로만 채워져요. 전체 → AI 연결에서 내 키를 넣으면 AI 가 써 줘요.',
              ),
            ...switch (_step) {
              0 => _goalStep(),
              1 => _pickStep(state.records),
              _ => _essayStep(state),
            },
            ErrorText(_error),
          ],
        ),
      ),
    );
  }

  Widget _bottom(AppState state) {
    if (_loading) {
      return AppButton(
        label: _step == 2 ? 'AI가 자소서를 쓰는 중…' : 'AI가 추천하는 중…',
        onPressed: null,
      );
    }
    final essay = _essay;
    final hasAnswers =
        essay != null && _answers.values.any((c) => c.text.trim().isNotEmpty);
    return switch (_step) {
      0 => AppButton(
        label: '다음: AI 추천 받기',
        onPressed: _target.focus.isEmpty || state.records.isEmpty
            ? null
            : _recommend,
      ),
      1 => AppButton(
        label: '다음: 문항 고르기 (${_picked.length}개)',
        onPressed: _picked.isEmpty ? null : () => setState(() => _step = 2),
      ),
      _ => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasAnswers) ...[
            AppButton(
              label: '답 넣고 다시 쓰기',
              onPressed: () => _write(withAnswers: true),
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: '활동 다시 고르기',
                  variant: ButtonVariant.ghost,
                  onPressed: () => setState(() {
                    _resetEssayStep();
                    _step = 1;
                  }),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: AppButton(
                  label: essay == null
                      ? '자기소개서 쓰기'
                      : _changed
                      ? '이 조건으로 다시 쓰기'
                      : '다시 쓰기',
                  icon: Icons.edit_note,
                  variant: essay != null && !_changed
                      ? ButtonVariant.outline
                      : ButtonVariant.primary,
                  onPressed: _write,
                ),
              ),
            ],
          ),
        ],
      ),
    };
  }

  // ── ① 목표
  List<Widget> _goalStep() => [
    Text('어디에 낼 자기소개서인가요?', style: AppText.h2.copyWith(fontSize: 16)),
    const SizedBox(height: 4),
    Text('기업과 직무(없으면 관심 분야)에 맞춰 AI가 활동을 추천하고 문장을 다듬어요.', style: AppText.small),
    const SizedBox(height: 16),
    Text('희망 기업 (선택)', style: AppText.caption),
    const SizedBox(height: 6),
    LabeledField(controller: _company, hint: '예: 카카오, 한국전력공사'),
    const SizedBox(height: 16),
    Row(
      children: [
        Expanded(child: Text('지원 직무', style: AppText.caption)),
        if (_job.text.trim().isNotEmpty)
          TextButton(
            onPressed: () => _job.clear(),
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 28),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('선택 해제'),
          ),
      ],
    ),
    const SizedBox(height: 6),
    LabeledField(controller: _job, hint: '예: 서비스 기획 (아직 없으면 비워 두세요)'),
    const SizedBox(height: 4),
    TextButton.icon(
      onPressed: () => setState(() => _showJobs = !_showJobs),
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(
        _showJobs ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
        size: 18,
      ),
      label: Text(
        _showJobs ? '직무 목록 접기' : '직무 목록에서 고르기',
        style: AppText.caption.copyWith(color: AppColors.greenDark),
      ),
    ),
    if (_showJobs) ...[
      const SizedBox(height: 6),
      ChipWrap(
        children: [
          for (final item in kJobCatalog)
            SelectChip(
              label: item.name,
              selected: _job.text.trim() == item.name,
              onTap: () {
                if (_job.text.trim() == item.name) {
                  _job.clear();
                } else {
                  _job.text = item.name;
                }
              },
            ),
        ],
      ),
    ],
    if (_job.text.trim().isEmpty) ...[
      const SizedBox(height: 8),
      _Note(
        icon: Icons.info_outline,
        text: _target.interests.isEmpty
            ? '직무나 관심 분야 중 하나는 있어야 추천할 수 있어요.'
            : '직무를 비워 두면 관심 분야(${_target.interests.join(', ')})에 맞춰 추천해요.',
        warn: _target.interests.isEmpty,
      ),
    ],
    const SizedBox(height: 18),
    Text('회사 유형', style: AppText.caption),
    const SizedBox(height: 6),
    ChipWrap(
      children: [
        for (final c in _companyTypes)
          SelectChip(
            label: c,
            selected: c == _companyType,
            onTap: () => setState(() => _companyType = c),
          ),
      ],
    ),
    if (_companyType == '공기업·공공기관') ...[
      const SizedBox(height: 10),
      const _Note(
        icon: Icons.visibility_off_outlined,
        text: '공공기관은 블라인드 채용이에요. 학교·지역 같은 정보는 빼고 만들어요.',
      ),
    ],
  ];

  // ── ② 활동 고르기
  List<Widget> _pickStep(List<ActivityRecord> records) {
    final rec = _rec;
    return [
      Text('넣을 활동을 골라 주세요', style: AppText.h2.copyWith(fontSize: 16)),
      const SizedBox(height: 4),
      Text(
        'AI 추천을 미리 체크해 뒀어요. 빼거나 더 넣어도 돼요. 2~3개가 가장 좋아요.',
        style: AppText.small,
      ),
      const SizedBox(height: 12),
      // 부족한 경험 → 바로 기록
      if (rec != null && rec.gaps.isNotEmpty)
        AppCard(
          color: AppColors.amberLight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '이런 경험이 있으면 더 좋아요',
                style: AppText.bodyBold.copyWith(
                  fontSize: 13,
                  color: AppColors.amber,
                ),
              ),
              for (final g in rec.gaps) ...[
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TagBadge(g.competency, tone: BadgeTone.amber),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        g.message,
                        style: AppText.small.copyWith(
                          fontSize: 12.5,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _loading ? null : () => _addExperience(g),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('이 경험 기록하기'),
                  ),
                ),
              ],
            ],
          ),
        ),
      for (final r in records) _recordTile(r, rec?.advice[r.id]),
      const SizedBox(height: 4),
      OutlinedButton.icon(
        onPressed: _loading ? null : () => _addExperience(null),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('다른 경험 추가하기'),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.muted,
          minimumSize: const Size.fromHeight(44),
          side: const BorderSide(color: AppColors.dim),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
        ),
      ),
    ];
  }

  Widget _recordTile(ActivityRecord r, RecordAdvice? a) {
    final order = _picked.indexOf(r.id);
    final on = order >= 0;
    final recommended = a?.recommended ?? false;
    return AppCard(
      margin: const EdgeInsets.only(bottom: 8),
      color: on ? AppColors.greenLight : null,
      onTap: () => _toggle(r.id),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 고른 순서 번호
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? AppColors.green : AppColors.paper,
              shape: BoxShape.circle,
              border: Border.all(color: on ? AppColors.green : AppColors.dim),
            ),
            child: on
                ? Text(
                    '${order + 1}',
                    style: AppText.caption.copyWith(
                      color: AppColors.paper,
                      fontWeight: FontWeight.w700,
                    ),
                  )
                : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        r.title,
                        style: AppText.bodyBold.copyWith(fontSize: 13.5),
                      ),
                    ),
                    if (recommended) const TagBadge('AI 추천'),
                  ],
                ),
                Text(r.date, style: AppText.caption),
                if (a != null && a.reason.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(a.reason, style: AppText.small.copyWith(fontSize: 12)),
                ],
                // 고른 활동에는 보완 팁을 보여 줘요 (추천 밖이면 노란색으로 더 눈에 띄게)
                if (on && a != null && a.tip.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  _Note(
                    icon: Icons.lightbulb_outline,
                    text: a.tip,
                    warn: !recommended,
                  ),
                ],
              ],
            ),
          ),
          if (on && _picked.length > 1)
            Column(
              children: [
                _MoveButton(
                  icon: Icons.keyboard_arrow_up,
                  tooltip: '${r.title} 앞으로',
                  onTap: order == 0 ? null : () => _move(r.id, -1),
                ),
                _MoveButton(
                  icon: Icons.keyboard_arrow_down,
                  tooltip: '${r.title} 뒤로',
                  onTap: order == _picked.length - 1
                      ? null
                      : () => _move(r.id, 1),
                ),
              ],
            ),
        ],
      ),
    );
  }

  // ── ③ 자소서
  List<Widget> _essayStep(AppState state) {
    final essay = _essay;
    final titles = {for (final r in state.records) r.id: r.title};

    return [
      Text.rich(
        TextSpan(
          style: AppText.small.copyWith(color: AppColors.muted),
          children: [
            const TextSpan(text: '선택한 활동 '),
            TextSpan(
              text: '${_picked.length}',
              style: const TextStyle(
                color: AppColors.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
            const TextSpan(text: '개 반영됨'),
          ],
        ),
      ),
      const SizedBox(height: 8),

      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 상단 행: 문항 + 미니 필 버튼 한 줄 (기본 4개 + 직접 입력) + 질문 설명/입력칸
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 36,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      '문항',
                      style: AppText.small.copyWith(color: AppColors.muted),
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          for (final (i, q) in essayQuestions.keys.indexed) ...[
                            if (i > 0) const SizedBox(width: 4),
                            Expanded(
                              child: _MiniPill(
                                label: q,
                                selected:
                                    !_isCustomQuestion && q == _questionKey,
                                onTap: () => setState(() {
                                  _isCustomQuestion = false;
                                  _questionKey = q;
                                  _customQuestion.clear();
                                }),
                              ),
                            ),
                          ],
                          const SizedBox(width: 4),
                          Expanded(
                            child: _MiniPill(
                              label: '직접 입력',
                              selected: _isCustomQuestion,
                              outlined: true,
                              onTap: () => setState(() {
                                _isCustomQuestion = true;
                              }),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (!_isCustomQuestion)
                        Text(
                          essayQuestions[_questionKey]!,
                          style: AppText.small.copyWith(
                            fontSize: 13,
                            color: AppColors.muted,
                          ),
                        )
                      else
                        LabeledField(
                          controller: _customQuestion,
                          hint: '회사 문항이 있으면 그대로 붙여 넣어 주세요',
                          maxLines: 2,
                        ),
                    ],
                  ),
                ),
              ],
            ),

            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Divider(height: 1, color: AppColors.line),
            ),

            // 하단 행: 글자 수(공백 포함) + 300자 / 500자 / 800자 / 1000자 필 선택
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 48,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '글자 수',
                        style: AppText.small.copyWith(
                          color: AppColors.muted,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '(공백 포함)',
                        style: AppText.caption.copyWith(
                          fontSize: 10.5,
                          color: AppColors.subtle,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Row(
                    children: [
                      for (final (i, n) in _limits.indexed) ...[
                        if (i > 0) const SizedBox(width: 4),
                        Expanded(
                          child: InkWell(
                            onTap: () => setState(() => _limit = n),
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                                vertical: 6,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: n == _limit
                                    ? AppColors.greenLight
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.sm,
                                ),
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '$n자',
                                  maxLines: 1,
                                  softWrap: false,
                                  style: AppText.small.copyWith(
                                    fontSize: 13,
                                    color: n == _limit
                                        ? AppColors.greenDark
                                        : AppColors.muted,
                                    fontWeight: n == _limit
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),

      const SizedBox(height: 16),

      if (essay == null)
        Container(
          padding: const EdgeInsets.only(left: 12, top: 4, bottom: 4),
          decoration: const BoxDecoration(
            border: Border(left: BorderSide(color: AppColors.line, width: 3)),
          ),
          child: Text(
            '문항과 글자 수를 고르고 아래 "자기소개서 쓰기"를 눌러 주세요.',
            style: AppText.small.copyWith(color: AppColors.muted),
          ),
        )
      else ...[
        if (_changed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '조건을 바꿨어요. 아래 글은 ${_written!.limit}자로 쓴 이전 글이에요.',
              style: AppText.caption.copyWith(color: AppColors.amber),
            ),
          ),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${essay.length}/${_written!.limit}자',
                      style: AppText.caption.copyWith(
                        color: essay.length > _written!.limit
                            ? AppColors.red
                            : AppColors.greenDark,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: essay.text));
                      showToast(context, '자기소개서를 복사했어요');
                    },
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('전체 복사'),
                  ),
                  TextButton.icon(
                    onPressed: _unsaved
                        ? () {
                            final id = _save();
                            if (id == null) return;
                            showToast(
                              context,
                              '자기소개서를 저장했어요. 오른쪽 위 폴더에서 볼 수 있어요.',
                            );
                          }
                        : null,
                    icon: Icon(
                      _unsaved
                          ? Icons.bookmark_add_outlined
                          : Icons.bookmark_added,
                      size: 16,
                    ),
                    label: Text(_unsaved ? '저장' : '저장됨'),
                  ),
                ],
              ),
              if (essay.title.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(essay.title, style: AppText.bodyBold),
              ],
              const SizedBox(height: 8),
              SelectableText(
                essay.body,
                style: AppText.body.copyWith(height: 1.7),
              ),
              if (essay.usedIds.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final id in essay.usedIds)
                      TagBadge(
                        '근거 · ${titles[id] ?? id}',
                        tone: BadgeTone.gray,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        // AI 가 물어본 질문 — 답하면 숫자·역할이 들어간 글로 다시 써요
        if (essay.questions.isNotEmpty)
          AppCard(
            color: AppColors.soft,
            margin: const EdgeInsets.only(top: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '이걸 알려 주면 더 좋아져요',
                  style: AppText.bodyBold.copyWith(fontSize: 13),
                ),
                for (final q in essay.questions) ...[
                  const SizedBox(height: 10),
                  Text(
                    q,
                    style: AppText.small.copyWith(
                      fontSize: 12.5,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  LabeledField(controller: _answerOf(q), hint: '짧게 적어도 돼요'),
                ],
              ],
            ),
          ),
      ],
    ];
  }
}

class _StepHeader extends StatelessWidget {
  const _StepHeader({required this.step});
  final int step;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final (i, label) in _stepLabels.indexed) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: 1,
                color: i <= step ? AppColors.green : AppColors.line,
              ),
            ),
          Column(
            children: [
              CircleAvatar(
                radius: 12,
                backgroundColor: i <= step ? AppColors.green : AppColors.soft,
                child: Text(
                  '${i + 1}',
                  style: AppText.caption.copyWith(
                    color: i <= step ? AppColors.paper : AppColors.subtle,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: AppText.caption.copyWith(
                  color: i == step ? AppColors.ink : AppColors.subtle,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text, this.warn = false});
  final IconData icon;
  final String text;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final fg = warn ? AppColors.amber : AppColors.greenDark;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: fg),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: AppText.small.copyWith(fontSize: 12, color: fg),
          ),
        ),
      ],
    );
  }
}

class _MoveButton extends StatelessWidget {
  const _MoveButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onTap,
    icon: Icon(icon, size: 20),
    color: AppColors.muted,
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
    padding: EdgeInsets.zero,
  );
}

/// 부족한 경험을 바로 적는 창 → AI 가 STAR 로 정리해서 활동 기록에 저장
class _QuickRecordSheet extends StatefulWidget {
  const _QuickRecordSheet({this.gap});
  final ExperienceGap? gap;

  @override
  State<_QuickRecordSheet> createState() => _QuickRecordSheetState();
}

class _QuickRecordSheetState extends State<_QuickRecordSheet> {
  final _text = TextEditingController();
  bool _loading = false;
  String? _question;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _text.text.trim();
    if (text.length < 5) {
      setState(() => _error = '어떤 경험인지 조금만 더 적어 주세요.');
      return;
    }
    final state = context.read<AppState>();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await starService.makeStar(text);
      if (!mounted) return;
      if (r.needMoreInfo || r.star == null) {
        setState(() {
          _loading = false;
          _question = r.followUpQuestion ?? '무엇을 했는지 조금만 더 적어 주세요.';
        });
        return;
      }
      final now = DateTime.now();
      final first = text.split('\n').first;
      state.saveRecord(
        ActivityRecord(
          id: 'rec-${now.microsecondsSinceEpoch}',
          step: state.user.currentStep,
          title:
              r.title ?? (first.length > 24 ? first.substring(0, 24) : first),
          // YYYY-MM-DD (예: 2026-10-16)
          date:
              '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
          raw: text,
          star: r.star!,
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'AI가 정리하지 못했어요. 잠시 뒤 다시 눌러 주세요. ($e)';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final gap = widget.gap;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            gap == null ? '경험 추가하기' : '${gap.competency} 경험 기록하기',
            style: AppText.h2.copyWith(fontSize: 16),
          ),
          const SizedBox(height: 4),
          Text(
            gap?.message ?? '자소서에 쓰고 싶은 경험을 편하게 적어 주세요.',
            style: AppText.small,
          ),
          if (_question != null) ...[
            const SizedBox(height: 10),
            _Note(icon: Icons.help_outline, text: 'AI가 궁금해해요: $_question'),
          ],
          const SizedBox(height: 12),
          LabeledField(
            controller: _text,
            hint: '예) 4명이 팀으로 공모전에 나가 내가 화면 설계를 맡음. 30팀 중 3등.',
            maxLines: 5,
          ),
          ErrorText(_error),
          const SizedBox(height: 12),
          AppButton(
            label: _loading ? 'AI가 정리하는 중…' : 'AI로 정리해서 추가',
            onPressed: _loading ? null : _save,
          ),
        ],
      ),
    );
  }
}

class _MiniPill extends StatelessWidget {
  const _MiniPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.outlined = false,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.greenLight : AppColors.soft,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: outlined
              ? Border.all(
                  color: selected ? AppColors.green : Colors.black26,
                  width: 1,
                )
              : null,
        ),
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.fade,
          style: AppText.small.copyWith(
            fontSize: 13,
            color: selected ? AppColors.greenDark : AppColors.muted,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
