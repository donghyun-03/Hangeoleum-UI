// 활동 스크랩 — 전체 탭 '활동 스크랩'에서 들어가요.
// 스크랩한 것을 모아 보기만 하고, 누르면 그 활동의 상세 화면으로 가요. 위의 STEP 1~4 로 나눠 볼 수 있어요.
//  - STEP 1 미션: 미션 상세의 북마크 / STEP 2 팀 모집 글: 팀 신청 화면의 북마크 / STEP 3·4 공고: 카드·상세의 북마크
// 지원 여부(지원했어요)는 공고 상세 화면에서 표시하고, 진행 단계는 취업 지원현황에서 관리해요.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../router/routes.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// 스크랩 한 건을 화면에 보일 모양으로 (어느 STEP 의 무엇인지)
class _ScrapItem {
  const _ScrapItem({required this.id, required this.step, required this.title, required this.sub, required this.open});
  final String id;
  final int step;
  final String title;
  final String sub;
  final void Function(BuildContext context) open;
}

_ScrapItem? _resolve(AppState state, Scrap s) {
  final id = s.opportunityId;
  if (findOpportunity(id) case final o?) {
    return _ScrapItem(
      id: id,
      step: o.step,
      title: o.title,
      sub: [o.org, if (o.region.isNotEmpty) o.region, o.ddayLabel].join(' · '),
      open: (c) => AppNav.toProgramDetail(c, id),
    );
  }
  for (final m in state.missions) {
    if (m.id == id) {
      return _ScrapItem(
        id: id,
        step: 1,
        title: m.title,
        sub: '${m.category} · ${m.minutes}분',
        open: (c) => AppNav.toMissionDetail(c, id),
      );
    }
  }
  if (state.teamPostById(id) case final p?) {
    return _ScrapItem(
      id: id,
      step: 2,
      title: p.title,
      sub: '${p.category} · ${p.current}/${p.max}명 · ${p.mode}',
      open: (c) => AppNav.toTeamApply(c, id),
    );
  }
  return null; // 목록에서 빠진 공고·글
}

class ScrapScreen extends StatefulWidget {
  const ScrapScreen({super.key});

  @override
  State<ScrapScreen> createState() => _ScrapScreenState();
}

class _ScrapScreenState extends State<ScrapScreen> {
  int? _step; // null = 전체

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final items = [
      for (final s in state.scraps)
        if (_resolve(state, s) case final it?) (s, it),
    ]..sort((a, b) => b.$1.scrappedAt.compareTo(a.$1.scrappedAt));
    int count(int step) => items.where((x) => x.$2.step == step).length;
    final shown = _step == null ? items : items.where((x) => x.$2.step == _step).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('활동 스크랩'), centerTitle: false, titleSpacing: 20),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          ChipWrap(children: [
            SelectChip(
              key: const ValueKey('scrap-all'),
              label: '전체',
              count: items.length,
              selected: _step == null,
              onTap: () => setState(() => _step = null),
            ),
            for (final step in const [1, 2, 3, 4])
              SelectChip(
                key: ValueKey('scrap-step-$step'),
                label: 'STEP $step',
                count: count(step),
                selected: _step == step,
                onTap: () => setState(() => _step = step),
              ),
          ]),
          const SizedBox(height: 14),
          if (shown.isEmpty)
            EmptyState(
              icon: Icons.bookmark_border,
              title: _step == null ? '스크랩한 활동이 없어요' : 'STEP $_step 에서 스크랩한 활동이 없어요',
              desc: '활동 상세 화면 오른쪽 위의 북마크를 눌러 스크랩해 보세요.',
            ),
          for (final (s, it) in shown)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                key: ValueKey('scrap-${it.id}'),
                onTap: () => it.open(context),
                padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                            TagBadge('STEP ${it.step}', tone: BadgeTone.gray),
                            Text('스크랩 ${s.scrappedAt.month}/${s.scrappedAt.day}', style: AppText.caption.copyWith(fontSize: 11)),
                          ]),
                          const SizedBox(height: 4),
                          Text(it.title, style: AppText.bodyBold, maxLines: 2, overflow: TextOverflow.ellipsis),
                          Text(it.sub, style: AppText.caption.copyWith(fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '스크랩 취소',
                      onPressed: () {
                        state.toggleScrap(it.id);
                        showToast(context, '스크랩을 취소했어요');
                      },
                      icon: const Icon(Icons.bookmark, color: AppColors.green),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
