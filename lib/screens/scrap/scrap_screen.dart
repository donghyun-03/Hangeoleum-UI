// [추가 기능 3] 활동 스크랩 · 지원 여부 — 전체 탭 '활동 스크랩'에서 들어감 (STEP 3 도전 + STEP 4 취업 공고)
// STEP 3·4 공고 카드의 북마크로 스크랩 → 여기서 지원했는지 / 안 했는지 관리
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../router/main_tabs.dart';
import '../../router/routes.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

enum _Filter { all, todo, applied }

class ScrapScreen extends StatefulWidget {
  const ScrapScreen({super.key});

  @override
  State<ScrapScreen> createState() => _ScrapScreenState();
}

class _ScrapScreenState extends State<ScrapScreen> {
  _Filter _filter = _Filter.all;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    // 공고는 서버(크롤링 공고·온통청년 정책)에서 받아 둔 목록에서 찾아요 (findOpportunity). 목록에서 빠진 공고는 안 보여요
    final items = [
      for (final s in state.scraps)
        if (findOpportunity(s.opportunityId) case final o?) (s, o),
    ];
    final applied = items.where((x) => x.$1.applied).length;
    final shown = items.where((x) => switch (_filter) {
          _Filter.all => true,
          _Filter.todo => !x.$1.applied,
          _Filter.applied => x.$1.applied,
        });

    return Scaffold(
      appBar: AppBar(title: const Text('활동 스크랩'), centerTitle: false, titleSpacing: 20),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          AppCard(
            child: StatRow(center: true, items: [
              (items.length, '스크랩'),
              (items.length - applied, '지원 전'),
              (applied, '지원 완료'),
            ]),
          ),
          // 지원한 공고의 진행 단계(서류·면접·결과)는 취업 지원현황에서 관리
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => Navigator.pushNamed(context, Routes.applicationStatus),
              child: Text('취업 지원현황 보기 ›', style: AppText.caption.copyWith(fontSize: 12, color: AppColors.green)),
            ),
          ),
          ChipWrap(children: [
            for (final (f, label) in [(_Filter.all, '전체'), (_Filter.todo, '지원 전'), (_Filter.applied, '지원 완료')])
              SelectChip(label: label, selected: _filter == f, onTap: () => setState(() => _filter = f)),
          ]),
          const SizedBox(height: 14),
          if (shown.isEmpty)
            const EmptyState(icon: Icons.bookmark_border, title: '스크랩한 활동이 없어요', desc: 'STEP 3·4 활동의 북마크를 눌러 스크랩해 보세요.'),
          for (final (s, o) in shown) _ScrapCard(scrap: s, o: o),
          if (items.isNotEmpty)
            Center(
              child: TextButton(
                onPressed: () {
                  Navigator.popUntil(context, (r) => r.isFirst);
                  context.read<MainTabs>().go(MainTab.step, step: 4);
                },
                child: Text('활동 더 보러 가기 ›', style: AppText.caption.copyWith(fontSize: 12)),
              ),
            ),
        ],
      ),
    );
  }
}

class _ScrapCard extends StatelessWidget {
  const _ScrapCard({required this.scrap, required this.o});
  final Scrap scrap;
  final Opportunity o;

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    return AppCard(
      onTap: () => AppNav.toProgramDetail(context, o.id),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                TagBadge('STEP ${o.step}', tone: BadgeTone.gray),
                Text(o.step == 4 ? o.field : kindLabel[o.kind]!, style: AppText.caption.copyWith(fontSize: 11)),
                TagBadge(o.ddayLabel, tone: !o.alwaysOpen && o.dday <= 7 ? BadgeTone.red : BadgeTone.gray),
              ]),
              const SizedBox(height: 4),
              Text(o.title, style: AppText.bodyBold, maxLines: 2, overflow: TextOverflow.ellipsis),
              Text('${o.org} · ${o.region} · 스크랩 ${scrap.scrappedAt.month}/${scrap.scrappedAt.day}', style: AppText.caption.copyWith(fontSize: 12)),
            ]),
          ),
          IconButton(
            tooltip: '스크랩 취소',
            onPressed: () {
              state.toggleScrap(o.id);
              showToast(context, scrap.applied ? '스크랩을 취소했어요. 지원현황에는 그대로 남아요' : '스크랩을 취소했어요');
            },
            icon: const Icon(Icons.bookmark, color: AppColors.green),
          ),
        ]),
        const SizedBox(height: 12),
        // 지원 여부
        Row(children: [
          for (final (v, label) in [(false, '아직 안 했어요'), (true, '지원했어요')]) ...[
            if (v) const SizedBox(width: 8),
            Expanded(
              child: Material(
                color: scrap.applied == v ? (v ? AppColors.green : AppColors.soft) : AppColors.paper,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  side: BorderSide(color: scrap.applied == v ? (v ? AppColors.green : AppColors.dim) : AppColors.line),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  onTap: () => state.setApplied(o.id, v),
                  child: SizedBox(
                    height: 38,
                    child: Center(
                      child: Text(label,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: scrap.applied == v ? (v ? AppColors.paper : AppColors.ink) : AppColors.subtle,
                          )),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ]),
      ]),
    );
  }
}
