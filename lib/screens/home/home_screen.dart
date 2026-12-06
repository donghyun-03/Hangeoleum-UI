// 메인(홈) — 구조 3안: 부족한 것만 추천
// 나의 역량(큰 원형 준비도 + 점수별 문구 + 준비도 자세히 보기 + 능력치 펼치기. 준비도·5개 항목은 AI 판단) / 튜토리얼 박스 / 나의 활동(STEP 낮은 순) / AI 추천 활동 순서로 표시합니다.
// 프로필(내 정보)은 홈이 아니라 '전체' 탭 맨 위 프로필 카드로 옮겼습니다. 알림 벨은 없앴습니다.
// 활동: STEP 1 미션, STEP 2 승인된 팀 활동, STEP 3·4 지원했거나 '활동에 추가'한 공고를 모아 보여줍니다.
// 활동을 완료(체크)하면 "활동을 기록할까요?" 를 묻고, 예를 누르면 제목에 활동 이름이 들어간 기록 쓰기로 갑니다.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../models/team_models.dart';
import '../../router/routes.dart';
import '../application/submit_essay_screen.dart';
import '../institution/program_applicants_screen.dart';
import '../institution/program_register_screen.dart';
import '../profile/profile_screen.dart' show ProfileFocus;
import '../record/record_write_screen.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../services/readiness_service.dart';
import '../../widgets/home/readiness_card.dart';
import '../../widgets/home/recommended_section.dart';
import '../../widgets/home/tutorial_box.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.scrollController});

  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        titleSpacing: 16,
        title: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: AppColors.green,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Image.asset(
                'assets/images/logo.png',
                width: 80,
                height: 80,
                fit: BoxFit.contain,
                semanticLabel: '앱 로고',
              ),
            ),
            const SizedBox(width: 6),
            const Text('한걸음'),
          ],
        ),
        actions: [
          IconButton(
            key: const ValueKey('home-notifications'),
            tooltip: '알림',
            icon: const Icon(Icons.notifications_none),
            onPressed: () => Navigator.pushNamed(context, Routes.notifications),
          ),
          // 활동제공자 계정만: 일반 화면 ↔ 활동제공자 화면
          if (state.isProvider)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                key: const ValueKey('provider-switch'),
                onPressed: () => state.setProviderMode(!state.providerMode),
                icon: Icon(state.providerMode ? Icons.person_outline : Icons.storefront_outlined, size: 18),
                label: Text(state.providerMode ? '일반 화면' : '활동제공자'),
              ),
            ),
        ],
      ),
      body: ListView(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        children: [
          if (state.isInstitution)
            const _InstitutionHome()
          else
            const _YouthHome(),
        ],
      ),
    );
  }
}

/// 홈 표시용 데이터입니다.
class _HomeActivity {
  const _HomeActivity({
    required this.id,
    required this.step,
    required this.title,
    required this.detail,
    required this.statusLabel,
    required this.onToggleDone,
    this.done = false,
  });

  final String id;
  final int step;
  final String title;
  final String detail;
  final String statusLabel;
  final bool done;
  final VoidCallback onToggleDone;
}

class _YouthHome extends StatelessWidget {
  const _YouthHome();

  List<_HomeActivity> _collectActivities(AppState state) {
    final activities = <_HomeActivity>[];

    // STEP 1: 기존 미션 상태로 완료 여부를 관리합니다.
    for (final mission in state.missions) {
      if (mission.status == MissionStatus.todo) continue;

      final done = mission.status == MissionStatus.done;
      final due = mission.due;

      activities.add(
        _HomeActivity(
          id: mission.id,
          step: 1,
          title: mission.title,
          detail: [
            '${mission.minutes}분',
            mission.category,
            if (due != null) '~${due.month}/${due.day}',
          ].join(' · '),
          statusLabel: done ? '완료' : '진행 중',
          done: done,
          onToggleDone: () {
            state.updateMission(mission.id, (currentMission) {
              if (currentMission.status == MissionStatus.todo) {
                return currentMission;
              }

              return currentMission.copyWith(
                status: currentMission.status == MissionStatus.done
                    ? MissionStatus.doing
                    : MissionStatus.done,
              );
            });
          },
        ),
      );
    }

    // STEP 2: 내 팀 프로젝트를 홈에 표시합니다. (서버 글 포함, AppState.homeTeams)
    //  - 팀원: 팀장이 내 신청을 수락했을 때
    //  - 팀장: 내 모집 글은 모집 중이어도 바로 (모집 상태를 같이 보여 줌)
    // 승인 여부와 활동 완료 여부는 별도로 관리합니다.
    for (final post in state.homeTeams) {
      final done = state.isHomeActivityDone(step: 2, activityId: post.id);

      activities.add(
        _HomeActivity(
          id: post.id,
          step: 2,
          title: post.title,
          detail: [
            if (state.isMyPost(post)) '팀장 · ${post.recruitLabel}',
            post.category,
            '${post.weeks}주',
            '주 ${post.perWeek}회',
            post.mode,
          ].join(' · '),
          statusLabel: done ? '완료' : '진행 중',
          done: done,
          onToggleDone: () {
            state.toggleHomeActivityDone(step: 2, activityId: post.id);
          },
        ),
      );
    }

    // STEP 3·4 홈 추가 조건:
    // 지원한 공고(appliedScraps) 또는 홈 추천에서 "활동에 추가"한 공고를 표시합니다.
    // 지원한 공고는 스크랩을 지웠어도 지원현황에 남으므로 appliedScraps 로 읽습니다.
    final appliedIds = state.appliedScraps
        .map((scrap) => scrap.opportunityId)
        .toSet();

    for (final opportunity in mockOpportunities) {
      final isApplied = appliedIds.contains(opportunity.id);
      final isAdded = state.isHomeOpportunityAdded(opportunity.id);

      if (!isApplied && !isAdded) continue;

      if (opportunity.step != 3 && opportunity.step != 4) {
        continue;
      }

      final done = state.isHomeActivityDone(
        step: opportunity.step,
        activityId: opportunity.id,
      );

      activities.add(
        _HomeActivity(
          id: opportunity.id,
          step: opportunity.step,
          title: opportunity.title,
          detail: [
            opportunity.org,
            if (opportunity.region.isNotEmpty) opportunity.region,
          ].join(' · '),
          statusLabel: done ? '완료' : '진행 중',
          done: done,
          onToggleDone: () {
            state.toggleHomeActivityDone(
              step: opportunity.step,
              activityId: opportunity.id,
            );
          },
        ),
      );
    }

    // STEP 1은 todo로 변경되어 위의 미션 수집 단계에서 제외됩니다.
    // STEP 2~4는 활동을 그만둔 경우 참여 활동 목록에서 제외합니다.
    return activities.where((activity) {
      return !state.isActivityStopped(
        step: activity.step,
        activityId: activity.id,
      );
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final activities = _collectActivities(state);
    final readiness = state.readiness;
    // 처음 들어왔거나 재료(진단 답·성적·자격증·기록·활동 완료)가 바뀌었다고 표시된 경우에만 AI 에게 다시 맡깁니다.
    // 그 밖에는 저장된 준비도를 그대로 보여 주고 아무것도 안 해요.
    // 추천 활동도 같은 방식 (준비도 판단이 끝난 뒤에 고릅니다)
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await state.refreshReadiness();
      await state.refreshRecommendations();
    });

    // 완료된 활동은 홈 목록에서 숨기고, 진행 중인 활동만 STEP 순으로 표시합니다.
    final ongoing = activities.where((activity) => !activity.done).toList()
      ..sort(_compareByStep);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 나의 역량: 위에 여백을 두어 조금 아래에서 시작합니다.
        // 큰 원형 준비도 + 점수별 문구 → 준비도 자세히 보기 → 눌러서 능력치 펼침.
        // 준비도·항목은 AI 판단 (키가 없으면 규칙 계산). 기준은 진단 답에서 읽습니다.
        const SizedBox(height: 20),
        _SectionHeader(
          title: '나의 역량',
          trailing: InkWell(
            onTap: () => Navigator.pushNamed(context, Routes.diagnosisEdit),
            child: TagBadge(
              '${readiness.target.label} 기준',
              tone: BadgeTone.gray,
            ),
          ),
        ),
        const SizedBox(height: 10),
        _AbilityCard(data: _buildAbilityData(state, readiness)),

        // 튜토리얼(학점·어학·첫 기록·진단) · 단계 올리기 · 직무 정하기 — 해당할 때만 보입니다.
        const SizedBox(height: 12),
        const TutorialBox(),
        const StageUpCard(),
        const DirectionCard(),

        // 나의 활동: 기존 활동 행(설명 · STEP 칩 · 상태)을 그대로 사용합니다.
        // 나의 활동: 기존 활동 행(설명 · STEP 칩 · 상태)을 그대로 사용합니다.
        const SizedBox(height: 12),
        _SectionHeader(
          title: '나의 활동',
          count: ongoing.length,
          trailing: IconButton(
            tooltip: '내 활동',
            onPressed: () => AppNav.toMemberActivity(context, state.user.id),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(
              Icons.folder_open_outlined,
              size: 19,
              color: AppColors.subtle,
            ),
          ),
        ),
        const SizedBox(height: 10),
        _ActivityList(
          activities: ongoing,
          showStep: true,
          emptyMessage: '아직 시작한 활동이 없어요. 아래 추천 활동을 추가해 보세요.',
        ),

        // AI 추천 활동: 옆으로 밀어 보고, 버튼으로 활동에 추가합니다.
        const SizedBox(height: 24),
        _SectionHeader(
          title: 'AI 추천 활동',
          // 키 없이 실행하거나 AI 가 실패하면 규칙 추천이라고 알려 줍니다.
          trailing: state.recommendationsLoading
              ? Text('AI가 고르는 중…', style: AppText.caption)
              : (state.recommendationsFromAi
                    ? null
                    : const TagBadge('AI 아님 · 기본 추천', tone: BadgeTone.gray)),
        ),
        const SizedBox(height: 10),
        const RecommendedSection(),
      ],
    );
  }
}

/// STEP이 낮은 순, 같은 STEP이면 제목순으로 정렬합니다.
int _compareByStep(_HomeActivity a, _HomeActivity b) {
  final stepOrder = a.step.compareTo(b.step);
  return stepOrder != 0 ? stepOrder : a.title.compareTo(b.title);
}

class _ActivityList extends StatelessWidget {
  const _ActivityList({
    required this.activities,
    required this.emptyMessage,
    this.showStep = false,
  });

  final List<_HomeActivity> activities;
  final String emptyMessage;
  final bool showStep;

  @override
  Widget build(BuildContext context) {
    if (activities.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text(emptyMessage, style: AppText.small),
      );
    }

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        children: [
          for (var index = 0; index < activities.length; index++) ...[
            if (index > 0) const Divider(),
            _ActivityRow(activity: activities[index], showStep: showStep),
          ],
        ],
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.activity, required this.showStep});

  final _HomeActivity activity;
  final bool showStep;

  /// 줄을 누르면 상세: STEP 1 미션 상세 · STEP 2 팀 모집글 · STEP 3·4 프로그램 상세
  void _openDetail(BuildContext context) {
    switch (activity.step) {
      case 1:
        AppNav.toMissionDetail(context, activity.id);
      case 2:
        AppNav.toTeamApply(context, activity.id);
      default:
        AppNav.toProgramDetail(context, activity.id);
    }
  }

  /// 완료 체크 → "활동을 기록할까요?" → 예: 활동 이름이 제목에 들어간 기록 쓰기로 이동
  /// (완료 취소일 때는 묻지 않아요)
  Future<void> _toggleDone(BuildContext context) async {
    final wasDone = activity.done;
    // 채용 공고(STEP 4) 완료 = 지원 완료: 어떤 자기소개서를 냈는지 고르는 화면 → 취업 지원현황
    if (!wasDone && activity.step == 4) {
      await completeJobActivity(context, activity.id);
      return;
    }
    activity.onToggleDone();
    if (wasDone) return;

    // 완료하면 이 줄은 홈 목록에서 사라지므로, 이동은 화면(Navigator)으로 합니다.
    final navigator = Navigator.of(context);
    final write = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppColors.paper,
        surfaceTintColor: AppColors.paper,
        title: Text('활동 완료!', style: AppText.title),
        content: Text(
          "'${activity.title}' 활동을 끝냈어요.\n활동을 기록하시겠습니까?",
          style: AppText.body.copyWith(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('나중에', style: TextStyle(color: AppColors.subtle)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('예', style: TextStyle(color: AppColors.green)),
          ),
        ],
      ),
    );
    if (write != true) return;
    navigator.pushNamed(
      Routes.recordWrite,
      arguments: RecordWriteArgs(
        missionId: activity.step == 1 ? activity.id : null,
        title: activity.title,
        step: activity.step,
        activityId: activity.id,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          // 완료 / 완료 취소 버튼
          IconButton(
            tooltip: activity.done ? '완료 취소' : '활동 완료',
            onPressed: () => _toggleDone(context),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 40, height: 40),
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: const CircleBorder(),
            ),
            icon: Icon(
              activity.done
                  ? Icons.check_circle_outline
                  : Icons.radio_button_unchecked,
              size: 20,
              color: activity.done ? AppColors.dim : AppColors.green,
            ),
          ),
          Expanded(
            child: InkWell(
              onTap: () => _openDetail(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    activity.title,
                    style: AppText.body.copyWith(
                      fontSize: 13.5,
                      color: activity.done ? AppColors.subtle : AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (activity.detail.isNotEmpty)
                        Text(activity.detail, style: AppText.caption),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.line,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'STEP ${activity.step}',
                          style: AppText.caption.copyWith(
                            fontSize: 10,
                            color: AppColors.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          TagBadge(
            activity.statusLabel,
            tone: activity.done ? BadgeTone.gray : BadgeTone.green,
          ),
        ],
      ),
    );

    // 완료한 활동은 스와이프 기능 없이 표시합니다.
    // 완료 취소 버튼은 계속 사용할 수 있습니다.
    if (activity.done) {
      return row;
    }

    // 미완료 활동만 스와이프하여 그만둘 수 있습니다.
    return _SwipeableHomeActivity(
      key: ValueKey('${activity.step}:${activity.id}'),
      onDelete: () {
        context.read<AppState>().stopActivity(
          step: activity.step,
          activityId: activity.id,
        );
      },
      child: row,
    );
  }
}

/// 섹션 제목 줄: 제목 + (진행 중 개수) + 오른쪽 위젯.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.count, this.trailing});

  final String title;
  final int? count;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(title, style: AppText.bodyBold),
        if (count != null) ...[
          const SizedBox(width: 6),
          Text(
            '$count',
            style: AppText.bodyBold.copyWith(color: AppColors.greenDark),
          ),
        ],
        const Spacer(),
        ?trailing,
      ],
    );
  }
}

// ───────────────────────── 나의 역량 ─────────────────────────

/// 역량 하나. value 가 null 이면 아직 입력하지 않은 값입니다.
/// target 이 있으면 목표 점수를 함께 표시합니다.
class _Ability {
  const _Ability({
    required this.area,
    required this.label,
    required this.value,
    required this.max,
    required this.status,
    this.target,
  });

  final ReadinessArea area;
  final String label;
  final double? value;
  final double max;
  final double? target;

  /// 충족 · 일부 · 부족 (AI 판단)
  final AreaStatus status;

  bool get hasTarget => target != null;
  bool get achieved => status == AreaStatus.met;

  double get progress =>
      value == null ? 0.0 : (value! / max).clamp(0.0, 1.0).toDouble();

  double? get targetProgress =>
      target == null ? null : (target! / max).clamp(0.0, 1.0).toDouble();
}

class _AbilityData {
  const _AbilityData({
    required this.readiness,
    required this.abilities,
    required this.result,
    required this.loading,
  });

  /// 종합 취업 준비도(0~100).
  final int readiness;
  final List<_Ability> abilities;
  final ReadinessResult result;
  final bool loading;
}

/// 준비도 판단 결과로 역량 칸을 만듭니다.
/// 성적·어학은 실제 값(학점 / 4.5, 토익 환산 / 990), 나머지는 점수 / 100 에 충족선(80)을 목표로 표시합니다.
_AbilityData _buildAbilityData(AppState state, ReadinessResult r) {
  final abilities = [
    for (final a in r.shownAreas)
      a.max != null
          ? _Ability(
              area: a.area,
              label: a.label,
              value: a.value,
              max: a.max!,
              target: a.target,
              status: a.status,
            )
          : _Ability(
              area: a.area,
              label: a.label,
              value: a.score.toDouble(),
              max: 100,
              target: 80,
              status: a.status,
            ),
  ];

  return _AbilityData(
    readiness: r.score,
    abilities: abilities,
    result: r,
    loading: state.readinessLoading,
  );
}

String _fmt(double n) =>
    n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(1);

/// 항목을 채울 수 있는 곳으로 이동합니다. (시작 가이드와 같은 방식)
///  성적·어학·자격증 → 내 정보의 해당 칸으로 내려가 바로 입력 (커서/입력 창)
///  포트폴리오·직무 역량 → 활동 기록 쓰기 (기록이 쌓일수록 올라가는 항목)
void _openArea(BuildContext context, ReadinessArea area) {
  switch (area) {
    case ReadinessArea.grades:
      AppNav.toProfile(context, focus: ProfileFocus.grades);
    case ReadinessArea.language:
      AppNav.toProfile(context, focus: ProfileFocus.language);
    case ReadinessArea.certificate:
      AppNav.toProfile(context, focus: ProfileFocus.certificate);
    case ReadinessArea.portfolio:
    case ReadinessArea.jobSkill:
      AppNav.toRecordWrite(context);
  }
}

/// 준비도 점수별 문구 (주요 문구 / 보조 문구).
///  80점 이상 / 60~79 / 60 미만
({String title, String note}) _readinessMessage(int score) {
  if (score >= 80) {
    return (title: '🚀 지원해 볼 만해요!', note: '목표 직무 기준을 충분히 갖췄어요.');
  }
  if (score >= 60) {
    return (title: '✨ 거의 다 왔어요!', note: '부족한 역량만 조금 더 채워볼까요?');
  }
  return (title: '🌱 차근차근 준비하고 있어요.', note: '작은 한 걸음부터 함께 시작해 봐요.');
}

/// 나의 역량 카드.
/// 위: 큰 원형 준비도 + 점수별 문구(주요/보조)
/// 문구 바로 아래: "준비도 자세히 보기" (준비도 자세히 보기 화면으로)
/// 아래: 이어지는 칸 "능력치 펼치기/접기" → 역량 한 줄씩 [이름 | 게이지+목표 마커 | 현재/만점·목표 | 충족·부족]
class _AbilityCard extends StatefulWidget {
  const _AbilityCard({required this.data});

  final _AbilityData data;

  @override
  State<_AbilityCard> createState() => _AbilityCardState();
}

class _AbilityCardState extends State<_AbilityCard> {
  // 처음엔 접혀 있고, "능력치 펼치기" 칸을 눌러야 펼쳐집니다.
  bool _expanded = false;

  void _toggle() => setState(() => _expanded = !_expanded);

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final message = _readinessMessage(data.readiness);

    return AppCard(
      // AppCard 기본 아래 여백(10)을 없애고, 간격은 SizedBox로 맞춥니다.
      margin: EdgeInsets.zero,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            child: Row(
              children: [
                _ReadinessDonut(score: data.readiness),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (data.loading)
                        Text(
                          'AI가 준비도를 판단하는 중이에요…',
                          style: AppText.bodyBold.copyWith(
                            fontSize: 15,
                            height: 1.4,
                          ),
                        )
                      else ...[
                        Text(
                          message.title,
                          style: AppText.h2.copyWith(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          message.note,
                          style: AppText.body.copyWith(
                            fontSize: 13,
                            color: AppColors.muted,
                            height: 1.4,
                          ),
                        ),
                      ],
                      // 보조 문구 바로 아래: 준비도 자세히 보기 (따로 칸 없이)
                      const SizedBox(height: 6),
                      InkWell(
                        onTap: () => Navigator.pushNamed(
                          context,
                          Routes.readinessDetail,
                        ),
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '준비도 자세히 보기',
                                style: AppText.bodyBold.copyWith(
                                  fontSize: 13,
                                  color: AppColors.greenDark,
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right,
                                size: 18,
                                color: AppColors.greenDark,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, thickness: 1, color: AppColors.line),
          // 이어지는 칸: 누르면 능력치(세부 역량)가 펼쳐지고 접힙니다.
          Material(
            color: AppColors.soft.withValues(alpha: 0.6),
            child: InkWell(
              onTap: _toggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                // 문구 대신 막대 그래프 아이콘 (옆 화살표로 펼침/접힘 표시)
                child: Semantics(
                  button: true,
                  label: _expanded ? '능력치 접기' : '능력치 펼치기',
                  child: Row(
                    children: [
                      // 왼쪽: 막대 그래프 아이콘 (위 '준비도 자세히 보기'와 같은 초록 계열)
                      const Icon(
                        Icons.bar_chart_rounded,
                        size: 22,
                        color: AppColors.greenDark,
                      ),
                      const Spacer(),
                      // 오른쪽: 펼침/접힘 화살표
                      Icon(
                        _expanded
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        size: 22,
                        color: AppColors.subtle,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: _expanded
                ? _buildDetail(data)
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  Widget _buildDetail(_AbilityData data) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final ability in data.abilities)
            _AbilityRow(
              ability: ability,
              onTap: () => _openArea(context, ability.area),
            ),
          const SizedBox(height: 6),
          const Divider(height: 1, thickness: 1, color: AppColors.line),
          const SizedBox(height: 8),
          Text(
            data.result.source == ReadinessSource.ai
                ? 'AI 판단 · 목표 기준'
                : 'AI 아님 · 기본 계산 (AI 키가 없거나 AI 오류. 전체 → AI 연결)',
            style: AppText.caption.copyWith(fontSize: 11),
          ),
        ],
      ),
    );
  }
}

/// 원형 준비도 게이지 (92x92). 가운데에 "준비도 / 78점".
class _ReadinessDonut extends StatelessWidget {
  const _ReadinessDonut({required this.score});

  final int score;

  static const double _size = 92;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _size,
      height: _size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: const Size(_size, _size),
            painter: _DonutPainter(
              progress: (score / 100).clamp(0.0, 1.0).toDouble(),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '준비도',
                style: AppText.caption.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.muted,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 2),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$score',
                      style: AppText.h2.copyWith(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: AppColors.greenDark,
                        height: 1.0,
                      ),
                    ),
                    TextSpan(
                      text: '점',
                      style: AppText.bodyBold.copyWith(
                        fontSize: 13,
                        color: AppColors.greenDark,
                        height: 1.0,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter({required this.progress});

  final double progress;

  static const double _stroke = 8;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - _stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..color = AppColors.line;
    canvas.drawCircle(center, radius, track);

    if (progress <= 0) return;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.round
      ..color = AppColors.green;
    // 12시 방향에서 시계 방향으로 채웁니다.
    canvas.drawArc(
      rect,
      -1.5707963267948966,
      6.283185307179586 * progress,
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(_DonutPainter old) => old.progress != progress;
}

/// 세부 역량 한 줄: 이름 | 게이지(+목표 마커) | 현재/만점 · 목표 | 충족·부족
/// 상태는 '충족' 과 '부족' 두 가지로만 보여 줍니다. (AI 판단이 '일부'여도 아직 목표 전이므로 '부족')
class _AbilityRow extends StatelessWidget {
  const _AbilityRow({required this.ability, required this.onTap});

  final _Ability ability;

  /// 줄을 누르면 그 항목을 입력할 수 있는 곳으로 이동
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final value = ability.value;
    final achieved = ability.achieved;
    final target = ability.target;

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            // '포트폴리오'(5글자)도 잘리지 않도록 넉넉하게. 그래도 길면 글자 크기만 줄어듭니다.
            SizedBox(
              width: 68,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  ability.label,
                  maxLines: 1,
                  softWrap: false,
                  style: AppText.bodyBold.copyWith(fontSize: 13),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: _GaugeBar(
                progress: ability.progress,
                targetProgress: ability.targetProgress,
                achieved: achieved,
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 68,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: value == null ? '-' : _fmt(value),
                          style: AppText.bodyBold.copyWith(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            height: 1.1,
                          ),
                        ),
                        TextSpan(
                          text: '/${_fmt(ability.max)}',
                          style: AppText.caption.copyWith(
                            fontSize: 11,
                            height: 1.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (target != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: '목표 '),
                            // 숫자만 빨강
                            TextSpan(
                              text: _fmt(target),
                              style: TextStyle(
                                color: AppColors.red,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        style: AppText.caption.copyWith(
                          fontSize: 11,
                          color: AppColors.muted,
                          height: 1.1,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 38,
              padding: const EdgeInsets.symmetric(vertical: 3),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: achieved ? AppColors.greenLight : AppColors.redLight,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                achieved ? '충족' : '부족',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: achieved ? AppColors.greenDark : AppColors.red,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 가로 게이지: 내가 진행한 만큼 초록, 기준까지 남은 만큼 연한 초록 + 기준 위치의 동그란 마커.
/// 기준을 충족하면 마커가 초록으로 채워지고 체크 모양이 들어갑니다.
class _GaugeBar extends StatelessWidget {
  const _GaugeBar({
    required this.progress,
    this.targetProgress,
    this.achieved = false,
  });

  final double progress;
  final double? targetProgress;
  final bool achieved;

  static const double _barHeight = 8;
  static const double _markerSize = 18;

  @override
  Widget build(BuildContext context) {
    final target = targetProgress;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        // 목표 마커가 오른쪽 끝에 붙지 않도록 최대 92% 에서 멈춥니다.
        final markerCenter = target == null
            ? 0.0
            : width * target.clamp(0.0, 0.92).toDouble();

        return SizedBox(
          height: _markerSize,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: _barHeight,
                decoration: BoxDecoration(
                  color: AppColors.line,
                  borderRadius: BorderRadius.circular(_barHeight / 2),
                ),
              ),
              // 기준까지 남은 구간 (기준 − 내 진행): 연한 초록
              if (target != null && markerCenter > width * progress)
                Positioned(
                  left: 0,
                  child: Container(
                    width: markerCenter,
                    height: _barHeight,
                    decoration: BoxDecoration(
                      color: AppColors.green.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(_barHeight / 2),
                    ),
                  ),
                ),
              // 내가 진행한 구간: 초록
              Container(
                width: width * progress,
                height: _barHeight,
                decoration: BoxDecoration(
                  color: AppColors.green,
                  borderRadius: BorderRadius.circular(_barHeight / 2),
                ),
              ),
              if (target != null)
                Positioned(
                  left: (markerCenter - _markerSize / 2)
                      .clamp(0.0, width - _markerSize)
                      .toDouble(),
                  child: Container(
                    width: _markerSize,
                    height: _markerSize,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: achieved ? AppColors.green : AppColors.paper,
                      border: Border.all(
                        color: achieved ? AppColors.green : AppColors.greenDark,
                        width: 2.5,
                      ),
                    ),
                    child: achieved
                        ? const Icon(Icons.check, size: 12, color: Colors.white)
                        : null,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// 활동제공자 화면 (홈 오른쪽 위 전환 버튼): 내가 등록한 활동(STEP 별로 나눠 보기) · 활동 추가하기 · 지원현황
class _InstitutionHome extends StatefulWidget {
  const _InstitutionHome();

  @override
  State<_InstitutionHome> createState() => _InstitutionHomeState();
}

class _InstitutionHomeState extends State<_InstitutionHome> {
  int? _step; // null = 전체

  @override
  Widget build(BuildContext context) {
    final mine = context.watch<AppState>().myPrograms;
    final programs = _step == null ? mine : mine.where((p) => p.step == _step).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('활동제공자', style: AppText.caption),
              const SizedBox(height: 4),
              Text('등록한 활동 ${mine.length}개', style: AppText.h2.copyWith(fontSize: 17)),
              const SizedBox(height: 2),
              Text('등록하면 STEP 3·4 목록에 바로 보이고, 앱에서 지원한 사람의 프로필을 볼 수 있어요.', style: AppText.caption),
              const SizedBox(height: 10),
              AppButton(
                key: const ValueKey('provider-add'),
                label: '활동 추가하기',
                icon: Icons.add,
                small: true,
                expand: false,
                onPressed: () => Navigator.pushNamed(context, Routes.programRegister),
              ),
            ],
          ),
        ),
        if (mine.isNotEmpty) ...[
          const SizedBox(height: 4),
          // 스크랩처럼 STEP 별로 나눠 보기
          ChipWrap(children: [
            SelectChip(
              key: const ValueKey('provider-step-all'),
              label: '전체',
              count: mine.length,
              selected: _step == null,
              onTap: () => setState(() => _step = null),
            ),
            for (final step in const [3, 4])
              SelectChip(
                key: ValueKey('provider-step-$step'),
                label: 'STEP $step',
                count: mine.where((p) => p.step == step).length,
                selected: _step == step,
                onTap: () => setState(() => _step = step),
              ),
          ]),
          const SizedBox(height: 10),
        ],
        if (programs.isEmpty)
          EmptyState(
            icon: Icons.event_note_outlined,
            title: mine.isEmpty ? '아직 등록한 활동이 없어요' : 'STEP $_step 에 등록한 활동이 없어요',
            desc: mine.isEmpty ? 'STEP 3 교육·공모전이나 STEP 4 채용 공고를 올려 보세요.' : null,
          ),
        for (final program in programs)
          AppCard(
            key: ValueKey('provider-program-${program.id}'),
            onTap: () => AppNav.toProgramDetail(context, program.id),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TagBadge('STEP ${program.step} · ${kindLabel[program.kind]}', tone: BadgeTone.gray),
                const SizedBox(height: 6),
                Text(program.title, style: AppText.bodyBold),
                Text(
                  [
                    if (program.org.isNotEmpty) program.org,
                    if (program.region.isNotEmpty) program.region,
                    '마감 ${program.deadline}',
                  ].join(' · '),
                  style: AppText.caption,
                ),
                const SizedBox(height: 10),
                Row(children: [
                  AppButton(
                    key: ValueKey('provider-applicants-${program.id}'),
                    label: '현황분석',
                    icon: Icons.insights_outlined,
                    small: true,
                    expand: false,
                    variant: ButtonVariant.outline,
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(builder: (_) => ProgramApplicantsScreen(programId: program.id)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AppButton(
                    key: ValueKey('provider-edit-${program.id}'),
                    label: '수정',
                    icon: Icons.edit_outlined,
                    small: true,
                    expand: false,
                    variant: ButtonVariant.ghost,
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(builder: (_) => ProgramRegisterScreen(editing: program)),
                    ),
                  ),
                ]),
              ],
            ),
          ),
      ],
    );
  }
}

/// 왼쪽으로 밀면 삭제 버튼을 표시하고,
/// 오른쪽으로 밀면 원래 위치로 돌아옵니다.
class _SwipeableHomeActivity extends StatefulWidget {
  const _SwipeableHomeActivity({
    super.key,
    required this.child,
    required this.onDelete,
  });

  final Widget child;
  final VoidCallback onDelete;

  @override
  State<_SwipeableHomeActivity> createState() => _SwipeableHomeActivityState();
}

class _SwipeableHomeActivityState extends State<_SwipeableHomeActivity> {
  // 기존 80 → 56으로 줄여 덜 밀리도록 합니다.
  static const double _actionWidth = 56;
  static const double _buttonSize = 40;

  double _offset = 0;
  bool _dragging = false;

  void _handleDragUpdate(DragUpdateDetails details) {
    setState(() {
      _offset = (_offset + details.delta.dx)
          .clamp(-_actionWidth, 0.0)
          .toDouble();
    });
  }

  void _handleDragEnd(DragEndDetails details) {
    final velocity = details.velocity.pixelsPerSecond.dx;

    final bool shouldOpen;

    if (velocity < -250) {
      shouldOpen = true;
    } else if (velocity > 250) {
      shouldOpen = false;
    } else {
      shouldOpen = _offset <= -_actionWidth / 2;
    }

    _settle(shouldOpen);
  }

  void _handleDragCancel() {
    _settle(_offset <= -_actionWidth / 2);
  }

  void _settle(bool open) {
    setState(() {
      _dragging = false;
      _offset = open ? -_actionWidth : 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final reveal = (-_offset / _actionWidth).clamp(0.0, 1.0).toDouble();

    return ClipRect(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) {
          setState(() {
            _dragging = true;
          });
        },
        onHorizontalDragUpdate: _handleDragUpdate,
        onHorizontalDragEnd: _handleDragEnd,
        onHorizontalDragCancel: _handleDragCancel,
        child: Stack(
          alignment: Alignment.centerLeft,
          children: [
            // 활동만 왼쪽으로 이동합니다.
            AnimatedContainer(
              duration: _dragging
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              transform: Matrix4.translationValues(_offset, 0, 0),
              child: widget.child,
            ),

            // 쓰레기통은 기존처럼 오른쪽 끝에 고정합니다.
            Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              width: _buttonSize,
              child: IgnorePointer(
                ignoring: _dragging || reveal < 0.99,
                child: AnimatedOpacity(
                  opacity: reveal,
                  duration: _dragging
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  child: Center(
                    child: Tooltip(
                      message: '활동 그만두기',
                      child: SizedBox(
                        width: _buttonSize,
                        height: _buttonSize,
                        child: Material(
                          color: AppColors.red,
                          shape: const CircleBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: widget.onDelete,
                            child: const Center(
                              child: Icon(
                                Icons.delete_outline,
                                color: AppColors.paper,
                                size: 23,
                                semanticLabel: '활동 그만두기',
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
