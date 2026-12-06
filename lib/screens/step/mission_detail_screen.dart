// STEP 1 미션 상세 — STEP 1 미션 줄을 누르면 진입 (STEP 2·3 상세처럼 새 화면)
// 위:   요약 카드 (STEP 1 · 분류 · 상태 · 미션 이름 · 소요 시간)
// 가운데: 어떤 활동인가요? → 들어가는 곳(주소 복사) → 이렇게 해 보세요(방법 단계) → 팁
// 하단 고정: 시작하기 / 완료하기 · 기록하기
// 내용은 data/mission_guides.dart 에 미션마다 직접 적어 둡니다.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/mission_guides.dart';
import '../../models/models.dart';
import '../../router/routes.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

class MissionDetailScreen extends StatelessWidget {
  const MissionDetailScreen({super.key, required this.missionId});
  final String missionId;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final i = state.missions.indexWhere((m) => m.id == missionId);
    if (i < 0) {
      return Scaffold(
        appBar: AppBar(title: const Text('미션 상세')),
        body: const EmptyState(
          icon: Icons.search_off,
          title: '미션을 찾을 수 없어요',
          desc: '삭제되었거나 바뀐 미션일 수 있어요.',
        ),
      );
    }
    final m = state.missions[i];
    final scrapped = state.isScrapped(m.id);
    final guide = kMissionGuides[m.id];

    return Scaffold(
      appBar: AppBar(
        title: const Text('미션 상세'),
        actions: [
          IconButton(
            tooltip: scrapped ? '스크랩 취소' : '스크랩',
            onPressed: () {
              state.toggleScrap(m.id);
              showToast(context, scrapped ? '스크랩을 취소했어요' : '스크랩했어요. 전체 > 활동 스크랩에서 모아 볼 수 있어요');
            },
            icon: Icon(scrapped ? Icons.bookmark : Icons.bookmark_border, color: scrapped ? AppColors.green : AppColors.muted),
          ),
        ],
      ),
      bottomNavigationBar: BottomBar(child: _Actions(m: m)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _Summary(m: m),
          if (guide == null) ...[
            const SectionTitle('어떤 활동인가요?'),
            Text('설명을 준비하고 있어요.', style: AppText.small),
          ] else ...[
            const SectionTitle('어떤 활동인가요?'),
            Text(guide.about, style: _bodyText),
            if (guide.placeName != null) ...[
              const SectionTitle('들어가는 곳'),
              _Place(name: guide.placeName!, url: guide.placeUrl),
            ],
            const SectionTitle('이렇게 해 보세요'),
            for (var i = 0; i < guide.steps.length; i++)
              _StepRow(no: i + 1, text: guide.steps[i]),
            if (guide.tip != null) ...[
              const SizedBox(height: 12),
              AppCard(
                color: AppColors.soft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.lightbulb_outline,
                      size: 18,
                      color: AppColors.green,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        guide.tip!,
                        style: AppText.small.copyWith(fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

final _bodyText = AppText.body.copyWith(fontSize: 13.5);

// ───────────────────────── 위: 요약 카드

class _Summary extends StatelessWidget {
  const _Summary({required this.m});
  final Mission m;

  @override
  Widget build(BuildContext context) {
    final (statusText, statusTone) = switch (m.status) {
      MissionStatus.todo => ('시작 전', BadgeTone.gray),
      MissionStatus.doing => ('진행 중', BadgeTone.green),
      MissionStatus.done => ('완료', BadgeTone.gray),
    };
    final due = m.due;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const TagBadge('STEP 1', tone: BadgeTone.dark),
              TagBadge(statusText, tone: statusTone),
              Text(m.category, style: AppText.caption.copyWith(fontSize: 11)),
            ],
          ),
          const SizedBox(height: 8),
          Text(m.title, style: AppText.h2),
          const SizedBox(height: 4),
          Text(
            [
              '${m.minutes}분 정도',
              if (due != null)
                '마감 ${due.year}-${_two(due.month)}-${_two(due.day)}',
            ].join(' · '),
            style: AppText.small,
          ),
        ],
      ),
    );
  }
}

String _two(int v) => v.toString().padLeft(2, '0');

// ───────────────────────── 가운데: 들어가는 곳 · 방법 단계

class _Place extends StatelessWidget {
  const _Place({required this.name, this.url});
  final String name;
  final String? url;

  Future<void> _openUrl(BuildContext context, String rawUrl) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || !uri.hasScheme) {
      if (context.mounted) {
        showToast(context, '올바른 링크 형식이 아니에요');
      }
      return;
    }

    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      showToast(context, '링크를 열지 못했어요');
    }
  }

  @override
  Widget build(BuildContext context) {
    final targetUrl = url;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
      onTap: targetUrl == null ? null : () => _openUrl(context, targetUrl),
      child: Row(
        children: [
          const Icon(Icons.language, size: 18, color: AppColors.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: AppText.bodyBold.copyWith(fontSize: 13.5)),
                if (targetUrl != null)
                  Text(
                    targetUrl,
                    style: AppText.caption.copyWith(
                      color: AppColors.greenDark,
                      decoration: TextDecoration.underline,
                    ),
                  ),
              ],
            ),
          ),
          if (targetUrl != null)
            IconButton(
              tooltip: '주소 복사',
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: targetUrl));
                if (context.mounted) {
                  showToast(context, '주소를 복사했어요');
                }
              },
              icon: const Icon(Icons.copy, size: 18, color: AppColors.muted),
            ),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.no, required this.text});
  final int no;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.greenLight,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$no',
              style: AppText.caption.copyWith(
                fontSize: 11.5,
                color: AppColors.greenDark,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: _bodyText)),
        ],
      ),
    );
  }
}

// ───────────────────────── 하단 고정 버튼

class _Actions extends StatelessWidget {
  const _Actions({required this.m});
  final Mission m;

  void _record(BuildContext context) =>
      AppNav.toRecordWrite(context, missionId: m.id, title: m.title, step: 1);

  @override
  Widget build(BuildContext context) {
    final state = context.read<AppState>();
    switch (m.status) {
      case MissionStatus.todo:
        return AppButton(
          label: '시작하기',
          onPressed: () {
            state.startMission(m.id);
            showToast(context, '미션을 시작했어요');
          },
        );
      case MissionStatus.doing:
        return Row(
          children: [
            AppButton(
              label: '기록하기',
              icon: Icons.edit_outlined,
              expand: false,
              variant: ButtonVariant.outline,
              onPressed: () => _record(context),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AppButton(
                label: '완료하기',
                onPressed: () {
                  state.updateMission(
                    m.id,
                    (x) => x.copyWith(status: MissionStatus.done),
                  );
                  showToast(context, '미션을 완료했어요. 기록도 남겨 보세요');
                },
              ),
            ),
          ],
        );
      case MissionStatus.done:
        return AppButton(
          label: '기록하기',
          icon: Icons.edit_outlined,
          onPressed: () => _record(context),
        );
    }
  }
}
