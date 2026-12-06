// 홈 준비도 "자세히 보기": 기준(관심기업 공고 / 러프 기준) · 지원 자격 · 항목별 점수, 부족한 점, 반영된 근거, 계산 방법
// 판단 기준 정리: docs/readiness-criteria.md

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../router/main_tabs.dart';
import '../../router/routes.dart';
import '../../services/readiness_service.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/home/readiness_card.dart';

class ReadinessDetailScreen extends StatefulWidget {
  const ReadinessDetailScreen({super.key});

  @override
  State<ReadinessDetailScreen> createState() => _ReadinessDetailScreenState();
}

class _ReadinessDetailScreenState extends State<ReadinessDetailScreen> {
  // 러프 기준 안내를 X 로 닫았는지. 이 화면이 열려 있는 동안만 기억하고, 나갔다 들어오면 다시 뜹니다.
  bool _basisClosed = false;

  @override
  Widget build(BuildContext context) {
    final r = context.watch<AppState>().readiness;
    final weakest = r.weakest.area;
    // 부족한 항목이 위로 오도록: 채우면 많이 오르는 순
    final areas = [...r.shownAreas]..sort((a, b) => b.gain.compareTo(a.gain));

    return Scaffold(
      appBar: AppBar(title: const Text('준비도 자세히 보기')),
      body: ListView(
  padding: const EdgeInsets.only(top: 20),
  children: [
    // 기존 내용: 좌우 여백 유지
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('준비도 ${r.score}점 · ${r.levelLabel}', style: AppText.h2),
          const SizedBox(height: 4),
          Text(
            '기준: ${r.target.label} · ${r.source == ReadinessSource.ai ? 'AI 판단' : '기본 계산'}',
            style: AppText.caption,
          ),
          if (r.summary != null) ...[
            const SizedBox(height: 8),
            Text(r.summary!, style: AppText.small),
          ],
          const SizedBox(height: 16),
          _BasisCard(
            result: r,
            closed: _basisClosed,
            onClose: () => setState(() => _basisClosed = true),
          ),
          for (var i = 0; i < areas.length; i++)
            _AreaDetail(
              key: ValueKey(areas[i].area),
              area: areas[i],
              highlight: areas[i].area == weakest,
              initiallyExpanded: i == 0,
            ),
        ],
      ),
    ),

    // 구분선: 화면 가로 전체
    const SizedBox(height: 40),
    const Divider(
      height: 1,
      thickness: 1,
      color: AppColors.line,
    ),

    // 회색 배경: 화면 가로 전체
    // 회색 배경: 화면 가로 전체
    Container(
      width: double.infinity,
      color: AppColors.soft,
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        MediaQuery.paddingOf(context).bottom +
            (MediaQuery.sizeOf(context).height * 0.04).clamp(24.0, 48.0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('준비도는 이렇게 계산해요'),
          const SizedBox(height: 8),
          _HowItWorks(result: r),
        ],
      ),
    ),
  ],
),
    );
  }
}

/// 어떤 기준으로 봤는지: 관심기업 공고(크롤링) 또는 러프 기준. 지원 자격(학력 등)도 여기서 먼저 보여 줘요.
class _BasisCard extends StatelessWidget {
  const _BasisCard({
    required this.result,
    required this.closed,
    required this.onClose,
  });
  final ReadinessResult result;

  /// 러프 기준 안내를 X 로 닫았는지 (공고 기준일 때는 쓰지 않음)
  final bool closed;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final t = result.target;
    final p = t.posting;
    if (p == null && closed) return const SizedBox.shrink();
    return AppCard(
      color: p == null ? AppColors.soft : AppColors.greenLight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            TagBadge(p == null ? '러프 기준' : '관심기업 공고 기준', tone: p == null ? BadgeTone.gray : BadgeTone.green),
            const Spacer(),
            if (p != null)
              Text('${p.source} · ${p.fetchedAt}', style: AppText.caption)
            else
              InkWell(
                onTap: onClose,
                borderRadius: BorderRadius.circular(12),
                child: const Padding(
                  padding: EdgeInsets.all(2),
                  child: Icon(Icons.close, size: 18, color: AppColors.muted),
                ),
              ),
          ]),
          const SizedBox(height: 8),
          if (p != null) ...[
            Text('${p.company}${p.job.isEmpty ? '' : ' ${p.job}'} 공고 ${p.postingCount}건을 모아 정한 기준이에요.', style: AppText.small),
            const SizedBox(height: 6),
            _Bullet('학력: ${p.education?.label ?? '공고에 없음'}'),
            _Bullet('학점: ${p.minGpa == null ? '기준 거의 없음' : '${p.minGpa} / 4.5 이상'}'),
            _Bullet('어학: ${p.minEnglish != null ? '토익 환산 ${p.minEnglish}점 이상' : (p.englishPreferred ? '우대만 있음' : '기준 거의 없음')}'),
            if (p.certificates.isNotEmpty) _Bullet('자격증: ${p.certificates.join(', ')}'),
            if (p.skills.isNotEmpty) _Bullet('자주 나온 기술·직무: ${p.skills.take(8).join(', ')}'),
            if (p.experiences.isNotEmpty) _Bullet('원하는 관련 경험: ${p.experiences.take(4).join(' / ')}'),
            if (p.experienceRates.isNotEmpty) _Bullet('경험 종류: ${p.experienceRateLabel}'),
            _Bullet('포트폴리오 언급 ${(p.portfolioRate * 100).round()}% · 협업 언급 ${(p.teamworkRate * 100).round()}%'),
            const SizedBox(height: 6),
            GestureDetector(
              onTap: () {
                context.read<MainTabs>().go(MainTab.step, step: 4);
                Navigator.popUntil(context, (r) => r.settings.name == Routes.main || r.isFirst);
              },
              child: Text('STEP 4에서 이 회사 공고 보기 ›', style: AppText.caption.copyWith(color: AppColors.greenDark)),
            ),
          ] else ...[
            Text(
              t.companyName == null
                  ? '관심기업을 정하면 그 회사 실제 공고 기준으로 볼 수 있어요. 지금은 ${t.companyType ?? '기업 유형 고민 중'} · ${t.field ?? '분야 탐색 중'}의 일반적인 신입 기준(앱 기준값)이에요.'
                  : '${t.companyName} 공고를 아직 못 가져와서 ${t.companyType ?? '기업 유형 고민 중'} · ${t.field ?? '분야 탐색 중'}의 일반적인 신입 기준(앱 기준값)으로 봤어요.',
              style: AppText.small,
            ),
            const SizedBox(height: 8),
            if (t.companyName == null)
              GestureDetector(
                onTap: () => Navigator.pushNamed(context, Routes.diagnosisEdit),
                child: Text('관심기업 정하기 ›', style: AppText.caption.copyWith(color: AppColors.greenDark)),
              )
            else
              _RequestRow(company: t.companyName!, status: state.crawlRequestStatus, canRequest: state.signedInToServer),
          ],
          if (result.eligibility.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('먼저 확인할 것', style: AppText.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.red)),
            const SizedBox(height: 4),
            for (final e in result.eligibility) _Bullet(e.replaceFirst(eligibilityBlockMark, '')),
          ],
        ],
      ),
    );
  }
}

/// 러프 기준일 때: 관심기업 공고 기준 요청
class _RequestRow extends StatelessWidget {
  const _RequestRow({required this.company, required this.status, required this.canRequest});
  final String company;
  final String? status;
  final bool canRequest;

  @override
  Widget build(BuildContext context) {
    final text = switch (status) {
      'pending' => '$company 공고 기준을 요청했어요. 팀이 공고를 모으면 자동으로 공고 기준으로 바뀌어요.',
      'not_found' => '$company 공고를 찾지 못했어요. 회사 이름을 정확히 적었는지 확인해 주세요.',
      'error' => '공고를 모으다 문제가 생겼어요. 다시 요청해 주세요.',
      _ => null,
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (text != null) Text(text, style: AppText.caption),
      if (status != 'pending' && canRequest)
        TextButton.icon(
          onPressed: () async {
            final state = context.read<AppState>();
            final err = await state.requestTargetCriteria();
            if (context.mounted) showToast(context, err ?? '$company 공고 기준을 요청했어요');
          },
          icon: const Icon(Icons.travel_explore, size: 18),
          label: Text('$company 공고 기준 가져오기'),
        ),
      if (!canRequest) Text('서버에 로그인하면 이 회사 공고 기준을 요청할 수 있어요.', style: AppText.caption),
    ]);
  }
}

/// 역량 한 개: 이름 · 상태 · 점수 · 비중까지는 그대로 보이고,
/// 그 밑에 "| 할 일" 토글(옛 버튼 내용)을 눌러야 부족한 점 · 반영된 근거 등이 펼쳐집니다.
/// 맨 위 역량만 처음에 열려 있어요.
class _AreaDetail extends StatefulWidget {
  const _AreaDetail({
    super.key,
    required this.area,
    required this.highlight,
    this.initiallyExpanded = false,
  });

  final AreaResult area;
  final bool highlight;
  final bool initiallyExpanded;

  @override
  State<_AreaDetail> createState() => _AreaDetailState();
}

class _AreaDetailState extends State<_AreaDetail> {
  late bool _open = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final area = widget.area;
    final highlight = widget.highlight;

    return AppCard(
      color: highlight ? AppColors.greenLight : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(area.label, style: AppText.bodyBold),
              const SizedBox(width: 6),
              TagBadge(areaStatusLabel[area.status]!, tone: toneOf(area.status)),
              if (highlight) ...[
                const SizedBox(width: 6),
                const TagBadge('가장 먼저', tone: BadgeTone.dark),
              ],
              const Spacer(),
              Text('${area.score}점', style: AppText.bodyBold.copyWith(color: AppColors.greenDark)),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '비중 ${(area.weight * 100).round()}% · 채우면 준비도 +${area.gain}점',
            style: AppText.caption,
          ),
          const SizedBox(height: 10),
          // 토글: 왼쪽 세로 막대(|) + 할 일 문구 + 펼침 화살표
          InkWell(
            onTap: () => setState(() => _open = !_open),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
              decoration: const BoxDecoration(
                border: Border(left: BorderSide(color: AppColors.green, width: 3)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      area.nextAction,
                      style: AppText.bodyBold.copyWith(fontSize: 13.5, height: 1.35),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    _open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                    size: 22,
                    color: AppColors.subtle,
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: _open ? _buildDetail(context, area) : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  Widget _buildDetail(BuildContext context, AreaResult area) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('부족한 점', style: AppText.caption.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          if (area.gaps.isEmpty)
            Text('부족한 점이 없어요.', style: AppText.small)
          else
            for (final g in area.gaps) _Bullet(g),
          const SizedBox(height: 8),
          Text('반영된 근거', style: AppText.caption.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          if (area.evidence.isEmpty)
            Text('아직 없어요.', style: AppText.small)
          else
            for (final e in area.evidence) _Bullet('${e.title} (${e.kind})'),
          const SizedBox(height: 8),
          Text(area.howScored, style: AppText.caption.copyWith(fontSize: 11)),
          const SizedBox(height: 8),
          // 옛 버튼이 하던 일(입력하러 가기)은 여기로 옮겼어요.
          InkWell(
            onTap: () => _goFill(context, area.area),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                '이 항목 채우러 가기 ›',
                style: AppText.caption.copyWith(
                  color: AppColors.greenDark,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _goFill(BuildContext context, ReadinessArea a) {
    switch (a) {
      case ReadinessArea.portfolio:
        Navigator.pushNamed(context, Routes.recordList);
      case ReadinessArea.grades:
      case ReadinessArea.language:
      case ReadinessArea.certificate:
        Navigator.pushNamed(context, Routes.profile);
      case ReadinessArea.jobSkill:
        // 홈으로 돌아가 아래 추천 활동에서 고르게 합니다.
        Navigator.pop(context);
    }
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('·  ', style: AppText.small),
            Expanded(child: Text(text, style: AppText.small.copyWith(fontSize: 12.5))),
          ],
        ),
      );
}

class _HowItWorks extends StatelessWidget {
  const _HowItWorks({required this.result});
  final ReadinessResult result;

  @override
  Widget build(BuildContext context) {
    final t = result.target;
    final weights = result.shownAreas.map((a) => '${a.label} ${(a.weight * 100).round()}%').join(' · ');
    final lines = [
      if (result.source == ReadinessSource.ai)
        'AI가 활동 기록·성적·어학·자격증·진단 답을 보고 항목 점수와 준비도를 판단해요. 비중도 AI가 목표 회사·직무가 실제로 무엇을 보는지에 맞춰 정해요. (자격증을 거의 안 보는 곳은 자격증 칸이 사라져요)',
      '준비도 = 항목 점수 × 비중을 모두 더한 값이에요. 80점 이상 "지원해 볼 만해요", 60~79점 "거의 다 왔어요", 60점 미만 "준비 중".',
      '지금 비중: $weights (${t.label} 기준)',
      '항목 점수는 근거로 매겨요. 첨부·수료증이 있으면 1.0, 숫자로 된 결과가 있으면 0.6, 기록만 있으면 0.3. 100점은 신입 합격자 수준이라 처음엔 낮게 나와요.',
      '항목 배지: 80점 이상 충족, 40~79점 일부, 40점 미만 부족.',
      '"지금 채우면 좋은 것"은 채웠을 때 준비도가 가장 많이 오르는 항목이에요. 단, 생활 리듬이나 사람 만나기 단계라면 그 단계에 맞는 일부터 추천해요.',
      t.fromPosting
          ? '기준: ${t.basisLabel}. 공고에 적힌 학점·어학·자격증·기술을 목표로 쓰고, 공고가 거의 언급하지 않는 항목은 비중을 낮춰요.'
          : '기준: 러프 기준(${t.companyType ?? '기업 유형 고민 중'} · ${t.field ?? '분야 탐색 중'}). 관심기업 공고를 가져오면 그 공고 기준으로 바뀌어요.',
      t.posting?.minGpa != null
          ? '목표 학점: 공고 필수 학점 ${t.gpa45} / 4.5.'
          : '목표 학점: ${t.companyType ?? '고민 중'} 기준 ${t.gpa45} / 4.5. (2025 상반기 공채 지원자 평균 학점 3.68 · 자소설닷컴)',
      t.posting?.minEnglish != null
          ? '어학: 공고 필수 기준(토익 환산 ${t.toeicCutoff}점)을 넘으면 70점부터, ${t.toeic}점이면 100점.'
          : '어학: 서류 커트라인(토익 약 ${t.toeicCutoff}점)을 넘으면 70점부터, 토익 ${t.toeic}점이면 100점. OPIc·토익스피킹은 토익 점수로 대략 바꿔서 봐요. 실제 커트라인은 회사 공고마다 달라요.',
      '지금 상황(하루 상태·하루에 낼 수 있는 시간)은 점수에 넣지 않아요. 대신 "지금 할 일"을 그 상황에 맞는 크기로 줄여서 보여 줘요.',
      '자격증: 목표 회사·직무에서 많이 보는 자격증 1개당 50점, 다른 자격증은 1개당 15점(최대 30점).',
      '직무 역량 비중을 가장 크게 둔 이유: 기업 74.6%가 신입 채용에서 "직무 관련 업무 경험"을 가장 중요하게 봐요. (경총 2024 신규채용 실태조사)',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final l in lines) _Bullet(l)],
    );
  }
}
