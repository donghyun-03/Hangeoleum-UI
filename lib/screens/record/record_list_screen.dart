// 활동 기록 화면 — 1탭 포트폴리오(완료한 활동 카드 + 활동 없이 쓴 기록, portfolio_section.dart) · 2탭 자기소개서
// + → 기록 작성 / 카드 → 그 활동의 기록(STAR, 수정은 연필) / 리포트 / 카드의 눈 표시 → 다른 사람에게 공개·비공개
// 검색창: 활동 이름 · 기록 제목 · 원문 · STAR 내용으로 찾기
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../router/routes.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../models/portfolio.dart';
import 'portfolio_section.dart';
import 'record_report_screen.dart';
import 'essay_screen.dart';
import 'saved_essays_screen.dart';

class RecordListScreen extends StatefulWidget {
  const RecordListScreen({super.key, this.scrollController});

  final ScrollController? scrollController;

  @override
  State<RecordListScreen> createState() => _RecordListScreenState();
}

class _RecordListScreenState extends State<RecordListScreen>
    with SingleTickerProviderStateMixin {
  final _search = TextEditingController();
  int? _step; // 포트폴리오 STEP 분류 (null = 전체)
  late final TabController _tabController =
      TabController(length: 2, vsync: this)..addListener(() {
        if (!_tabController.indexIsChanging) setState(() {});
      });

  @override
  void dispose() {
    _tabController.dispose();
    _search.dispose();
    super.dispose();
  }

  /// 제목 · 원문 · STAR 에 검색어가 들어 있는지
  static bool _matches(ActivityRecord r, String q) => [
    r.title,
    r.raw,
    r.star.s,
    r.star.t,
    r.star.a,
    r.star.r,
  ].any((t) => t.toLowerCase().contains(q));

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final items = state.portfolioOf(state.user.id);
    final q = _search.text.trim().toLowerCase();
    final searched = q.isEmpty
        ? items
        : items
              .where((it) => it.title.toLowerCase().contains(q) || it.records.any((r) => _matches(r, q)))
              .toList();
    int count(int step) => searched.where((it) => it.step == step).length;
    final shown = _step == null ? searched : searched.where((it) => it.step == _step).toList();
    final isPortfolioTab = _tabController.index == 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('활동 기록'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const RecordReportScreen(),
                ),
              ),
              style: TextButton.styleFrom(
                backgroundColor: AppColors.greenLight,
                foregroundColor: AppColors.greenDark,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
              ),
              icon: const Icon(Icons.description_outlined, size: 16),
              label: const Text(
                '리포트',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
            ),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppColors.ink,
          unselectedLabelColor: AppColors.muted,
          labelStyle: AppText.bodyBold.copyWith(fontSize: 14),
          unselectedLabelStyle: AppText.body.copyWith(fontSize: 14),
          indicatorColor: AppColors.greenDark,
          indicatorWeight: 2.5,
          indicatorSize: TabBarIndicatorSize.tab,
          tabs: const [
            Tab(text: '포트폴리오'),
            Tab(text: '자기소개서'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // 1탭: 포트폴리오 — 완료한 활동이 모두 카드로 (기록을 안 써도 남아요), 누르면 그 활동의 기록
          Stack(
            children: [
              items.isEmpty
                  ? const EmptyState(
                      icon: Icons.edit_note,
                      title: '아직 완료한 활동이나 기록이 없어요',
                      desc: '홈에서 활동을 완료하거나, + 를 눌러 오늘 한 일을 남겨 보세요.',
                    )
                  : ListView(
                      controller: widget.scrollController,
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 104),
                      children: [
                        SearchField(
                          controller: _search,
                          hint: '활동 이름이나 기록 내용으로 찾기',
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '눈 표시로 다른 사람에게 보일지 정해요. 오른쪽으로 밀면 삭제할 수 있어요.',
                          style: AppText.caption.copyWith(fontSize: 11.5),
                        ),
                        const SizedBox(height: 10),
                        // 스크랩처럼 STEP 별로 나눠 보기
                        ChipWrap(children: [
                          SelectChip(
                            key: const ValueKey('portfolio-all'),
                            label: '전체',
                            count: searched.length,
                            selected: _step == null,
                            onTap: () => setState(() => _step = null),
                          ),
                          for (final step in const [1, 2, 3, 4])
                            SelectChip(
                              key: ValueKey('portfolio-step-$step'),
                              label: 'STEP $step',
                              count: count(step),
                              selected: _step == step,
                              onTap: () => setState(() => _step = step),
                            ),
                        ]),
                        const SizedBox(height: 12),
                        if (shown.isEmpty)
                          EmptyState(
                            icon: Icons.search_off,
                            title: _step != null && q.isEmpty ? 'STEP $_step 에서 완료한 활동이 없어요' : '찾는 활동이 없어요',
                            desc: _step != null && q.isEmpty ? null : '다른 단어로 검색해 보세요.',
                          )
                        else
                          PortfolioList(memberId: state.user.id, items: shown, editable: true),
                      ],
                    ),
              if (isPortfolioTab)
                Positioned(
                  right: 16,
                  bottom: 24,
                  child: FloatingActionButton(
                    elevation: 2,
                    shape: const CircleBorder(
                      side: BorderSide(color: AppColors.green, width: 1.5),
                    ),
                    backgroundColor: AppColors.paper,
                    foregroundColor: AppColors.greenDark,
                    onPressed: () => AppNav.toRecordWrite(context),
                    child: const Icon(Icons.add),
                  ),
                ),
            ],
          ),
          // 2탭: 자기소개서
          ListView(
            padding: const EdgeInsets.all(20),
            children: [
              AppCard(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const EssayScreen()),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppColors.greenLight,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: const Icon(
                        Icons.edit_note,
                        color: AppColors.green,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('AI로 자기소개서 쓰기', style: AppText.bodyBold),
                          Text(
                            '가고 싶은 곳과 넣고 싶은 활동을 고르면 AI가 글을 써요',
                            style: AppText.caption,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: AppColors.subtle),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text('저장한 자기소개서', style: AppText.bodyBold.copyWith(fontSize: 14)),
              const SizedBox(height: 10),
              if (state.essays.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    vertical: 44,
                    horizontal: 24,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.paper,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.folder_open_outlined,
                        size: 36,
                        color: AppColors.subtle,
                      ),
                      const SizedBox(height: 10),
                      Text('아직 저장한 자기소개서가 없어요', style: AppText.bodyBold),
                      const SizedBox(height: 4),
                      Text(
                        'AI 자기소개서에서 글을 쓰고 "저장"을 눌러 보세요.',
                        style: AppText.small,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                )
              else
                for (var i = 0; i < state.essays.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  SavedEssayListCard(
                    essay: state.essays[i],
                    // 자기소개서는 기본 비공개. 눈 표시로 다른 사람에게 보이게 할 수 있어요
                    trailing: PublicToggle(itemKey: PortfolioItem.essayKey(state.essays[i].id)),
                  ),
                ],
            ],
          ),
        ],
      ),
    );
  }
}

/// STAR 기록 카드 (다른 화면에서도 재사용 가능)
class RecordCard extends StatelessWidget {
  const RecordCard({super.key, required this.record, this.order, this.onEdit});
  final ActivityRecord record;

  /// 목록 안 순서 (예: 1/3). 없으면 안 보임
  final String? order;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final rows = [
      ('S', r.star.s),
      ('T', r.star.t),
      ('A', r.star.a),
      ('R', r.star.r),
    ];
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(r.title, style: AppText.bodyBold)),
              if (order != null) ...[
                const SizedBox(width: 8),
                Text(order!, style: AppText.caption.copyWith(fontSize: 11)),
              ],
              if (onEdit != null) ...[
                const SizedBox(width: 6),
                InkWell(
                  onTap: onEdit,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.edit_outlined,
                      size: 16,
                      color: AppColors.muted,
                    ),
                  ),
                ),
              ],
            ],
          ),
          Text(r.date, style: AppText.caption.copyWith(fontSize: 11)),
          const SizedBox(height: 6),
          for (final (k, v) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 16,
                    child: Text(
                      k,
                      style: AppText.bodyBold.copyWith(
                        fontSize: 12,
                        color: AppColors.green,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(v, style: AppText.small.copyWith(fontSize: 12)),
                  ),
                ],
              ),
            ),
          if (r.attachments.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final a in r.attachments)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.soft,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          a.type == AttachmentType.github
                              ? Icons.code
                              : Icons.attach_file,
                          size: 13,
                          color: AppColors.muted,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          a.name,
                          style: AppText.caption.copyWith(
                            fontSize: 11,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
