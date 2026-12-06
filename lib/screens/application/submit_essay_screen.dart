// 제출한 자기소개서 고르기 — STEP 4 공고에서 '활동 완료'(= 지원 완료)를 누르면 나와요.
// 저장한 자기소개서 중 이 공고에 낸 것을 고르면 취업 지원현황에 같이 남고,
// 활동제공자가 등록한 공고면 그 활동제공자가 지원자 프로필에서 볼 수 있어요.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/mock_data.dart';
import '../../models/saved_essay.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../record/essay_screen.dart';

/// 고르면 자기소개서 id, '자기소개서 없이 지원'이면 '' 를 돌려줘요. 뒤로 가면 null
class SubmitEssayScreen extends StatefulWidget {
  const SubmitEssayScreen({super.key, required this.opportunityId, this.confirmLabel = '지원 완료'});
  final String opportunityId;
  final String confirmLabel;

  @override
  State<SubmitEssayScreen> createState() => _SubmitEssayScreenState();
}

class _SubmitEssayScreenState extends State<SubmitEssayScreen> {
  String? _selected; // 자기소개서 id, '' = 없이 지원, null = 아직 안 고름

  @override
  void initState() {
    super.initState();
    _selected = context.read<AppState>().submittedEssayId(widget.opportunityId);
  }

  Future<void> _write() async {
    final state = context.read<AppState>();
    final before = {for (final e in state.essays) e.id};
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => EssayScreen(opportunityId: widget.opportunityId)),
    );
    if (!mounted) return;
    // 방금 저장한 글이 있으면 바로 골라 둬요
    final added = [for (final e in state.essays) if (!before.contains(e.id)) e];
    if (added.isNotEmpty) setState(() => _selected = added.last.id);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final o = findOpportunity(widget.opportunityId);
    final forThis = <SavedEssay>[], others = <SavedEssay>[];
    for (final e in state.essays.reversed) {
      (e.opportunityId == widget.opportunityId ? forThis : others).add(e);
    }
    final essays = [...forThis, ...others];
    final provider = state.isProviderActivity(widget.opportunityId);

    Widget option({required String value, required Widget child}) {
      final on = _selected == value;
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: on ? AppColors.greenLight : AppColors.paper,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            side: BorderSide(color: on ? AppColors.green : AppColors.line, width: on ? 1.5 : 1),
          ),
          child: InkWell(
            key: ValueKey('submit-option-$value'),
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: () => setState(() => _selected = value),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(on ? Icons.radio_button_checked : Icons.radio_button_off, size: 20, color: on ? AppColors.green : AppColors.subtle),
                  const SizedBox(width: 10),
                  Expanded(child: child),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('제출한 자기소개서')),
      bottomNavigationBar: BottomBar(
        child: AppButton(
          key: const ValueKey('submit-confirm'),
          label: widget.confirmLabel,
          onPressed: _selected == null ? null : () => Navigator.pop(context, _selected),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text("'${o?.title ?? '이 공고'}'에 어떤 자기소개서를 냈나요?", style: AppText.h2.copyWith(fontSize: 16)),
          const SizedBox(height: 4),
          Text(
            provider
                ? '고른 자기소개서는 이 활동을 등록한 활동제공자가 지원자 프로필에서 볼 수 있어요.'
                : '취업 지원현황 카드에서 다시 볼 수 있어요.',
            style: AppText.small,
          ),
          const SizedBox(height: 16),
          for (final e in essays)
            option(
              value: e.id,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          e.targetLabel,
                          style: AppText.caption.copyWith(color: AppColors.greenDark, fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (e.opportunityId == widget.opportunityId) const TagBadge('이 공고로 쓴 글'),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(e.title.isEmpty ? e.question : e.title, style: AppText.bodyBold, maxLines: 2, overflow: TextOverflow.ellipsis),
                  Text(e.body, style: AppText.small.copyWith(fontSize: 12), maxLines: 2, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          option(
            value: '',
            child: Text('자기소개서 없이 지원했어요', style: AppText.bodyBold.copyWith(color: AppColors.muted)),
          ),
          const SizedBox(height: 6),
          AppButton(
            key: const ValueKey('submit-write'),
            label: 'AI로 이 공고 자기소개서 쓰기',
            icon: Icons.edit_note,
            variant: ButtonVariant.outline,
            onPressed: _write,
          ),
        ],
      ),
    );
  }
}

/// STEP 4 공고 '활동 완료': 제출한 자기소개서를 고르고 → 완료 + 취업 지원현황에 추가. 고르지 않고 나가면 false
Future<bool> completeJobActivity(BuildContext context, String opportunityId) async {
  final state = context.read<AppState>();
  final picked = await Navigator.push<String>(
    context,
    MaterialPageRoute<String>(builder: (_) => SubmitEssayScreen(opportunityId: opportunityId)),
  );
  if (picked == null || !context.mounted) return false;
  state.completeJobApplication(opportunityId, essayId: picked.isEmpty ? null : picked);
  showToast(context, '지원 완료! 취업 지원현황에 추가했어요');
  return true;
}
