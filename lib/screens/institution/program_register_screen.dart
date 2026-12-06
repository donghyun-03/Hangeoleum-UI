// 활동 추가하기 (활동제공자) — 활동제공자 화면 · STEP 3·4 의 '글쓰기' 버튼 · 전체 메뉴에서 진입
// STEP 3: 프로그램(교육·공모전·대외활동) / STEP 4: 채용 공고 — 크롤링한 공고(JobPostings)와 같은 칸
//   (회사 · 직무 · 고용 형태 · 경력 · 학력 · 요건[학점 · 어학 · 자격증 · 기술 · 관련 경험 · 포트폴리오])
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

const _kindsByStep = {
  3: [OpportunityKind.bootcamp, OpportunityKind.contest, OpportunityKind.activity, OpportunityKind.education],
  4: [OpportunityKind.job],
};

// STEP 4 고르는 값 (사람인 공고에 나오는 표기와 같게)
const _employments = ['정규직', '계약직', '인턴', '파견직', '프리랜서'];
const _careers = ['신입', '경력', '신입·경력', '경력무관'];
const _educations = ['학력무관', '고졸 이상', '초대졸 이상', '대졸 이상', '석사 이상'];

/// '파이썬, SQL ,엑셀' → ['파이썬', 'SQL', '엑셀']
List<String> _list(String v) => [
      for (final x in v.split(RegExp(r'[,，\n]')))
        if (x.trim().isNotEmpty) x.trim(),
    ];

class ProgramRegisterScreen extends StatefulWidget {
  const ProgramRegisterScreen({super.key, this.editing});

  /// 있으면 그 활동을 고쳐요 (내가 등록한 활동만). STEP 은 못 바꿔요
  final Program? editing;

  @override
  State<ProgramRegisterScreen> createState() => _ProgramRegisterScreenState();
}

class _ProgramRegisterScreenState extends State<ProgramRegisterScreen> {
  int _step = 3;
  OpportunityKind _kind = OpportunityKind.bootcamp;
  String? _error;
  late final Map<String, TextEditingController> _f = {
    for (final k in [
      'title', 'org', 'region', 'capacity', 'deadline', 'startDate', 'endDate', 'target', 'desc', 'link',
      // STEP 4
      'job', 'minGpa', 'englishExam', 'englishScore', 'certificates', 'skills', 'experiences',
    ])
      k: TextEditingController(),
  };
  String _employment = _employments.first;
  String _career = _careers.first;
  String _education = _educations.first;
  bool _portfolio = false;

  bool get _job => _step == 4;

  bool get _edit => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final p = widget.editing;
    if (p == null) {
      final user = context.read<AppState>().user;
      if (user.role == UserRole.institution) _f['org']!.text = user.name;
      return;
    }
    // 고치기: 등록한 값 채우기
    _step = p.step;
    _kind = p.kind;
    for (final (k, v) in [
      ('title', p.title), ('org', p.org), ('region', p.region), ('capacity', p.capacity),
      ('deadline', p.deadline), ('startDate', p.startDate), ('endDate', p.endDate), ('target', p.target),
      ('desc', p.desc), ('link', p.link), ('job', p.job), ('minGpa', p.minGpa?.toString() ?? ''),
      ('englishExam', p.englishExam), ('englishScore', p.englishScore),
      ('certificates', p.certificates.join(', ')), ('skills', p.skills.join(', ')),
      ('experiences', p.experiences.join(', ')),
    ]) {
      _f[k]!.text = v;
    }
    if (_employments.contains(p.employment)) _employment = p.employment;
    if (_careers.contains(p.career)) _career = p.career;
    if (_educations.contains(p.education)) _education = p.education;
    _portfolio = p.portfolio;
  }

  @override
  void dispose() {
    for (final c in _f.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _v(String k) => _f[k]!.text.trim();

  void _submit() {
    String? err;
    final gpa = _v('minGpa').isEmpty ? null : double.tryParse(_v('minGpa'));
    if (_v('title').isEmpty) {
      err = _job ? '공고 제목을 입력해 주세요.' : '활동 이름을 입력해 주세요.';
    } else if (_v('org').isEmpty) {
      err = _job ? '회사명을 입력해 주세요.' : '기관명을 입력해 주세요.';
    } else if (_job && _v('job').isEmpty) {
      err = '모집 직무를 입력해 주세요.';
    } else if (_job && _v('minGpa').isNotEmpty && (gpa == null || gpa <= 0 || gpa > 4.5)) {
      err = '최소 학점은 4.5 만점 기준 숫자로 입력해 주세요. (예: 3.0)';
    } else if (normalizeDate(_v('deadline')) == null) {
      err = '마감일을 확인해 주세요. (예: 20261231)';
    } else if (!_job && _v('startDate').isNotEmpty && normalizeDate(_v('startDate')) == null) {
      err = '진행 시작일을 확인해 주세요. (예: 20261231)';
    } else if (!_job && _v('endDate').isNotEmpty && normalizeDate(_v('endDate')) == null) {
      err = '진행 종료일을 확인해 주세요. (예: 20261231)';
    } else if (_v('link').isNotEmpty && !RegExp(r'^https?://.+\..+').hasMatch(_v('link'))) {
      err = '신청 링크를 확인해 주세요.';
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    // 검수 없이 바로 STEP 3·4 목록에 보여요 (관리자 기능은 만들지 않기로 함)
    final state = context.read<AppState>();
    String date(String k) => normalizeDate(_v(k)) ?? '';
    final program = Program(
          id: widget.editing?.id ?? 'pg-${DateTime.now().microsecondsSinceEpoch}',
          step: _step,
          kind: _kind,
          title: _v('title'),
          org: _v('org'),
          region: _v('region'),
          capacity: _v('capacity'),
          deadline: date('deadline'),
          startDate: _job ? '' : date('startDate'),
          endDate: _job ? '' : date('endDate'),
          target: _job ? '' : _v('target'),
          desc: _v('desc'),
          link: _v('link'),
          ownerUid: widget.editing?.ownerUid ?? state.user.id,
          job: _job ? _v('job') : '',
          employment: _job ? _employment : '',
          career: _job ? _career : '',
          education: _job ? _education : '',
          minGpa: _job ? gpa : null,
          englishExam: _job ? _v('englishExam') : '',
          englishScore: _job ? _v('englishScore') : '',
          certificates: _job ? _list(_v('certificates')) : const [],
          skills: _job ? _list(_v('skills')) : const [],
          experiences: _job ? _list(_v('experiences')) : const [],
          portfolio: _job && _portfolio,
        );
    if (_edit) {
      state.updateProgram(program);
      showToast(context, '활동을 수정했어요');
    } else {
      state.addProgram(program);
      showToast(context, '활동을 등록했어요. STEP $_step 목록에 바로 보여요');
    }
    Navigator.pop(context);
  }

  Widget _row(Widget a, Widget b) => Row(children: [Expanded(child: a), const SizedBox(width: 10), Expanded(child: b)]);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_edit ? '활동 수정하기' : '활동 추가하기')),
      bottomNavigationBar: BottomBar(
        child: AppButton(key: const ValueKey('program-submit'), label: _edit ? '수정하기' : '등록하기', onPressed: _submit),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const SectionTitle('노출할 단계'),
          if (_edit)
            // 고칠 때는 STEP 을 못 바꿔요 (STEP 4 는 공고 칸이 달라서)
            Text('STEP ${_step == 3 ? '3 · 도전' : '4 · 취업'} (등록한 뒤에는 바꿀 수 없어요)', style: AppText.small)
          else
            Segmented<int>(
              value: _step,
              onChanged: (v) => setState(() {
                _step = v;
                _kind = _kindsByStep[v]!.first;
              }),
              options: const [(3, 'STEP 3 · 도전'), (4, 'STEP 4 · 취업')],
            ),
          const SectionTitle('유형'),
          ChipWrap(children: [
            for (final k in _kindsByStep[_step]!)
              SelectChip(label: kindLabel[k]!, selected: _kind == k, onTap: () => setState(() => _kind = k)),
          ]),
          const SectionTitle('기본 정보'),
          LabeledField(
            label: _job ? '공고 제목' : '활동 이름',
            hint: _job ? '예) 2027 신입 백엔드 개발자 채용' : '예) 데이터 분석 입문 부트캠프',
            controller: _f['title'],
          ),
          const SizedBox(height: 12),
          LabeledField(label: _job ? '회사명' : '기관명', controller: _f['org']),
          if (_job) ...[
            const SizedBox(height: 12),
            LabeledField(label: '모집 직무', hint: '예) 백엔드 개발, 회계, 사무 보조', controller: _f['job']),
            const SectionTitle('고용 형태'),
            ChipWrap(children: [
              for (final e in _employments)
                SelectChip(label: e, selected: _employment == e, onTap: () => setState(() => _employment = e)),
            ]),
            const SectionTitle('경력'),
            ChipWrap(children: [
              for (final c in _careers)
                SelectChip(label: c, selected: _career == c, onTap: () => setState(() => _career = c)),
            ]),
            const SectionTitle('학력'),
            ChipWrap(children: [
              for (final e in _educations)
                SelectChip(label: e, selected: _education == e, onTap: () => setState(() => _education = e)),
            ]),
            const SizedBox(height: 12),
          ] else
            const SizedBox(height: 12),
          _row(
            LabeledField(label: _job ? '근무 지역' : '지역', hint: '서울 / 온라인', controller: _f['region']),
            LabeledField(label: '모집 인원', hint: '예) 20명', controller: _f['capacity']),
          ),
          const SizedBox(height: 12),
          LabeledField(
            label: _job ? '지원 마감일' : '모집 마감일',
            hint: '20261231',
            controller: _f['deadline'],
            keyboardType: TextInputType.number,
            inputFormatters: const [DateDigitsFormatter()],
          ),
          if (!_job) ...[
            const SizedBox(height: 12),
            _row(
              LabeledField(label: '진행 시작', hint: '20261231', controller: _f['startDate'], keyboardType: TextInputType.number,
            inputFormatters: const [DateDigitsFormatter()]),
              LabeledField(label: '진행 종료', hint: '20261231', controller: _f['endDate'], keyboardType: TextInputType.number,
            inputFormatters: const [DateDigitsFormatter()]),
            ),
            const SizedBox(height: 12),
            LabeledField(label: '지원 대상', hint: '예) 만 19-34세 미취업 청년', controller: _f['target']),
          ],
          if (_job) ...[
            const SectionTitle('자격 요건 (선택)'),
            Text('적은 요건은 준비도·추천·AI 자기소개서에 그대로 쓰여요. 여러 개는 쉼표로 나눠 주세요.', style: AppText.caption),
            const SizedBox(height: 10),
            LabeledField(label: '기술', hint: '예) Java, Spring, SQL', controller: _f['skills']),
            const SizedBox(height: 12),
            LabeledField(label: '자격증', hint: '예) 정보처리기사, 컴퓨터활용능력 1급', controller: _f['certificates']),
            const SizedBox(height: 12),
            LabeledField(label: '관련 경험', hint: '예) 웹 서비스 개발 프로젝트 경험, 인턴 경험', controller: _f['experiences']),
            const SizedBox(height: 12),
            _row(
              LabeledField(label: '최소 학점 (4.5 만점)', hint: '예) 3.0', controller: _f['minGpa'], keyboardType: TextInputType.number),
              const SizedBox.shrink(),
            ),
            const SizedBox(height: 12),
            _row(
              LabeledField(label: '어학 시험', hint: '예) TOEIC', controller: _f['englishExam']),
              LabeledField(label: '점수 (이상)', hint: '예) 750', controller: _f['englishScore']),
            ),
            const SizedBox(height: 6),
            InkWell(
              onTap: () => setState(() => _portfolio = !_portfolio),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Icon(_portfolio ? Icons.check_box : Icons.check_box_outline_blank,
                      size: 18, color: _portfolio ? AppColors.green : AppColors.subtle),
                  const SizedBox(width: 6),
                  Text('포트폴리오·깃허브 제출', style: AppText.small.copyWith(fontSize: 13)),
                ]),
              ),
            ),
          ],
          const SectionTitle('설명'),
          LabeledField(
            label: '상세 설명',
            hint: _job ? '주요 업무, 근무 조건, 전형 절차 등을 적어 주세요' : '프로그램 내용, 일정, 혜택 등을 적어 주세요',
            controller: _f['desc'],
            maxLines: 5,
          ),
          const SizedBox(height: 12),
          LabeledField(
            label: _job ? '지원 링크 (선택)' : '신청 링크 (선택)',
            hint: 'https://',
            controller: _f['link'],
            keyboardType: TextInputType.url,
          ),
          const TodoBox('날짜 입력은 showDatePicker 로, 포스터 이미지 첨부 추가'),
          ErrorText(_error),
          const SizedBox(height: 8),
          Text('등록하면 바로 STEP ${_step == 3 ? '3 · 도전' : '4 · 취업'} 목록에 보여요.', style: AppText.caption),
        ],
      ),
    );
  }
}
