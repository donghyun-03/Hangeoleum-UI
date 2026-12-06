// 활동제공자: 내가 등록한 활동의 현황분석
//  - ProgramApplicantsScreen: 참가자 통계 (진행 상태 · 관심 직무 · 성비 · 나이대 · 지역) + '참가자 목록' 버튼
//  - ProgramApplicantListScreen: 참가자 목록. 성별 · 나이 · 지역 버튼을 누르면 아래에 고를 목록이 펼쳐져요.
//    누르면 그 사람의 공개 프로필(포트폴리오 · 자기소개서). STEP 4 면 이 공고에 제출한 자기소개서가 따로 보여요.
// 데이터: Programs/{id}/Applicants/{uid} — 참가자가 활동을 추가·지원·완료할 때 이름·성별·나이·지역·관심 직무를 같이 남겨요.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/regions.dart';
import '../../models/program_applicant.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../team/member_profile_screen.dart';

/// '경상북도 구미시' → '구미시' (시·도만 있으면 그대로)
String _regionShort(String r) {
  final parts = r.trim().split(RegExp(r'\s+'));
  return parts.length > 1 ? parts.sublist(1).join(' ') : r.trim();
}

/// 많은 순으로 [top] 개 + 나머지는 '기타'
List<(String, int)> _topCounts(Iterable<String> values, {int top = 5}) {
  final counts = <String, int>{};
  for (final v in values) {
    counts[v] = (counts[v] ?? 0) + 1;
  }
  final sorted = counts.entries.toList()
    ..sort((a, b) {
      // 미입력은 항상 맨 뒤
      if ((a.key == '미입력') != (b.key == '미입력')) return a.key == '미입력' ? 1 : -1;
      return b.value - a.value;
    });
  final shown = [for (final e in sorted.take(top)) (e.key, e.value)];
  final rest = sorted.skip(top).fold<int>(0, (n, e) => n + e.value);
  return [...shown, if (rest > 0) ('기타', rest)];
}

// ───────────────────────── 현황분석 (통계)
class ProgramApplicantsScreen extends StatefulWidget {
  const ProgramApplicantsScreen({super.key, required this.programId});
  final String programId;

  @override
  State<ProgramApplicantsScreen> createState() => _ProgramApplicantsScreenState();
}

class _ProgramApplicantsScreenState extends State<ProgramApplicantsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AppState>().loadProgramApplicants(widget.programId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final program = state.programs.where((p) => p.id == widget.programId).firstOrNull;
    final list = state.programApplicantsOf(widget.programId);
    final loading = state.programApplicantsLoading(widget.programId);
    final job = program?.step == 4;
    int countOf(Set<ProgramApplicantStatus> s) => list.where((a) => s.contains(a.status)).length;

    return Scaffold(
      appBar: AppBar(title: const Text('현황분석')),
      bottomNavigationBar: list.isEmpty
          ? null
          : BottomBar(
              child: AppButton(
                key: const ValueKey('applicants-list'),
                label: '참가자 목록 ${list.length}명',
                icon: Icons.people_outline,
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => ProgramApplicantListScreen(programId: widget.programId)),
                ),
              ),
            ),
      body: RefreshIndicator(
        onRefresh: () => state.loadProgramApplicants(widget.programId),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (program != null) ...[
              Text('STEP ${program.step} · ${program.title}', style: AppText.h2.copyWith(fontSize: 16)),
              const SizedBox(height: 2),
              Text(
                job ? '앱에서 이 공고를 스크랩하거나 추가·지원한 사람들이에요.' : '앱에서 이 활동을 스크랩하거나 추가·완료한 사람들이에요.',
                style: AppText.caption,
              ),
              const SizedBox(height: 14),
            ],
            if (!state.signedInToServer && list.isEmpty)
              const EmptyState(
                icon: Icons.cloud_off_outlined,
                title: '서버에 로그인하면 현황분석이 보여요',
                desc: '참가자 정보는 서버(Firebase)에 저장돼요.',
              )
            else if (loading && list.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (list.isEmpty)
              const EmptyState(icon: Icons.people_outline, title: '아직 참가한 사람이 없어요')
            else ...[
              AppCard(
                child: StatRow(center: true, items: [
                  // 한 사람은 가장 많이 나간 단계 하나로만 세요
                  (list.length, '전체'),
                  (countOf({ProgramApplicantStatus.scrapped}), '스크랩'),
                  if (job) ...[
                    (countOf({ProgramApplicantStatus.added}), '활동 추가'),
                    // STEP 4 는 활동 완료 = 지원 완료라서 지원으로 합쳐요
                    (countOf({ProgramApplicantStatus.applied, ProgramApplicantStatus.done}), '지원'),
                  ] else ...[
                    (countOf({ProgramApplicantStatus.added, ProgramApplicantStatus.applied}), '활동 추가'),
                    (countOf({ProgramApplicantStatus.done}), '활동 완료'),
                  ],
                ]),
              ),
              _BarChart(
                key: const ValueKey('chart-job'),
                title: '관심 직무',
                total: list.length,
                rows: _topCounts([for (final a in list) a.job.isEmpty ? '미입력' : a.job]),
              ),
              _BarChart(
                key: const ValueKey('chart-gender'),
                title: '성비',
                total: list.length,
                rows: [
                  ('남', list.where((a) => a.gender == 'male').length),
                  ('여', list.where((a) => a.gender == 'female').length),
                  if (list.where((a) => a.genderLabel == '미입력').length case final n when n > 0) ('미입력', n),
                ],
              ),
              _BarChart(
                key: const ValueKey('chart-age'),
                title: '나이',
                total: list.length,
                rows: [
                  for (final g in ageGroups) (g, list.where((a) => a.ageGroup == g).length),
                  if (list.where((a) => a.ageGroup == '미입력').length case final n when n > 0) ('미입력', n),
                ],
              ),
              _BarChart(
                key: const ValueKey('chart-region'),
                title: '지역',
                total: list.length,
                rows: _topCounts([for (final a in list) a.region.isEmpty ? '미입력' : _regionShort(a.region)]),
              ),
              const SizedBox(height: 4),
              Text(
                '참가자가 활동을 추가·지원할 때 내 정보에 적어 둔 성별·나이·지역·관심 직무로 모아요.',
                style: AppText.caption.copyWith(fontSize: 11.5),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 가로 막대 (한 계열이라 범례 없이 제목으로 이름을 붙이고, 값은 막대 옆에 글자로)
class _BarChart extends StatelessWidget {
  const _BarChart({super.key, required this.title, required this.rows, required this.total});
  final String title;
  final List<(String, int)> rows;
  final int total;

  @override
  Widget build(BuildContext context) {
    final max = rows.fold<int>(0, (m, r) => r.$2 > m ? r.$2 : m);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppText.bodyBold),
          const SizedBox(height: 12),
          for (final (label, n) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Tooltip(
                message: '$label $n명 (${total == 0 ? 0 : (n * 100 / total).round()}%)',
                child: Row(
                  children: [
                    SizedBox(
                      width: 84,
                      child: Text(
                        label,
                        style: AppText.small.copyWith(fontSize: 12.5),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Expanded(
                      child: Container(
                        height: 14,
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: max == 0 ? 0 : n / max,
                          child: Container(
                            decoration: BoxDecoration(
                              color: label == '미입력' || label == '기타' ? AppColors.dim : AppColors.green,
                              borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 72,
                      child: Text(
                        '$n명 · ${total == 0 ? 0 : (n * 100 / total).round()}%',
                        style: AppText.caption.copyWith(fontSize: 11.5, color: AppColors.ink),
                        textAlign: TextAlign.right,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ───────────────────────── 참가자 목록 (성별 · 나이 · 지역으로 나눠 보기)
enum _Panel { gender, age, region }

class ProgramApplicantListScreen extends StatefulWidget {
  const ProgramApplicantListScreen({super.key, required this.programId});
  final String programId;

  @override
  State<ProgramApplicantListScreen> createState() => _ProgramApplicantListScreenState();
}

class _ProgramApplicantListScreenState extends State<ProgramApplicantListScreen> {
  _Panel? _open; // 지금 펼친 버튼
  String? _gender; // 'male' | 'female'
  String? _age; // ageGroups 중 하나
  String? _region; // '경상북도 구미시' 또는 '경상북도'
  final _regionSearch = TextEditingController();

  @override
  void dispose() {
    _regionSearch.dispose();
    super.dispose();
  }

  /// 시·군·구나 시·도가 검색어로 시작하는 지역 ('구' → 구미시 · 구리시 · 구로구 …)
  List<String> _regionsStartingWith(String q) {
    final t = q.replaceAll(RegExp(r'\s+'), '');
    if (t.isEmpty) return const [];
    return [
      for (final e in kRegions.entries) ...[
        if (e.key.startsWith(t) || (kSidoShort[e.key] ?? '').startsWith(t)) e.key,
        for (final g in e.value)
          if (g.startsWith(t)) '${e.key} $g',
      ],
    ];
  }

  void _toggle(_Panel p) => setState(() => _open = _open == p ? null : p);

  Widget _filterButton(_Panel p, String label, String? value) {
    final on = value != null;
    final open = _open == p;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Material(
          color: on ? AppColors.greenLight : AppColors.paper,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.md),
            side: BorderSide(color: on || open ? AppColors.green : AppColors.line),
          ),
          child: InkWell(
            key: ValueKey('filter-${p.name}'),
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: () => _toggle(p),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      value ?? label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                        color: on ? AppColors.greenDark : AppColors.ink,
                      ),
                    ),
                  ),
                  Icon(open ? Icons.expand_less : Icons.expand_more, size: 18, color: AppColors.subtle),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _panel() {
    switch (_open) {
      case null:
        return const SizedBox.shrink();
      case _Panel.gender:
        return ChipWrap(children: [
          SelectChip(label: '전체', selected: _gender == null, onTap: () => setState(() {
  _gender = null;
  _open = null;
})),
          for (final (v, l) in const [('male', '남'), ('female', '여')])
            SelectChip(
              key: ValueKey('gender-$v'),
              label: l,
              selected: _gender == v,
              onTap: () => setState(() {
  _gender = v;
  _open = null;
}),
            ),
        ]);
      case _Panel.age:
        return ChipWrap(children: [
          SelectChip(label: '전체', selected: _age == null, onTap: () => setState(() {
  _age = null;
  _open = null;
})),
          for (final g in ageGroups)
            SelectChip(
              key: ValueKey('age-$g'),
              label: g,
              selected: _age == g,
              onTap: () => setState(() {
  _age = g;
  _open = null;
}),
            ),
        ]);
      case _Panel.region:
        final hits = _regionsStartingWith(_regionSearch.text);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('region-search'),
              controller: _regionSearch,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontSize: 14),
              decoration: const InputDecoration(
                hintText: '지역 검색 (예: 구 → 구미시 · 구리시 · 구로구)',
                prefixIcon: Icon(Icons.search, size: 18),
              ),
            ),
            const SizedBox(height: 8),
            ChipWrap(children: [
              SelectChip(
                label: '전체 지역',
                selected: _region == null,
                onTap: () => setState(() {
  _region = null;
  _open = null;
}),
              ),
              for (final r in hits.take(12))
                SelectChip(
                  key: ValueKey('region-$r'),
                  label: r,
                  selected: _region == r,
                  onTap: () => setState(() {
  _region = r;
  _open = null;
}),
                ),
            ]),
            if (_regionSearch.text.trim().isNotEmpty && hits.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('그 글자로 시작하는 지역이 없어요', style: AppText.caption),
              ),
          ],
        );
    }
  }

  bool _match(ProgramApplicant a) {
    if (_gender != null && a.gender != _gender) return false;
    if (_age != null && a.ageGroup != _age) return false;
    final r = _region;
    if (r != null && !(a.region == r || a.region.startsWith('$r '))) return false;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final all = state.programApplicantsOf(widget.programId);
    final step = state.programs.where((p) => p.id == widget.programId).firstOrNull?.step ?? 3;
    final shown = all.where(_match).toList();
    final filtered = _gender != null || _age != null || _region != null;

    return Scaffold(
      appBar: AppBar(title: const Text('참가자 목록')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(children: [
            _filterButton(_Panel.gender, '성별', switch (_gender) { 'male' => '남', 'female' => '여', _ => null }),
            _filterButton(_Panel.age, '나이', _age),
            _filterButton(_Panel.region, '지역', _region == null ? null : _regionShort(_region!)),
          ]),
          if (_open != null) ...[
            const SizedBox(height: 10),
            _panel(),
          ],
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: Text(
                filtered ? '${shown.length}명 / 전체 ${all.length}명' : '전체 ${all.length}명',
                style: AppText.caption,
              ),
            ),
            if (filtered)
              TextButton(
                onPressed: () => setState(() {
  _gender = null;
  _age = null;
  _region = null;
  _open = null;
}),
                child: const Text('필터 지우기', style: TextStyle(fontSize: 12)),
              ),
          ]),
          const SizedBox(height: 6),
          if (shown.isEmpty)
            const EmptyState(icon: Icons.filter_alt_off_outlined, title: '조건에 맞는 참가자가 없어요')
          else
            for (final a in shown) _ApplicantTile(a: a, step: step),
        ],
      ),
    );
  }
}

class _ApplicantTile extends StatelessWidget {
  const _ApplicantTile({required this.a, required this.step});
  final ProgramApplicant a;
  final int step;

  @override
  Widget build(BuildContext context) {
    final info = [
      if (a.gender.isNotEmpty) a.genderLabel,
      if (a.age > 0) '${a.age}세',
      if (a.region.isNotEmpty) _regionShort(a.region),
      if (a.job.isNotEmpty) a.job,
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        key: ValueKey('applicant-${a.uid}'),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => MemberProfileScreen(
              memberId: a.uid,
              submittedEssay: a.essay,
              fallbackName: a.name.isEmpty ? '참가자' : a.name,
              title: '참가자 프로필',
            ),
          ),
        ),
        child: Row(
          children: [
            Avatar(name: a.name.isEmpty ? '?' : a.name, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(a.name.isEmpty ? '이름 없음' : a.name, style: AppText.bodyBold),
                  if (info.isNotEmpty) Text(info.join(' · '), style: AppText.caption),
                  Text(
                    [
                      if (a.updatedAt case final t?) '${t.month}/${t.day}',
                      if (a.essay != null) '자기소개서 제출',
                    ].join(' · '),
                    style: AppText.caption.copyWith(fontSize: 11),
                  ),
                ],
              ),
            ),
            TagBadge(
              programApplicantStatusText(a.status, step: step),
              tone: switch (a.status) {
                ProgramApplicantStatus.done => step == 4 ? BadgeTone.green : BadgeTone.dark,
                ProgramApplicantStatus.applied => BadgeTone.green,
                ProgramApplicantStatus.added => BadgeTone.gray,
                ProgramApplicantStatus.scrapped => BadgeTone.amber,
              },
            ),
            const Icon(Icons.chevron_right, color: AppColors.subtle),
          ],
        ),
      ),
    );
  }
}
