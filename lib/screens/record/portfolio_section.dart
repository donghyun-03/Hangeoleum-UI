// 포트폴리오 (활동 기록 화면 1탭 · 팀원 프로필)
//  - 완료한 활동이 모두 카드로 나와요. 활동을 끝내고 기록을 안 써도 카드는 남아요.
//  - 카드를 누르면 상세: 그 활동의 기록(STAR)을 예전 형식 그대로. 없으면 '작성한 포트폴리오가 없어요' + 포트폴리오 작성하기
//  - 내 카드: 눈 표시로 다른 사람(팀원·활동제공자)에게 공개/비공개
//      목록 카드의 눈 = 활동 자체를 숨김, 상세 화면의 눈 = 포트폴리오 내용만 숨김
//  - 오른쪽으로 밀거나(마우스면 휴지통) '활동 삭제하기', 휴지통 왼쪽 되돌리기 아이콘 = '활동중으로 변경'
//  - 팀원 카드(editable=false): 보기만
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/portfolio.dart';
import '../../router/routes.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'record_edit_screen.dart';
import 'record_list_screen.dart' show RecordCard;

String _md(DateTime d) => '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';

/// 공개/비공개 눈 표시 (내 카드에만)
class PublicToggle extends StatelessWidget {
  const PublicToggle({super.key, required this.itemKey, this.what});
  final String itemKey;

  /// 무엇을 숨기는지 (툴팁·안내에 씀). null 이면 카드 전체
  final String? what;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final on = state.isPublic(itemKey);
    return IconButton(
      key: ValueKey('public-$itemKey'),
      visualDensity: VisualDensity.compact,
      tooltip: on
          ? '${what ?? ''}다른 사람에게 보여요 (누르면 나만 보기)'
          : '${what ?? ''}나만 봐요 (누르면 다른 사람에게 공개)',
      icon: Icon(
        on ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        size: 18,
        color: on ? AppColors.greenDark : AppColors.subtle,
      ),
      onPressed: () {
        state.setPublic(itemKey, !on);
        showToast(context, on ? '${what ?? ''}나만 볼 수 있게 바꿨어요' : '${what ?? ''}다른 사람에게 보이게 바꿨어요');
      },
    );
  }
}

/// 잘못 완료를 눌렀을 때: 활동중으로 되돌리기 (포트폴리오는 남아요). 바꿨으면 true
Future<bool> reopenPortfolioActivity(BuildContext context, PortfolioItem it) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('활동중으로 변경'),
      content: Text(
        "'${it.title}' 활동을 다시 진행 중으로 바꿀까요?\n홈 나의 활동에 다시 나와요. 작성한 포트폴리오는 그대로 남아요.",
        style: AppText.body.copyWith(fontSize: 14),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('취소', style: TextStyle(color: AppColors.subtle))),
        TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('바꾸기', style: TextStyle(color: AppColors.green))),
      ],
    ),
  );
  if (ok != true || !context.mounted) return false;
  context.read<AppState>().undoDone(it.activity!);
  showToast(context, '진행 중으로 바꿨어요. 홈 나의 활동에서 볼 수 있어요');
  return true;
}

bool _canReopen(PortfolioItem it) => it.activity != null && it.activity!.id.isNotEmpty;

/// 지우기 전에 물어보기
Future<bool> confirmDeletePortfolio(BuildContext context, PortfolioItem item) async {
  final n = item.records.length;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('활동 삭제하기'),
      content: Text(
        item.isActivity
            ? "'${item.title}' 활동을 삭제할까요?${n > 0 ? '\n작성한 포트폴리오 $n개도 함께 지워져요.' : ''}\n지운 활동은 홈 나의 활동에도 다시 나오지 않아요."
            : "'${item.title}' 기록을 삭제할까요?",
        style: AppText.body.copyWith(fontSize: 14),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('취소', style: TextStyle(color: AppColors.subtle))),
        TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('삭제', style: TextStyle(color: AppColors.red))),
      ],
    ),
  );
  return ok == true;
}

/// 포트폴리오 카드 목록
class PortfolioList extends StatelessWidget {
  const PortfolioList({super.key, required this.memberId, required this.items, this.editable = false});
  final String memberId;
  final List<PortfolioItem> items;

  /// 내 포트폴리오면 true (공개 설정 · 삭제 · 활동중으로 변경)
  final bool editable;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final it in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: editable
                ? Dismissible(
                    key: ValueKey('dismiss-${it.key}'),
                    direction: DismissDirection.startToEnd, // 오른쪽으로 밀기
                    confirmDismiss: (_) => confirmDeletePortfolio(context, it),
                    onDismissed: (_) {
                      context.read<AppState>().deletePortfolioItem(it);
                      showToast(context, '삭제했어요');
                    },
                    background: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      decoration: BoxDecoration(
                        color: AppColors.redLight,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      alignment: Alignment.centerLeft,
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.delete_outline, color: AppColors.red),
                          SizedBox(width: 6),
                          Text('활동 삭제하기', style: TextStyle(color: AppColors.red, fontWeight: FontWeight.w700, fontSize: 13)),
                        ],
                      ),
                    ),
                    child: PortfolioCard(memberId: memberId, item: it, editable: true),
                  )
                : PortfolioCard(memberId: memberId, item: it),
          ),
      ],
    );
  }
}

/// 카드 한 장: 활동 이름 · STEP · 완료일 · 포트폴리오 작성 여부
class PortfolioCard extends StatefulWidget {
  const PortfolioCard({super.key, required this.memberId, required this.item, this.editable = false});
  final String memberId;
  final PortfolioItem item;
  final bool editable;

  @override
  State<PortfolioCard> createState() => _PortfolioCardState();
}

class _PortfolioCardState extends State<PortfolioCard> {
  bool _hover = false; // 마우스를 올리면 휴지통이 보여요

  Future<void> _delete() async {
    final it = widget.item;
    if (!await confirmDeletePortfolio(context, it)) return;
    if (!mounted) return;
    context.read<AppState>().deletePortfolioItem(it);
    showToast(context, '삭제했어요');
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final status = it.hasPortfolio
        ? '포트폴리오 ${it.records.length}개'
        : (widget.editable ? '작성한 포트폴리오가 없어요' : '공개한 포트폴리오가 없어요');
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AppCard(
        key: ValueKey('portfolio-${it.key}'),
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => PortfolioDetailScreen(memberId: widget.memberId, itemKey: it.key, editable: widget.editable),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TagBadge('STEP ${it.step}', tone: BadgeTone.gray),
                      Text(
                        it.isActivity ? '완료 ${_md(it.date)}' : '기록 ${_md(it.date)}',
                        style: AppText.caption.copyWith(fontSize: 11),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(it.title, style: AppText.bodyBold, maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(
                    status,
                    style: AppText.caption.copyWith(
                      fontSize: 11.5,
                      color: it.hasPortfolio ? AppColors.greenDark : AppColors.subtle,
                    ),
                  ),
                ],
              ),
            ),
            if (widget.editable) ...[
              if (_hover && _canReopen(it))
                IconButton(
                  key: ValueKey('reopen-${it.key}'),
                  visualDensity: VisualDensity.compact,
                  tooltip: '활동중으로 변경',
                  icon: const Icon(Icons.undo, size: 18, color: AppColors.muted),
                  onPressed: () => reopenPortfolioActivity(context, it),
                ),
              if (_hover)
                IconButton(
                  key: ValueKey('delete-${it.key}'),
                  visualDensity: VisualDensity.compact,
                  tooltip: '활동 삭제하기',
                  icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.red),
                  onPressed: _delete,
                ),
              PublicToggle(itemKey: it.key),
            ],
            const Icon(Icons.chevron_right, color: AppColors.subtle),
          ],
        ),
      ),
    );
  }
}

/// 카드 상세: 그 활동의 포트폴리오(기록)를 예전 형식(STAR 카드) 그대로
class PortfolioDetailScreen extends StatelessWidget {
  const PortfolioDetailScreen({super.key, required this.memberId, required this.itemKey, this.editable = false});
  final String memberId;
  final String itemKey;
  final bool editable;

  Future<void> _delete(BuildContext context, PortfolioItem it) async {
    if (!await confirmDeletePortfolio(context, it) || !context.mounted) return;
    context.read<AppState>().deletePortfolioItem(it);
    showToast(context, '삭제했어요');
    Navigator.pop(context);
  }

  void _write(BuildContext context, PortfolioItem it) {
    final a = it.activity;
    AppNav.toRecordWrite(
      context,
      missionId: a != null && a.step == 1 ? a.id : null,
      title: it.title,
      step: it.step,
      activityId: a?.id,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final it = state.portfolioItem(memberId, itemKey);
    if (it == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('포트폴리오')),
        body: const EmptyState(title: '지워졌거나 찾을 수 없는 활동이에요'),
      );
    }
    final canReopen = editable && _canReopen(it);
    final contentShown = state.isPublic(PortfolioItem.contentKey(it.key));

    return Scaffold(
      appBar: AppBar(
        title: const Text('포트폴리오'),
        actions: [
          if (editable) ...[
            // 상세의 눈 = 포트폴리오 내용만 숨김 (활동 이름은 보여요)
            PublicToggle(itemKey: PortfolioItem.contentKey(it.key), what: '포트폴리오 내용은 '),
            if (canReopen)
              IconButton(
                key: const ValueKey('portfolio-reopen'),
                tooltip: '활동중으로 변경',
                icon: const Icon(Icons.undo, color: AppColors.muted),
                onPressed: () async {
                  if (await reopenPortfolioActivity(context, it) && context.mounted) Navigator.pop(context);
                },
              ),
            IconButton(
              tooltip: '활동 삭제하기',
              icon: const Icon(Icons.delete_outline, color: AppColors.red),
              onPressed: () => _delete(context, it),
            ),
          ],
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TagBadge('STEP ${it.step}', tone: BadgeTone.gray),
              if (it.activity != null && it.activity!.category.isNotEmpty)
                Text(it.activity!.category, style: AppText.caption.copyWith(fontSize: 11)),
              Text(it.isActivity ? '완료 ${_md(it.date)}' : '기록 ${_md(it.date)}', style: AppText.caption.copyWith(fontSize: 11)),
            ],
          ),
          const SizedBox(height: 6),
          Text(it.title, style: AppText.h2),
          if (editable && (!state.isPublic(it.key) || !contentShown)) ...[
            const SizedBox(height: 6),
            Text(
              !state.isPublic(it.key) ? '이 활동은 나만 봐요 (목록 카드의 눈 표시)' : '포트폴리오 내용은 나만 봐요. 다른 사람에게는 활동 이름만 보여요.',
              style: AppText.caption.copyWith(fontSize: 11.5),
            ),
          ],
          const SizedBox(height: 16),
          if (!it.hasPortfolio) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
              decoration: BoxDecoration(
                color: AppColors.paper,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(
                children: [
                  const Icon(Icons.edit_note, size: 34, color: AppColors.subtle),
                  const SizedBox(height: 8),
                  Text(editable ? '작성한 포트폴리오가 없어요' : '공개한 포트폴리오가 없어요', style: AppText.bodyBold),
                  if (editable) ...[
                    const SizedBox(height: 4),
                    Text('이 활동에서 한 일을 짧게 적으면 AI 가 STAR 로 정리해 줘요.', style: AppText.small, textAlign: TextAlign.center),
                    const SizedBox(height: 14),
                    AppButton(
                      key: const ValueKey('portfolio-write'),
                      label: '포트폴리오 작성하기',
                      icon: Icons.edit_outlined,
                      expand: false,
                      onPressed: () => _write(context, it),
                    ),
                  ],
                ],
              ),
            ),
          ] else ...[
            for (final r in it.records)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: RecordCard(
                  record: r,
                  onEdit: editable
                      ? () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(builder: (_) => RecordEditScreen(record: r)),
                          )
                      : null,
                ),
              ),
            if (editable && it.isActivity)
              AppButton(
                label: '포트폴리오 더 쓰기',
                icon: Icons.add,
                variant: ButtonVariant.outline,
                small: true,
                onPressed: () => _write(context, it),
              ),
          ],
        ],
      ),
    );
  }
}
