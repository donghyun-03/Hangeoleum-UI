// STEP 4 · 취업 — 내 경험 요약 + 채용 공고 (북마크로 스크랩)
// 검색창 + 필터 (STEP 3 과 같은 형태). 필터: 지역 · 고용형태 · 경력 · 직무
// 오른쪽 위 '지원현황' 버튼은 step_screen.dart 에 있습니다.
// 공고: 서버(Firestore JobPostings, 사람인 크롤링)에 공고가 있으면 그걸, 없으면 샘플을 보여 줘요. (AppState._loadShared)
// 추천순이면 내 관심기업 공고를 맨 위에 둡니다.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../models/posting_criteria.dart';
import '../../router/routes.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/filter_panel.dart';
import '../../widgets/opportunity_card.dart';
import 'step_sort.dart';

/// 지금 STEP 4 공고 (크롤링 공고를 불러오면 바뀌므로 매번 다시 봅니다)
List<Opportunity> _currentJobs() =>
    mockOpportunities.where((o) => o.step == 4).toList();

List<FilterGroup> _groupsOf(List<Opportunity> jobs) => [
  FilterGroup(
    'region',
    '지역',
    {'서울', '경기', '인천', '온라인', for (final j in jobs) j.region}.toList(),
  ),
  FilterGroup(
    'employment',
    '고용형태',
    {'정규직', '계약직', '인턴', for (final j in jobs) ?j.employment}.toList(),
  ),
  FilterGroup(
    'career',
    '경력',
    {'신입', '경력무관', for (final j in jobs) ?j.career}.toList(),
  ),
  FilterGroup('field', '직무', {for (final j in jobs) j.field}.toList()),
];

class Step4Job extends StatefulWidget {
  const Step4Job({super.key, required this.sort});
  final StepSort sort;

  @override
  State<Step4Job> createState() => _Step4JobState();
}

class _Step4JobState extends State<Step4Job> {
  final _search = TextEditingController();
  final _filter = FilterSelection(_groupsOf(const []));
  bool _open = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final myId = state.user.id;
    final missions = state.doneMissionsOf(myId);
    final records = state.recordsOf(myId);
    final essays = state.essays;

    final jobs = _currentJobs();
    final groups = _groupsOf(jobs);
    final company = state.effectiveDiagnosis.targetCompanyName;
    final q = _search.text.trim();
    final sorted = sortOpportunities(
      jobs
          .where(
            (j) => q.isEmpty || '${j.title} ${j.org} ${j.field}'.contains(q),
          )
          .where(
            (j) =>
                _filter.matches('region', [j.region]) &&
                _filter.matches('employment', [j.employment]) &&
                _filter.matches('career', [j.career]) &&
                _filter.matches('field', [j.field]),
          )
          .toList(),
      widget.sort,
    );
    // 추천순: 내 관심기업 공고 → 내 관심 분야 신입 공고(피드) → 나머지
    bool mine(Opportunity o) =>
        company != null && sameCompany(o.company ?? o.org, company);
    final interests = state.user.interests.toSet();
    bool myField(Opportunity o) => interests.contains(o.field);
    final list = widget.sort == StepSort.recommend
        ? [
            ...sorted.where(mine),
            ...sorted.where((o) => !mine(o) && myField(o)),
            ...sorted.where((o) => !mine(o) && !myField(o)),
          ]
        : sorted;
    final mineCount = list.where(mine).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              _StatButton(
                n: missions.length,
                label: '완료한 활동',
                onTap: () => AppNav.toMemberActivity(context, myId),
              ),
              _StatButton(
                n: records.length,
                label: '포트폴리오',
                onTap: () => AppNav.toMemberActivity(context, myId, tab: 1),
              ),
              _StatButton(
                n: essays.length,
                label: '자기소개서',
                onTap: () => AppNav.toMemberActivity(context, myId, tab: 2),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),

        // 검색창 + 필터 (STEP 3 과 같은 형태)
        SearchField(
          controller: _search,
          hint: '회사명, 직무로 검색',
          onChanged: (_) => setState(() {}),
          onFilter: () => setState(() => _open = !_open),
          filterCount: _filter.count,
          filterOpen: _open,
        ),
        if (_open)
          FilterPanel(
            groups: groups,
            selection: _filter,
            resultCount: list.length,
            onChanged: () => setState(() {}),
            onClose: () => setState(() => _open = false),
          )
        else
          ActiveFilterChips(
            groups: groups,
            selection: _filter,
            onChanged: () => setState(() {}),
          ),
        const SizedBox(height: 12),
        Text(
          '채용 공고 ${list.length}건${mineCount > 0 ? ' · 관심기업($company) $mineCount건' : ''}',
          style: AppText.bodyBold.copyWith(fontSize: 12.5),
        ),
        const SizedBox(height: 2),
        Text(
          state.jobPostingsFromServer
              ? '채용 사이트에서 모은 공고예요. 지원은 원문에서 해요.'
              : '샘플 공고예요. 서버에 공고를 올리면 실제 공고로 바뀌어요.',
          style: AppText.caption,
        ),
        const SizedBox(height: 8),
        if (list.isEmpty)
          const EmptyState(
            icon: Icons.search_off,
            title: '조건에 맞는 공고가 없어요',
            desc: '검색어나 필터를 줄여 보세요.',
          ),
        for (final o in list)
          OpportunityCard(
            o: o,
            onTap: () => AppNav.toProgramDetail(context, o.id),
          ),
      ],
    );
  }
}

class _StatButton extends StatelessWidget {
  const _StatButton({required this.n, required this.label, this.onTap});
  final int n;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              Text('$n', style: AppText.h2.copyWith(color: AppColors.green)),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: AppText.caption.copyWith(fontSize: 11)),
                  if (onTap != null)
                    const Icon(
                      Icons.chevron_right,
                      size: 13,
                      color: AppColors.subtle,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
