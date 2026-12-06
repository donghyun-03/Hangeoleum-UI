// 팀원 프로필 (STEP 2 에서 사람을 누르면)
//  - 위: 이름 · 소개 · 관심 분야 · 참여 중인 프로젝트
//  - 아래: 지금 '활동 기록' 화면처럼 포트폴리오 / 자기소개서 (그 사람이 눈 표시로 공개한 것만, 보기만)
// 활동제공자가 지원자를 볼 때도 써요: 그 활동(STEP 4)에 제출한 자기소개서는 공개 여부와 상관없이 맨 위에 따로 보여요.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart' show TeamMember;
import '../../models/saved_essay.dart';
import '../../router/routes.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../record/portfolio_section.dart';
import '../record/saved_essays_screen.dart' show SavedEssayListCard;

class MemberProfileScreen extends StatefulWidget {
  const MemberProfileScreen({
    super.key,
    required this.memberId,
    this.submittedEssay,
    this.fallbackName,
    this.title = '팀원 프로필',
  });
  final String memberId;

  /// 활동제공자가 볼 때: 이 활동에 제출한 자기소개서 (지원하며 보낸 사본)
  final SavedEssay? submittedEssay;

  /// 공개 프로필을 못 불러왔을 때 보여 줄 이름 (지원자 목록에서 들어올 때)
  final String? fallbackName;
  final String title;

  @override
  State<MemberProfileScreen> createState() => _MemberProfileScreenState();
}

class _MemberProfileScreenState extends State<MemberProfileScreen> {
  late int _tab = widget.submittedEssay != null ? 1 : 0; // 0 = 포트폴리오, 1 = 자기소개서

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final m = state.memberById(widget.memberId) ??
        (widget.fallbackName == null
            ? null
            : TeamMember(
                id: widget.memberId,
                name: widget.fallbackName!,
                intro: '',
                interests: const [],
                step: 1,
                missionsDone: 0,
                records: 0,
              ));
    if (m == null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: const EmptyState(title: '프로필을 찾을 수 없어요'),
      );
    }
    final submitted = widget.submittedEssay;

    final isMe = m.id == state.user.id;
    final intro = m.intro.isEmpty ? '안녕하세요, ${m.name}입니다.' : m.intro;
    final items = state.portfolioOf(m.id);
    final essays = state.essaysOf(m.id);
    // 내 프로필을 볼 때도 팀원에게 보이는 모습대로 (공개한 것만)
    final shownItems = isMe ? [for (final it in items) if (state.isPublic(it.key)) it] : items;
    final shownEssays = [
      for (final e in isMe ? [for (final e in essays) if (state.isPublic('essay:${e.id}')) e] : essays)
        if (e.id != submitted?.id) e, // 제출한 글은 위에 따로
    ];
    final posts = state.teamPosts
        .where((p) => p.leaderId == m.id || p.memberIds.contains(m.id))
        .toList();

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(child: Avatar(name: m.name, size: 72)),
          const SizedBox(height: 10),
          Center(child: Text(m.name, style: AppText.h2)),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Text(intro, style: AppText.small.copyWith(fontSize: 13), textAlign: TextAlign.center),
          ),
          const SectionTitle('관심 분야'),
          if (m.interests.isEmpty)
            Text('선택한 관심 분야가 없어요.', style: AppText.caption.copyWith(fontSize: 12.5))
          else
            ChipWrap(children: [for (final i in m.interests) TagBadge(i, tone: BadgeTone.gray)]),
          if (posts.isNotEmpty) ...[
            const SectionTitle('참여 중인 프로젝트'),
            for (final p in posts)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  onTap: () => AppNav.toTeamApply(context, p.id),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${p.category} · ${p.current}/${p.max}명', style: AppText.caption.copyWith(fontSize: 11)),
                            const SizedBox(height: 2),
                            Text(p.title, style: AppText.bodyBold),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right, color: AppColors.subtle),
                    ],
                  ),
                ),
              ),
          ],
          const SizedBox(height: 8),
          const Divider(),
          const SizedBox(height: 12),
          Segmented<int>(
            options: [
              (0, '포트폴리오 ${shownItems.length}'),
              (1, '자기소개서 ${shownEssays.length + (submitted != null ? 1 : 0)}'),
            ],
            value: _tab,
            onChanged: (v) => setState(() => _tab = v),
          ),
          const SizedBox(height: 14),
          if (_tab == 0) ...[
            if (shownItems.isEmpty)
              EmptyState(
                icon: Icons.edit_note,
                title: '공개한 포트폴리오가 없어요',
                desc: isMe ? '활동 기록 화면에서 눈 표시를 켜면 다른 사람에게 보여요.' : null,
              )
            else
              PortfolioList(memberId: m.id, items: shownItems),
          ] else ...[
            if (submitted != null) ...[
              Text('이 활동에 제출한 자기소개서', style: AppText.caption.copyWith(color: AppColors.greenDark, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Container(
                key: const ValueKey('member-submitted-essay'),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: Border.all(color: AppColors.green, width: 1.5),
                ),
                child: SavedEssayListCard(
                  essay: submitted,
                  trailing: const TagBadge('제출', tone: BadgeTone.green),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => EssayReadScreen(essay: submitted, owner: m.name)),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (shownEssays.isNotEmpty) Text('공개한 자기소개서', style: AppText.caption),
              const SizedBox(height: 6),
            ],
            if (shownEssays.isEmpty && submitted == null)
              EmptyState(
                icon: Icons.description_outlined,
                title: '공개한 자기소개서가 없어요',
                desc: isMe ? '자기소개서는 기본으로 나만 봐요. 눈 표시를 켜면 다른 사람에게 보여요.' : null,
              )
            else
              for (final e in shownEssays)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SavedEssayListCard(
                    essay: e,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(builder: (_) => EssayReadScreen(essay: e, owner: m.name)),
                    ),
                  ),
                ),
          ],
          if (findMember(m.id) == null && !isMe)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                '${m.name}님이 공개한 것만 보여요.',
                style: AppText.caption.copyWith(fontSize: 11.5),
                textAlign: TextAlign.center,
              ),
            ),
        ],
      ),
    );
  }
}

/// 다른 사람의 자기소개서 보기 (읽기만) — 팀원이 공개한 글 · 지원자가 제출한 글
class EssayReadScreen extends StatelessWidget {
  const EssayReadScreen({super.key, required this.essay, required this.owner});
  final SavedEssay essay;
  final String owner;

  @override
  Widget build(BuildContext context) {
    final e = essay;
    return Scaffold(
      appBar: AppBar(title: Text('$owner님의 자기소개서')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(e.targetLabel, style: AppText.caption.copyWith(color: AppColors.greenDark, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(e.question, style: AppText.small),
          const SizedBox(height: 14),
          if (e.title.isNotEmpty) ...[
            Text(e.title, style: AppText.title),
            const SizedBox(height: 8),
          ],
          SelectableText(e.body, style: AppText.body.copyWith(height: 1.7)),
          if (e.usedSources.isNotEmpty) ...[
            const SectionTitle('근거로 쓴 활동'),
            for (final s in e.usedSources)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('· ${s.title} (STEP ${s.step})', style: AppText.small),
              ),
          ],
        ],
      ),
    );
  }
}
