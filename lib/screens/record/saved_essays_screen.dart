// 저장한 자기소개서 — 목록과 상세
// 상세에서는 어느 기업·직무를 목표로, 어떤 문항에, 어떤 활동을 근거로 썼는지를 같이 보여 줘요.
// 글은 복사하거나 직접 고칠 수 있어요. (서버: Users/{uid}/Essays)
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/saved_essay.dart';
import '../../services/essay_service.dart' show isBlind;
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'essay_screen.dart';

String _ymd(DateTime d) =>
    '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';

class SavedEssaysScreen extends StatelessWidget {
  const SavedEssaysScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final essays = context.watch<AppState>().essays;
    return Scaffold(
      appBar: AppBar(title: const Text('저장한 자기소개서')),
      body: essays.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.folder_open_outlined,
                      size: 40,
                      color: AppColors.subtle,
                    ),
                    const SizedBox(height: 12),
                    Text('아직 저장한 자기소개서가 없어요', style: AppText.bodyBold),
                    const SizedBox(height: 4),
                    Text(
                      'AI 자기소개서에서 글을 쓰고 "저장"을 눌러 보세요.',
                      style: AppText.small,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    AppButton(
                      label: 'AI로 자기소개서 쓰기',
                      icon: Icons.edit_note,
                      onPressed: () => Navigator.pushReplacement(
                        context,
                        MaterialPageRoute(builder: (_) => const EssayScreen()),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(20),
              itemCount: essays.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, i) => SavedEssayListCard(essay: essays[i]),
            ),
    );
  }
}

class SavedEssayListCard extends StatelessWidget {
  const SavedEssayListCard({super.key, required this.essay, this.trailing, this.onTap});
  final SavedEssay essay;

  /// 제목 줄 오른쪽 끝 (예: 공개/비공개 눈 표시)
  final Widget? trailing;

  /// 누르면 (없으면 내 자기소개서 상세로)
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final e = essay;
    final used = e.usedSources;
    return AppCard(
      onTap: onTap ??
          () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SavedEssayDetailScreen(essayId: e.id),
                ),
              ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  e.targetLabel,
                  style: AppText.caption.copyWith(
                    color: AppColors.greenDark,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(_ymd(e.updatedAt ?? e.createdAt), style: AppText.caption),
              ?trailing,
            ],
          ),
          const SizedBox(height: 4),
          Text(
            e.title.isEmpty ? e.question : e.title,
            style: AppText.bodyBold,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Text(
            e.body,
            style: AppText.small.copyWith(fontSize: 12.5),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              TagBadge(e.questionKey ?? '회사 문항', tone: BadgeTone.dark),
              TagBadge('${e.length}/${e.limit}자', tone: BadgeTone.gray),
              if (used.isNotEmpty)
                TagBadge('근거 활동 ${used.length}개', tone: BadgeTone.gray),
            ],
          ),
        ],
      ),
    );
  }
}

class SavedEssayDetailScreen extends StatefulWidget {
  const SavedEssayDetailScreen({super.key, required this.essayId});
  final String essayId;

  @override
  State<SavedEssayDetailScreen> createState() => _SavedEssayDetailScreenState();
}

class _SavedEssayDetailScreenState extends State<SavedEssayDetailScreen> {
  bool _editing = false;
  final _title = TextEditingController();
  final _body = TextEditingController();

  @override
  void initState() {
    super.initState();
    _body.addListener(() => setState(() {})); // 고치는 동안 글자 수
    _title.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  void _startEdit(SavedEssay e) => setState(() {
    _title.text = e.title;
    _body.text = e.body;
    _editing = true;
  });

  void _saveEdit(SavedEssay e) {
    context.read<AppState>().saveEssay(
      e.copyWith(
        title: _title.text.trim(),
        body: _body.text.trim(),
        updatedAt: DateTime.now(),
      ),
    );
    setState(() => _editing = false);
    showToast(context, '고친 내용을 저장했어요');
  }

  Future<void> _delete(SavedEssay e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('이 자기소개서를 지울까요?'),
        content: const Text('지운 글은 되돌릴 수 없어요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('지우기'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    context.read<AppState>().deleteEssay(e.id);
    Navigator.pop(context);
    showToast(context, '자기소개서를 지웠어요');
  }

  /// 근거 활동의 STAR 보기 (기록을 지웠으면 안내)
  void _showSource(EssaySource s) {
    final r = context.read<AppState>().recordById(s.recordId);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.paper,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.title, style: AppText.h2.copyWith(fontSize: 16)),
              Text('STEP ${s.step} · ${s.date}', style: AppText.caption),
              const SizedBox(height: 12),
              if (r == null)
                Text(
                  '이 활동 기록은 지금은 지워졌어요. 자기소개서를 쓸 때의 제목만 남아 있어요.',
                  style: AppText.small,
                )
              else
                for (final (k, v) in [
                  ('상황', r.star.s),
                  ('목표', r.star.t),
                  ('행동', r.star.a),
                  ('결과', r.star.r),
                ])
                  if (v.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 40,
                            child: Text(
                              k,
                              style: AppText.caption.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              v,
                              style: AppText.small.copyWith(
                                fontSize: 13,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = context.watch<AppState>().essayById(widget.essayId);
    if (e == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('지워진 자기소개서예요')),
      );
    }
    final length = _editing
        ? '${_title.text.trim()}\n${_body.text.trim()}'.trim().runes.length
        : e.length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('자기소개서'),
        actions: [
          IconButton(
            tooltip: '지우기',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(e),
          ),
        ],
      ),
      bottomNavigationBar: BottomBar(
        child: _editing
            ? Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: '취소',
                      variant: ButtonVariant.outline,
                      onPressed: () => setState(() => _editing = false),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AppButton(
                      label: '고친 내용 저장',
                      onPressed: () => _saveEdit(e),
                    ),
                  ),
                ],
              )
            : Row(
                children: [
                  Expanded(
                    child: AppButton(
                      label: '직접 고치기',
                      icon: Icons.edit,
                      variant: ButtonVariant.outline,
                      onPressed: () => _startEdit(e),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AppButton(
                      label: '전체 복사',
                      icon: Icons.copy,
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: e.text));
                        showToast(context, '자기소개서를 복사했어요');
                      },
                    ),
                  ),
                ],
              ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // ── 목표
          const SectionTitle('어디에 낸 글인가요'),
          AppCard(
            color: AppColors.soft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _InfoRow(
                  label: '목표 기업',
                  value: e.company.isEmpty ? '정하지 않음' : e.company,
                ),
                _InfoRow(
                  label: e.job.isEmpty ? '관심 분야' : '지원 직무',
                  value: e.focus.isEmpty ? '-' : e.focus,
                ),
                _InfoRow(label: '회사 유형', value: e.companyType),
                if (isBlind(e.companyType))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '블라인드 채용이라 학교·지역 같은 정보는 빼고 썼어요.',
                      style: AppText.caption.copyWith(fontSize: 11.5),
                    ),
                  ),
              ],
            ),
          ),

          // ── 문항
          const SectionTitle('문항'),
          AppCard(
            color: AppColors.soft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    TagBadge(e.questionKey ?? '회사 문항', tone: BadgeTone.dark),
                    const Spacer(),
                    Text(
                      '$length/${e.limit}자',
                      style: AppText.caption.copyWith(
                        color: length > e.limit
                            ? AppColors.red
                            : AppColors.greenDark,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  e.question,
                  style: AppText.small.copyWith(
                    fontSize: 13,
                    color: AppColors.ink,
                  ),
                ),
              ],
            ),
          ),

          // ── 글
          SectionTitle(
            '자기소개서',
            aside:
                '${_ymd(e.createdAt)} 작성${e.updatedAt != null ? ' · ${_ymd(e.updatedAt!)} 고침' : ''}',
          ),
          AppCard(
            child: _editing
                ? Column(
                    children: [
                      LabeledField(controller: _title, hint: '[소제목]'),
                      const SizedBox(height: 8),
                      LabeledField(controller: _body, hint: '본문', maxLines: 14),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (e.title.isNotEmpty)
                        Text(e.title, style: AppText.bodyBold),
                      const SizedBox(height: 8),
                      SelectableText(
                        e.body,
                        style: AppText.body.copyWith(height: 1.7),
                      ),
                    ],
                  ),
          ),

          // ── 근거 활동
          SectionTitle('근거로 쓴 활동', aside: '${e.usedSources.length}개'),
          if (e.usedSources.isEmpty)
            Text('저장된 근거 활동이 없어요.', style: AppText.small)
          else
            for (final (i, s) in e.usedSources.indexed)
              _SourceTile(index: i + 1, source: s, onTap: () => _showSource(s)),
          if (e.unusedSources.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('골랐지만 글에는 들어가지 않은 활동', style: AppText.caption),
            const SizedBox(height: 6),
            for (final s in e.unusedSources)
              _SourceTile(source: s, onTap: () => _showSource(s), dim: true),
          ],
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 72, child: Text(label, style: AppText.caption)),
        Expanded(
          child: Text(value, style: AppText.bodyBold.copyWith(fontSize: 13.5)),
        ),
      ],
    ),
  );
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({
    this.index,
    required this.source,
    required this.onTap,
    this.dim = false,
  });
  final int? index;
  final EssaySource source;
  final VoidCallback onTap;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final exists =
        context.watch<AppState>().recordById(source.recordId) != null;
    return AppCard(
      margin: const EdgeInsets.only(bottom: 8),
      onTap: onTap,
      color: dim ? AppColors.soft : null,
      child: Row(
        children: [
          if (index != null) ...[
            CircleAvatar(
              radius: 11,
              backgroundColor: AppColors.green,
              child: Text(
                '$index',
                style: AppText.caption.copyWith(
                  color: AppColors.paper,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  source.title,
                  style: AppText.bodyBold.copyWith(
                    fontSize: 13.5,
                    color: dim ? AppColors.muted : null,
                  ),
                ),
                Text(
                  'STEP ${source.step} · ${source.date}${exists ? '' : ' · 지워진 기록'}',
                  style: AppText.caption,
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, size: 18, color: AppColors.subtle),
        ],
      ),
    );
  }
}

/// 경험 리포트의 '저장한 자기소개서' 입구 카드 ('AI로 자기소개서 쓰기' 카드와 같은 모양)
class SavedEssaysEntryCard extends StatelessWidget {
  const SavedEssaysEntryCard({super.key});

  @override
  Widget build(BuildContext context) {
    final essays = context.watch<AppState>().essays;
    final latest = essays.isEmpty ? null : essays.first;
    return AppCard(
      margin: const EdgeInsets.only(top: 8),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const SavedEssaysScreen()),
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
            child: const Icon(Icons.folder_outlined, color: AppColors.green),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('저장한 자기소개서', style: AppText.bodyBold),
                    if (essays.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      TagBadge('${essays.length}', tone: BadgeTone.green),
                    ],
                  ],
                ),
                Text(
                  latest == null
                      ? '아직 없어요 · AI로 쓴 글을 저장하면 여기 모여요'
                      : '최근 · ${latest.targetLabel}',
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
    );
  }
}
