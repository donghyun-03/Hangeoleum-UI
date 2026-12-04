// 검색(전체) 탭 — 모든 기능을 찾아 해당 화면으로 이동
// 맨 위: 검색창 → 프로필 카드(홈에서 옮겨옴: 내 정보 · 내 정보 수정 · 목표·진단 기준 변경) → 전체 서비스
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../router/main_tabs.dart';
import '../../router/routes.dart';
import '../../services/llm_client.dart' show hasLlmKey;
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../profile/profile_edit_screen.dart';

class AllScreen extends StatefulWidget {
  const AllScreen({super.key});

  @override
  State<AllScreen> createState() => _AllScreenState();
}

class _AllScreenState extends State<AllScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// 탭 밖(다른 화면 위)에서 열렸으면 탭 이동 전에 메인으로 되돌아감
  void _goTab(MainTab tab, {int? step}) {
    Navigator.popUntil(context, (r) => r.isFirst);
    context.read<MainTabs>().go(tab, step: step);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final q = _search.text.trim();

    final services = <(IconData, String, String, VoidCallback)>[
      (
        Icons.edit_note,
        '활동 기록',
        '오늘 한 일을 STAR로 정리',
        () => Navigator.pushNamed(context, Routes.recordList),
      ),
      (
        Icons.folder_outlined,
        '내 경험 정리',
        '경험 리포트 · 포트폴리오 · 자기소개서',
        () => AppNav.toComingSoon(context, '내 경험 정리'),
      ),
      (
        Icons.emoji_events_outlined,
        '활동',
        '공모전 · 캠프 · 대외활동 모아보기',
        () => _goTab(MainTab.step, step: 3),
      ),
      (
        Icons.work_outline,
        '채용',
        '나에게 맞는 채용 공고 찾아보기',
        () => _goTab(MainTab.step, step: 4),
      ),
      (
        Icons.bookmark_border,
        '활동 스크랩',
        '스크랩한 활동 · 지원 현황',
        () => Navigator.pushNamed(context, Routes.scrap),
      ),
      (
        Icons.groups_outlined,
        '미니 프로젝트',
        '모여서 2-3명이 4주 도전',
        () => _goTab(MainTab.step, step: 2),
      ),
      (
        Icons.notifications_none,
        '알림',
        '맞춤 알림 · 마감 임박 소식',
        () => Navigator.pushNamed(context, Routes.notifications),
      ),
      if (!state.isInstitution)
        (
          Icons.key_outlined,
          'AI 연결',
          hasLlmKey ? '지금: ${state.aiSourceLabel}' : '내 AI 키를 넣고 STAR 정리·추천·자기소개서 쓰기',
          () => Navigator.pushNamed(context, Routes.aiSettings),
        ),
      if (state.isInstitution)
        (
          Icons.add_box_outlined,
          '프로그램 등록',
          '기관 프로그램 · 채용 공고 올리기',
          () => Navigator.pushNamed(context, Routes.programRegister),
        ),
    ];
    final shownServices = services
        .where((s) => q.isEmpty || '${s.$2} ${s.$3}'.contains(q))
        .toList();
    final results = q.isEmpty
        ? <Opportunity>[]
        : mockOpportunities.where((o) => o.title.contains(q)).toList();

    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        title: const Text('전체'),
        centerTitle: false,
        titleSpacing: 20,
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          SearchField(
            controller: _search,
            hint: '서비스, 활동, 채용 검색',
            onChanged: (_) => setState(() {}),
          ),
          if (q.isEmpty) ...[
            const SizedBox(height: 14),
            const _ProfileCard(),
          ],
          if (results.isNotEmpty) ...[
            SectionTitle('활동 · 채용', aside: '${results.length}건'),
            for (final o in results)
              AppCard(
                onTap: () => AppNav.toProgramDetail(context, o.id),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${kindLabel[o.kind]} · ${o.ddayLabel}',
                      style: AppText.caption.copyWith(fontSize: 11),
                    ),
                    Text(o.title, style: AppText.bodyBold),
                  ],
                ),
              ),
          ],
          if (q.isNotEmpty && shownServices.isEmpty && results.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 60),
              child: Column(
                children: [
                  Icon(Icons.search, size: 48, color: AppColors.dim),
                  const SizedBox(height: 16),
                  Text(
                    '검색 결과가 없어요',
                    style: AppText.bodyBold.copyWith(
                      fontSize: 16,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            )
          else ...[
            if (shownServices.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 20, bottom: 10),
                child: Text(
                  q.isEmpty ? '전체 서비스' : '서비스',
                  style: AppText.bodyBold.copyWith(fontSize: 16),
                ),
              ),
            Column(
              children: [
                for (var i = 0; i < shownServices.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    leading: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.soft,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(shownServices[i].$1, color: AppColors.ink),
                    ),
                    title: Text(
                      shownServices[i].$2,
                      style: AppText.bodyBold.copyWith(fontSize: 15),
                    ),
                    subtitle: Text(
                      shownServices[i].$3,
                      style: AppText.caption.copyWith(fontSize: 12.5),
                    ),
                    trailing: const Icon(
                      Icons.chevron_right,
                      color: AppColors.dim,
                    ),
                    onTap: shownServices[i].$4,
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}


/// 홈에서 옮겨온 프로필 카드.
/// 위: 아바타 · 이름 · 목표 (누르면 내 정보)
/// 아래: 빠른 설정 2분할 (내 정보 수정 | 목표·진단 기준 변경). 기관은 진단 기준이 없어 '내 정보 수정'만 보입니다.
class _ProfileCard extends StatelessWidget {
  const _ProfileCard();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final user = state.user;
    final isInstitution = state.isInstitution;

    // 청년: 성을 뺀 이름 + 님 (예: 김민우 → 민우님). 기관: 기관 이름 그대로.
    final givenName = user.name.length > 1 ? user.name.substring(1) : user.name;
    final displayName = isInstitution ? user.name : '$givenName님';
    final avatarText = user.name.isEmpty ? '?' : user.name.substring(0, 1);
    final targetLabel = isInstitution ? null : state.readiness.target.label;

    void openEdit() => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const ProfileEditScreen()),
        );

    return AppCard(
      margin: EdgeInsets.zero,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => Navigator.pushNamed(context, Routes.profile),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: AppColors.greenLight,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      avatarText,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: AppColors.greenDark,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.h2.copyWith(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (targetLabel != null) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.soft,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: AppColors.line),
                              ),
                              child: Text(
                                '$targetLabel 목표',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.caption.copyWith(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.muted,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '내 정보',
                    style: AppText.caption.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: AppColors.subtle,
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Container(
            color: AppColors.soft.withValues(alpha: 0.6),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _QuickAction(
                      icon: Icons.manage_accounts_outlined,
                      label: '내 정보 수정',
                      onTap: openEdit,
                    ),
                  ),
                  if (!isInstitution) ...[
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: _QuickAction(
                        icon: Icons.tune,
                        label: '목표·진단 기준 변경',
                        onTap: () => Navigator.pushNamed(
                          context,
                          Routes.diagnosisEdit,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: AppColors.muted),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.bodyBold.copyWith(
                  fontSize: 12,
                  color: AppColors.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
