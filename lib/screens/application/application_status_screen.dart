// 취업 지원현황 — 전체 메뉴 · STEP 4 오른쪽 위 '지원현황'에서 들어와요.
// STEP 4 공고에서 '활동 완료'(= 지원 완료)를 누르면 카드로 모여요.
//  - 카드를 누르면 공고 상세
//  - 지원 → 서류 → 면접 → 합격 동그라미를 누르면 그 단계로 바로 바뀌어요 (합격 칸을 한 번 더 누르면 불합격) (서버 Users/{uid}/Scraps 의 stage → 준비도·추천 AI 재료)
//  - 아래 버튼(제출한 자기소개서 제목)을 누르면 그 글을 바로 봐요
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../router/main_tabs.dart';
import '../../router/routes.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../record/saved_essays_screen.dart' show SavedEssayDetailScreen;
import 'submit_essay_screen.dart';

/// 카드의 진행 단계 (마지막 칸은 합격 ↔ 불합격)
const _track = [
  (ApplyStage.applied, '지원'),
  (ApplyStage.document, '서류'),
  (ApplyStage.interview, '면접'),
  (ApplyStage.passed, '합격'),
];

class ApplicationStatusScreen extends StatelessWidget {
  const ApplicationStatusScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    // 지원 내역 = 스크랩 중 지원한 것 (AppState.appliedScraps), 최근 지원 먼저
    final items = [
      for (final s in state.appliedScraps)
        if (findOpportunity(s.opportunityId) case final o?) (s, o),
    ]..sort((a, b) => (b.$1.appliedAt ?? DateTime(2000)).compareTo(a.$1.appliedAt ?? DateTime(2000)));

    return Scaffold(
      appBar: AppBar(title: const Text('취업 지원현황')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (items.isEmpty)
            Column(children: [
              const EmptyState(
                icon: Icons.assignment_outlined,
                title: '아직 지원한 공고가 없어요',
                desc: "STEP 4 공고를 활동에 추가하고 '활동 완료'를 누르면\n여기에서 진행 상황을 관리할 수 있어요.",
              ),
              AppButton(
                label: 'STEP 4 공고 보러 가기',
                variant: ButtonVariant.outline,
                onPressed: () {
                  Navigator.popUntil(context, (r) => r.isFirst);
                  context.read<MainTabs>().go(MainTab.step, step: 4);
                },
              ),
            ])
          else
            for (final (s, o) in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _ApplyCard(scrap: s, o: o),
              ),
        ],
      ),
    );
  }
}

class _ApplyCard extends StatelessWidget {
  const _ApplyCard({required this.scrap, required this.o});
  final Scrap scrap;
  final Opportunity o;

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final st = scrap.stage ?? ApplyStage.applied;
    final applied = scrap.appliedAt;
    final essay = scrap.essayId == null ? null : state.essayById(scrap.essayId!);
    return AppCard(
      key: ValueKey('apply-${o.id}'),
      onTap: () => AppNav.toProgramDetail(context, o.id),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(
              o.step == 4 ? '${o.field}${o.employment != null ? ' · ${o.employment}' : ''}' : kindLabel[o.kind]!,
              style: AppText.caption.copyWith(fontSize: 11),
            ),
          ),
          IconButton(
            key: ValueKey('apply-more-${o.id}'),
            tooltip: '메모 · 지원 취소',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.more_horiz, size: 20, color: AppColors.subtle),
            onPressed: () => _showEditSheet(context, scrap, o),
          ),
        ]),
        Text(o.title, style: AppText.bodyBold, maxLines: 2, overflow: TextOverflow.ellipsis),
        Text(
          [o.org, o.region, if (applied != null) '${applied.month}/${applied.day} 지원'].join(' · '),
          style: AppText.caption.copyWith(fontSize: 12),
        ),
        const SizedBox(height: 12),
        _StageButtons(opportunityId: o.id, stage: st),
        if (scrap.memo.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: AppColors.soft, borderRadius: BorderRadius.circular(AppRadius.md)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.event_note_outlined, size: 15, color: AppColors.muted),
              const SizedBox(width: 6),
              Expanded(child: Text(scrap.memo, style: AppText.small.copyWith(fontSize: 12))),
            ]),
          ),
        ],
        const SizedBox(height: 10),
        if (essay != null)
          AppButton(
            key: ValueKey('apply-essay-${o.id}'),
            // 제출한 자기소개서 제목을 그대로 (제목이 없으면 문항)
            label: essay.title.trim().isNotEmpty ? essay.title.trim() : (essay.question.trim().isNotEmpty ? essay.question.trim() : essay.targetLabel),
            icon: Icons.description_outlined,
            small: true,
            variant: ButtonVariant.outline,
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => SavedEssayDetailScreen(essayId: essay.id)),
            ),
          )
        else
          AppButton(
            key: ValueKey('apply-pick-essay-${o.id}'),
            label: '제출한 자기소개서 고르기',
            icon: Icons.add,
            small: true,
            variant: ButtonVariant.ghost,
            onPressed: () async {
              final picked = await Navigator.push<String>(
                context,
                MaterialPageRoute<String>(
                  builder: (_) => SubmitEssayScreen(opportunityId: o.id, confirmLabel: '저장'),
                ),
              );
              if (picked != null) state.setSubmittedEssay(o.id, picked.isEmpty ? null : picked);
            },
          ),
      ]),
    );
  }
}

/// 지원 → 서류 → 면접 → 합격 동그라미 (예전 진행 표시 모양). 동그라미를 누르면 그 단계로 바로 바뀌어요.
/// 마지막 동그라미는 누를 때마다 합격 ↔ 불합격
class _StageButtons extends StatelessWidget {
  const _StageButtons({required this.opportunityId, required this.stage});
  final String opportunityId;
  final ApplyStage stage;

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final failed = stage == ApplyStage.failed;
    // 불합격이면 '결과' 칸까지 칠하고 빨간색으로
    final reached = failed ? _track.length - 1 : _track.indexWhere((t) => t.$1 == stage);
    final on = failed ? AppColors.red : AppColors.green;

    void tap(int i) {
      final last = i == _track.length - 1;
      final next = !last
          ? _track[i].$1
          : (stage == ApplyStage.passed ? ApplyStage.failed : ApplyStage.passed);
      if (next != stage) state.setApplyStage(opportunityId, next);
    }

    return Row(children: [
      for (var i = 0; i < _track.length; i++) ...[
        InkWell(
          key: ValueKey('stage-$opportunityId-${_track[i].$1.name}'),
          borderRadius: BorderRadius.circular(AppRadius.md),
          onTap: () => tap(i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Column(children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i <= reached ? on : AppColors.paper,
                  border: Border.all(color: i <= reached ? on : AppColors.dim, width: 1.5),
                ),
                child: i <= reached
                    ? Icon(failed && i == reached ? Icons.close : Icons.check, size: 14, color: AppColors.paper)
                    : null,
              ),
              const SizedBox(height: 4),
              Text(
                i == _track.length - 1 && failed ? '불합격' : _track[i].$2,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: i == reached ? FontWeight.w700 : FontWeight.w400,
                  color: i <= reached ? AppColors.ink : AppColors.subtle,
                ),
              ),
            ]),
          ),
        ),
        if (i < _track.length - 1)
          Expanded(
            child: Container(
              height: 2,
              margin: const EdgeInsets.only(bottom: 20),
              color: i < reached ? on : AppColors.line,
            ),
          ),
      ],
    ]);
  }
}

/// 메모 + 지원 취소 바텀시트 (단계는 카드의 버튼으로 바로 바꿔요)
Future<void> _showEditSheet(BuildContext context, Scrap scrap, Opportunity o) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.paper,
    builder: (_) => _EditSheet(scrap: scrap, o: o, messenger: ScaffoldMessenger.of(context)),
  );
}

class _EditSheet extends StatefulWidget {
  const _EditSheet({required this.scrap, required this.o, required this.messenger});
  final Scrap scrap;
  final Opportunity o;

  /// 시트를 닫은 뒤 토스트를 띄울 곳 (카드가 사라져도 안전하도록 미리 받아 둠)
  final ScaffoldMessengerState messenger;

  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends State<_EditSheet> {
  late final _memo = TextEditingController(text: widget.scrap.memo);

  @override
  void dispose() {
    _memo.dispose();
    super.dispose();
  }

  void _close(String message) {
    Navigator.pop(context);
    widget.messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    final o = widget.o;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(o.title, style: AppText.h2.copyWith(fontSize: 16), maxLines: 2, overflow: TextOverflow.ellipsis),
        Text('${o.org} · ${o.region}', style: AppText.caption),
        const SectionTitle('메모'),
        LabeledField(controller: _memo, hint: '예) 10/22(수) 오후 2시 대면 면접, 포트폴리오 지참', maxLines: 3, maxLength: 200),
        const SizedBox(height: 16),
        AppButton(
          label: '메모 저장',
          onPressed: () {
            state.setApplyMemo(o.id, _memo.text.trim());
            _close('메모를 저장했어요');
          },
        ),
        const SizedBox(height: 6),
        Center(
          child: TextButton(
            onPressed: () {
              state.setApplied(o.id, false);
              _close(widget.scrap.bookmarked ? '지원현황에서 뺐어요. 스크랩은 남아 있어요' : '지원현황에서 뺐어요');
            },
            child: const Text('지원 취소 (지원현황에서 빼기)', style: TextStyle(fontSize: 12.5, color: AppColors.subtle)),
          ),
        ),
      ]),
    );
  }
}
