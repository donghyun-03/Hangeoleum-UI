// 활동 기록 목록 (STAR 로 정리된 카드)
// 연필 → 기록 작성 / 카드의 수정 → 기록 수정(삭제는 그 안에서) / 경험 리포트·자기소개서
// 검색창: 제목 · 원문 · STAR 내용으로 찾기
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../router/routes.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'record_edit_screen.dart';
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

  /// 'YYYY-MM-DD' → 정렬용 숫자 (예: 2026-10-16 → 20261016)
  static int _dateKey(String date) {
    final parts = date.split('-');
    if (parts.length != 3) return 0;
    return parts.fold(0, (sum, p) => sum * 100 + (int.tryParse(p) ?? 0));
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

  void _openEdit(ActivityRecord r) => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => RecordEditScreen(record: r)),
  );

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final sorted = [...state.records]
      ..sort((a, b) => _dateKey(a.date).compareTo(_dateKey(b.date)));
    final q = _search.text.trim().toLowerCase();
    final shown = q.isEmpty
        ? sorted
        : sorted.where((r) => _matches(r, q)).toList();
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
          // 1탭: 포트폴리오
          Stack(
            children: [
              state.records.isEmpty
                  ? const EmptyState(
                      icon: Icons.edit_note,
                      title: '아직 기록이 없어요',
                      desc: '오늘 한 일을 짧게라도 남겨 보세요.',
                    )
                  : ListView(
                      controller: widget.scrollController,
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 104),
                      children: [
                        SearchField(
                          controller: _search,
                          hint: '제목이나 내용으로 기록 찾기',
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 14),
                        if (shown.isEmpty)
                          const EmptyState(
                            icon: Icons.search_off,
                            title: '찾는 기록이 없어요',
                            desc: '다른 단어로 검색해 보세요.',
                          )
                        else
                          for (var i = 0; i < shown.length; i++)
                            RecordCard(
                              record: shown[i],
                              // 검색 중에는 순서 번호를 숨김
                              order: q.isEmpty
                                  ? '${i + 1}/${shown.length}'
                                  : null,
                              onEdit: () => _openEdit(shown[i]),
                            ),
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
                  SavedEssayListCard(essay: state.essays[i]),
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
          if (onEdit != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: onEdit,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.muted,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.edit_outlined, size: 15),
                label: Text(
                  '수정',
                  style: AppText.caption.copyWith(color: AppColors.muted),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
