import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/mock_data.dart';
import '../../router/routes.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

class MemberProfileScreen extends StatelessWidget {
  const MemberProfileScreen({super.key, required this.memberId});
  final String memberId;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final m = state.memberById(memberId);
    if (m == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('팀원 프로필')),
        body: const EmptyState(title: '프로필을 찾을 수 없어요'),
      );
    }

    final intro = m.intro.isEmpty ? '안녕하세요, ${m.name}입니다.' : m.intro;
    final missions = state.doneMissionsOf(m.id);
    final records = state.recordsOf(m.id);
    final posts = state.teamPosts
        .where((p) => p.leaderId == m.id || p.memberIds.contains(m.id))
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('팀원 프로필')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(child: Avatar(name: m.name, size: 72)),
          const SizedBox(height: 10),
          Center(child: Text(m.name, style: AppText.h2)),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Text(
              intro,
              style: AppText.small.copyWith(fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 16),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                _StatButton(
                  n: missions.length,
                  label: '완료한 미션',
                  onTap: () => AppNav.toMemberActivity(context, m.id),
                ),
                _StatButton(
                  n: records.length,
                  label: '활동 기록',
                  onTap: () => AppNav.toMemberActivity(context, m.id, tab: 1),
                ),
              ],
            ),
          ),
          const SectionTitle('관심 분야'),
          if (m.interests.isEmpty)
            Text(
              '선택한 관심 분야가 없어요.',
              style: AppText.caption.copyWith(fontSize: 12.5),
            )
          else
            ChipWrap(
              children: [
                for (final i in m.interests) TagBadge(i, tone: BadgeTone.gray),
              ],
            ),
          const SizedBox(height: 16),
          const Divider(),
          const SectionTitle('참여 중인 프로젝트'),
          if (posts.isEmpty)
            Text(
              '참여 중인 프로젝트가 없어요.',
              style: AppText.caption.copyWith(fontSize: 12.5),
            ),
          for (final p in posts)
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${p.category} · ${p.current}/${p.max}명',
                    style: AppText.caption.copyWith(fontSize: 11),
                  ),
                  const SizedBox(height: 4),
                  Text(p.title, style: AppText.bodyBold),
                  const SizedBox(height: 8),
                  AppButton(
                    label: '모집 글 보기',
                    small: true,
                    expand: false,
                    onPressed: () => AppNav.toTeamApply(context, p.id),
                  ),
                ],
              ),
            ),
          const SectionTitle('최근 활동 기록'),
          if (records.isEmpty)
            Text(
              '아직 활동 기록이 없어요.',
              style: AppText.caption.copyWith(fontSize: 12.5),
            ),
          for (final r in records.take(2))
            AppCard(
              onTap: () => AppNav.toMemberActivity(context, m.id, tab: 1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      TagBadge('STEP ${r.step}', tone: BadgeTone.gray),
                      const SizedBox(width: 6),
                      Text(
                        r.date,
                        style: AppText.caption.copyWith(fontSize: 11),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(r.title, style: AppText.bodyBold),
                  Text(
                    r.star.r,
                    style: AppText.small.copyWith(fontSize: 12),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          if (findMember(m.id) == null && m.id != state.user.id)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                '활동 기록은 이 사람이 내 모집 글에 신청하며 함께 보낸 것만 보여요.',
                style: AppText.caption.copyWith(fontSize: 11.5),
                textAlign: TextAlign.center,
              ),
            ),
        ],
      ),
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
