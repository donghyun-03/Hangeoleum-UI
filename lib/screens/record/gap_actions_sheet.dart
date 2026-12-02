// 경험 리포트 '보완할 점'을 누르면 뜨는 창 — 그 역량의 근거 기록을 채울 수 있는 길을 골라요.
//   ① 이 역량에 맞는 활동 (STEP 1 미션 · STEP 2 팀 모집 글 · STEP 3 프로그램 · STEP 4 공고) → 바로 그 활동의 상세 화면
//   ② 이미 해 본 경험이 있으면 → 바로 기록하기
//   ③ 그 STEP 의 활동 전체 보기
// 활동은 역량 낱말(아래 _searchWords + 역량 이름)이 제목·분야·소개에 많이 들어간 순으로 최대 3개 고르고,
// 맞는 게 없으면 그 STEP 의 활동을 그대로 보여 줘요.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/mission_guides.dart';
import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../router/routes.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

/// 역량 → 이런 낱말이 들어간 활동이 그 역량의 근거가 되기 좋아요
const _searchWords = {
  '꾸준함': ['매일', '매주', '습관', '루틴', '기록', '아침', '산책', '정리', '출석', '4주'],
  '소통·발표': ['발표', '스피치', '말하기', '소통', '상담', '모임', '토론', '면접', '설명'],
  '데이터 활용': ['엑셀', '데이터', '컴퓨터', '컴활', '코딩', '디지털', '분석', '시트', 'IT', 'AI'],
  '문제 해결': ['개선', '해결', '아이디어', '공모전', '해커톤', '프로젝트', '창업', '자동화'],
  '협업': ['팀', '함께', '프로젝트', '스터디', '동아리', '모임', '봉사', '협업'],
};

const _stepNames = {1: '작은 미션', 2: '팀 · 모임', 3: '교육 · 프로그램', 4: '채용 공고'};

/// 이동할 수 있는 활동 하나
typedef _Pick = ({int step, String title, String sub, int score, Future<void> Function(BuildContext) open});

/// [goStep] 은 'STEP n 전체 보기'를 눌렀을 때 (리포트 화면이 탭 이동을 맡아요)
Future<void> showGapActions(
  BuildContext context, {
  required String skill,
  required String todo,
  int? step,
  required void Function(int step) goStep,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.paper,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.lg))),
      builder: (_) => _GapActionsSheet(host: context, skill: skill, todo: todo, step: step, goStep: goStep),
    );

class _GapActionsSheet extends StatelessWidget {
  const _GapActionsSheet({required this.host, required this.skill, required this.todo, this.step, required this.goStep});

  /// 리포트 화면의 context (창을 닫은 뒤 여기서 다음 화면을 열어요)
  final BuildContext host;
  final String skill;
  final String todo;
  final int? step;
  final void Function(int step) goStep;

  List<String> get _words => {
        ...?_searchWords[skill],
        for (final w in skill.split(RegExp(r'[\s·/,]+'))) if (w.length >= 2) w,
      }.toList();

  int _score(String text) => _words.where(text.contains).length;

  /// 한 STEP 에서 갈 수 있는 활동 전부 (score = 역량 낱말이 들어간 수)
  List<_Pick> _picksOf(AppState state, int s) => switch (s) {
        1 => [
            for (final m in state.missions.where((m) => m.status != MissionStatus.done))
              (
                step: 1,
                title: m.title,
                sub: '${m.category} · ${m.minutes}분',
                score: _score('${m.title} ${m.category} ${kMissionGuides[m.id]?.about ?? ''} ${kMissionGuides[m.id]?.placeName ?? ''}'),
                open: (BuildContext c) => AppNav.toMissionDetail(c, m.id),
              ),
          ],
        2 => [
            for (final p in state.teamPosts.where((p) => !p.isFull && !state.isMyPost(p)))
              (
                step: 2,
                title: p.title,
                sub: '${p.category} · ${p.current}/${p.max}명 · ${p.mode}',
                score: _score('${p.title} ${p.category} ${p.desc} ${p.description} ${p.wantedRoles.join(' ')}'),
                open: (BuildContext c) => AppNav.toTeamApply(c, p.id),
              ),
          ],
        _ => [
            for (final o in mockOpportunities.where((o) => o.step == s))
              (
                step: s,
                title: o.title,
                sub: '${o.org} · ${o.ddayLabel}',
                score: _score('${o.title} ${o.field} ${o.org} ${o.requirements.join(' ')}'),
                open: (BuildContext c) => AppNav.toProgramDetail(c, o.id),
              ),
          ],
      };

  /// 역량 낱말이 맞는 활동 최대 3개 (STEP 이 정해져 있으면 그 STEP 안에서만)
  List<_Pick> _candidates(AppState state) {
    final s = step;
    final all = [for (final x in (s == null ? const [1, 2, 3, 4] : [s])) ..._picksOf(state, x)];
    final matched = all.where((p) => p.score > 0).toList()..sort((a, b) => b.score.compareTo(a.score));
    return matched.take(3).toList();
  }

  /// 맞는 활동이 없을 때: 그 STEP 의 활동 앞에서 3개
  List<_Pick> _fallback(AppState state) {
    final s = step;
    return s == null ? const [] : _picksOf(state, s).take(3).toList();
  }

  void _go(BuildContext sheet, Future<void> Function(BuildContext) open) {
    Navigator.pop(sheet);
    open(host);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final picks = _candidates(state);
    final fallback = picks.isEmpty ? _fallback(state) : const <_Pick>[];
    final list = picks.isNotEmpty ? picks : fallback;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$skill 근거 채우기', style: AppText.h2.copyWith(fontSize: 16)),
          const SizedBox(height: 4),
          Text('추천: $todo', style: AppText.small),
          const SizedBox(height: 16),

          // ① 맞는 활동 → 상세
          if (list.isNotEmpty) ...[
            Text(
              picks.isNotEmpty ? '$skill 경험을 쌓기 좋은 활동' : 'STEP $step ${_stepNames[step] ?? ''}에서 해 볼 만한 활동',
              style: AppText.caption.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            for (final p in list)
              AppCard(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                onTap: () => _go(context, p.open),
                child: Row(children: [
                  TagBadge('STEP ${p.step}', tone: BadgeTone.green),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.title, style: AppText.bodyBold.copyWith(fontSize: 13.5), maxLines: 2, overflow: TextOverflow.ellipsis),
                      Text(p.sub, style: AppText.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ]),
                  ),
                  const Icon(Icons.chevron_right, size: 18, color: AppColors.subtle),
                ]),
              ),
            Text('활동을 마치고 기록하면 리포트의 근거가 돼요.', style: AppText.caption.copyWith(fontSize: 11.5)),
            const SizedBox(height: 16),
          ],

          // ② 이미 해 본 경험 → 바로 기록
          AppButton(
            label: '이미 해 본 경험이 있어요 · 바로 기록하기',
            icon: Icons.edit_note,
            variant: ButtonVariant.outline,
            onPressed: () => _go(context, (c) => AppNav.toRecordWrite(c, step: step ?? state.user.currentStep)),
          ),

          // ③ STEP 전체
          if (step != null) ...[
            const SizedBox(height: 4),
            Center(
              child: TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  goStep(step!);
                },
                child: Text('STEP $step ${_stepNames[step] ?? ''} 전체 보기', style: const TextStyle(fontSize: 12.5, color: AppColors.subtle)),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}
