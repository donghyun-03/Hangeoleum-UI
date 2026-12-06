// 팀 신청 (모집 글 상세) — STEP 2 팀 카드를 누르면 진입
// 위: 모집 글 요약 → 팀원(팀장 + 팀원, 누르면 프로필) → 프로젝트 소개 → 구하는 팀원
// 아래: 신청 폼. 내 글이면 들어온 신청 목록(수락·거절). 신청하면 true 를 돌려주고 STEP 2 '내가 신청한 글' 탭으로 이동
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../models/team_models.dart';
import '../../router/routes.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/filter_panel.dart';

const _times = ['평일 낮', '평일 저녁', '주말', '상관없어요'];

class TeamApplyScreen extends StatefulWidget {
  const TeamApplyScreen({super.key, required this.postId});
  final String postId;

  @override
  State<TeamApplyScreen> createState() => _TeamApplyScreenState();
}

const _categories = ['데이터·엑셀', '공모전', '마케팅·기획', '디자인', '개발', '스터디', '기타'];
const _rolePresets = [
  '기획',
  '디자이너',
  '프론트엔드',
  '백엔드',
  '엑셀·데이터',
  '콘텐츠 기획',
  '발표',
  '상관없음',
];
const _weeksOptions = [2, 4, 6, 8];
const _modes = ['온라인', '오프라인', '온·오프라인'];

class _TeamApplyScreenState extends State<TeamApplyScreen> {
  late final TeamPost? _initialPost = context.read<AppState>().teamPostById(
    widget.postId,
  );

  // 신청자용 상태
  late final TeamApplication? _prev = context.read<AppState>().applicationFor(
    widget.postId,
  );
  late String? _role = _prev?.role;
  late String? _time = _prev?.availableTime;
  late final _message = TextEditingController(text: _prev?.message ?? '');
  late final Set<String> _shared = {...?_prev?.sharedRecordIds};

  // 작성자(내 글) 인라인 수정용 상태
  late final _editTitle = TextEditingController(
    text: _initialPost?.title ?? '',
  );
  late final _editDesc = TextEditingController(text: _initialPost?.desc ?? '');
  late final _editDescription = TextEditingController(
    text: _initialPost?.description ?? '',
  );
  late final _editCustomRole = TextEditingController();
  late final _editContact = TextEditingController(
    text: _initialPost?.contactLink ?? '',
  );

  late String? _editCategory = _initialPost?.category;
  late final List<String> _editRoles = [...?_initialPost?.wantedRoles];
  late int _editMax = _initialPost?.max ?? 3;
  late int _editWeeks = _initialPost?.weeks ?? 4;
  late int _editPerWeek = _initialPost?.perWeek ?? 1;
  late String _editMode = _initialPost?.mode ?? '온라인';
  late DateTime? _editDeadline = _parseDeadline(_initialPost?.deadline);

  String? _error;

  static DateTime? _parseDeadline(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    return DateTime.tryParse(raw);
  }

  String _fmt(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<AppState>().loadApplicants(widget.postId);
      }
    });
  }

  @override
  void dispose() {
    for (final c in [
      _message,
      _editTitle,
      _editDesc,
      _editDescription,
      _editCustomRole,
      _editContact,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _toggleEditRole(String r) {
    setState(() {
      if (!_editRoles.remove(r)) {
        _editRoles.add(r);
      }
    });
  }

  void _addEditCustomRole() {
    final r = _editCustomRole.text.trim();
    if (r.isEmpty || _editRoles.contains(r)) {
      return;
    }
    setState(() {
      _editRoles.add(r);
      _editCustomRole.clear();
    });
  }

  Future<void> _pickEditDeadline() async {
    final now = DateTime.now();
    final initial = _editDeadline ?? now.add(const Duration(days: 7));
    final first = initial.isBefore(now) ? initial : now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: now.add(const Duration(days: 180)),
    );
    if (picked != null) {
      setState(() => _editDeadline = picked);
    }
  }

  void _fail(String message) {
    setState(() => _error = message);
    showToast(context, message);
  }

  void _submit() {
    if (_role == null) {
      _fail('맡고 싶은 역할을 골라 주세요.');
      return;
    }
    if (_time == null) {
      _fail('참여 가능한 시간을 골라 주세요.');
      return;
    }
    if (_message.text.trim().length < 5) {
      _fail('팀장에게 한마디를 5자 이상 남겨 주세요.');
      return;
    }

    context.read<AppState>().applyTeam(
      TeamApplication(
        postId: widget.postId,
        role: _role!,
        availableTime: _time!,
        message: _message.text.trim(),
        sharedRecordIds: _shared.toList(),
        appliedAt: DateTime.now(),
      ),
    );
    showToast(
      context,
      _prev == null ? "신청했어요! '내가 신청한 글'에서 확인할 수 있어요" : '신청 내용을 수정했어요',
    );
    Navigator.pop(context, true);
  }

  void _cancel() {
    context.read<AppState>().cancelTeamApplication(widget.postId);
    showToast(context, '신청을 취소했어요');
    Navigator.pop(context, false);
  }

  void _savePostEdit(TeamPost post) {
    if (_editCategory == null) {
      _fail('분야를 골라 주세요.');
      return;
    }
    if (_editTitle.text.trim().length < 2) {
      _fail('제목을 입력해 주세요.');
      return;
    }
    if (_editDescription.text.trim().length < 10) {
      _fail('프로젝트 설명을 10자 이상 적어 주세요.');
      return;
    }
    if (_editRoles.isEmpty) {
      _fail('구하는 팀원을 하나 이상 골라 주세요.');
      return;
    }
    if (_editMax < post.current) {
      _fail('최대 인원은 현재 팀원 수(${post.current}명)보다 적을 수 없어요.');
      return;
    }
    final link = _editContact.text.trim();
    if (link.isNotEmpty && !RegExp(r'^https?://.+\..+').hasMatch(link)) {
      _fail('연락 링크를 확인해 주세요.');
      return;
    }

    final desc = _editDesc.text.trim();
    final description = _editDescription.text.trim();
    final minAllowedMax = post.current < 2 ? 2 : post.current;
    if (_editMax < minAllowedMax) {
      setState(() => _editMax = minAllowedMax);
    }

    setState(() => _error = null);
    context.read<AppState>().updateTeamPost(
      post.copyWith(
        category: _editCategory!,
        title: _editTitle.text.trim(),
        desc: desc.isNotEmpty ? desc : description.split('\n').first,
        description: description,
        max: _editMax,
        weeks: _editWeeks,
        perWeek: _editPerWeek,
        mode: _editMode,
        wantedRoles: List.of(_editRoles),
        deadline: _editDeadline == null ? null : _fmt(_editDeadline!),
        clearDeadline: _editDeadline == null,
        contactLink: link.isEmpty ? null : link,
        clearContactLink: link.isEmpty,
      ),
    );
    showToast(context, '모집 글을 수정했어요');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final post = state.teamPostById(widget.postId);
    if (post == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('팀 신청')),
        body: const EmptyState(title: '모집 글을 찾을 수 없어요'),
      );
    }
    final mine = state.isMyPost(post);
    // 내 글은 모집 중일 때만 고칠 수 있어요 (팀장이 마감했거나 인원이 다 차면 보기만)
    final editable = mine && !post.recruitDone;
    // 모집이 끝나면(인원 다 참·팀장 마감) 새 신청도, 이미 한 신청의 수정·취소도 막아요
    final canApply = !mine && !post.isFull;
    final customRoles = _editRoles
        .where((r) => !_rolePresets.contains(r))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(mine ? '내 모집 글' : '팀 신청'),
        actions: [
          if (!mine)
            IconButton(
              tooltip: state.isScrapped(post.id) ? '스크랩 취소' : '스크랩',
              onPressed: () {
                final was = state.isScrapped(post.id);
                state.toggleScrap(post.id);
                showToast(context, was ? '스크랩을 취소했어요' : '스크랩했어요. 전체 > 활동 스크랩에서 모아 볼 수 있어요');
              },
              icon: Icon(
                state.isScrapped(post.id) ? Icons.bookmark : Icons.bookmark_border,
                color: state.isScrapped(post.id) ? AppColors.green : AppColors.muted,
              ),
            ),
        ],
      ),
      bottomNavigationBar: mine
          ? (editable
              ? BottomBar(
                  child: AppButton(
                    label: '수정하기',
                    onPressed: () => _savePostEdit(post),
                  ),
                )
              : null)
          : canApply
          ? BottomBar(
              child: AppButton(
                label: _prev == null ? '신청하기' : '신청 수정하기',
                onPressed: _submit,
              ),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
        children: [
          _PostSummary(post: post),
          _Members(post: post),
          if (mine) ...[
            _Applicants(post: post),
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 8),
            _MyPostCloseBar(post: post),
            // 모집 글 수정은 모집 중일 때만 (마감했거나 인원이 다 찼으면 보기만)
            if (!editable) ...[
              const SizedBox(height: 12),
              AppCard(
                key: const ValueKey('post-edit-locked'),
                color: AppColors.soft,
                child: Text(
                  post.isClosed
                      ? '모집을 마감해서 글을 고칠 수 없어요. 고치려면 위에서 모집을 다시 열어 주세요.'
                      : '인원이 다 차서 글을 고칠 수 없어요.',
                  style: AppText.small.copyWith(fontSize: 13),
                ),
              ),
              const SectionTitle('프로젝트 소개'),
              Text(
                post.description.isEmpty ? post.desc : post.description,
                style: AppText.body.copyWith(fontSize: 13.5, height: 1.65),
              ),
              const SectionTitle('구하는 팀원'),
              if (post.wantedRoles.isEmpty)
                Text('상관없어요', style: AppText.small)
              else
                ChipWrap(
                  children: [for (final r in post.wantedRoles) _RoleTag(r)],
                ),
            ] else ...[

            const SectionTitle('분야'),
            ChipWrap(
              children: [
                for (final c in _categories)
                  SelectChip(
                    label: c,
                    selected: _editCategory == c,
                    onTap: () => setState(() => _editCategory = c),
                  ),
              ],
            ),

            const SectionTitle('기본 정보'),
            LabeledField(
              label: '제목',
              hint: '예) 엑셀로 가계부 자동화 시트 같이 만들어요',
              controller: _editTitle,
              maxLength: 40,
            ),
            const SizedBox(height: 12),
            LabeledField(
              label: '한 줄 소개 (목록에 보여요)',
              hint: '예) 엑셀 처음이어도 괜찮아요, 같이 공부하면서 만들어요',
              controller: _editDesc,
              maxLength: 50,
            ),

            const SectionTitle('프로젝트 설명'),
            LabeledField(
              controller: _editDescription,
              maxLines: 7,
              maxLength: 1000,
              hint: '어떤 프로젝트인지, 목표와 진행 방식을 적어 주세요.',
            ),

            const SectionTitle('구하는 팀원', aside: '여러 개 선택'),
            ChipWrap(
              children: [
                for (final r in _rolePresets)
                  SelectChip(
                    label: r,
                    selected: _editRoles.contains(r),
                    onTap: () => _toggleEditRole(r),
                  ),
                for (final r in customRoles)
                  RemovableChip(label: r, onRemove: () => _toggleEditRole(r)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: LabeledField(
                    controller: _editCustomRole,
                    hint: '직접 입력 (예: 영상 편집)',
                    maxLength: 15,
                  ),
                ),
                const SizedBox(width: 8),
                AppButton(
                  label: '추가',
                  small: true,
                  expand: false,
                  variant: ButtonVariant.outline,
                  onPressed: _addEditCustomRole,
                ),
              ],
            ),

            const SectionTitle('모집 인원 (나 포함)'),
            Row(
              children: [
                IconButton.outlined(
                  tooltip: '인원 줄이기',
                  onPressed: _editMax > (post.current < 2 ? 2 : post.current)
                      ? () => setState(() => _editMax--)
                      : null,
                  icon: const Icon(Icons.remove, size: 18),
                ),
                SizedBox(
                  width: 56,
                  child: Text(
                    '$_editMax명',
                    textAlign: TextAlign.center,
                    style: AppText.h2.copyWith(fontSize: 16),
                  ),
                ),
                IconButton.outlined(
                  tooltip: '인원 늘리기',
                  onPressed: _editMax < 6
                      ? () => setState(() => _editMax++)
                      : null,
                  icon: const Icon(Icons.add, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '현재 ${post.current}명 · 새로 구하는 인원 ${_editMax - post.current}명',
                    style: AppText.caption.copyWith(fontSize: 12),
                  ),
                ),
              ],
            ),

            const SectionTitle('기간'),
            ChipWrap(
              children: [
                for (final w in _weeksOptions)
                  SelectChip(
                    label: '$w주',
                    selected: _editWeeks == w,
                    onTap: () => setState(() => _editWeeks = w),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            ChipWrap(
              children: [
                for (final n in [1, 2, 3])
                  SelectChip(
                    label: '주 $n회',
                    selected: _editPerWeek == n,
                    onTap: () => setState(() => _editPerWeek = n),
                  ),
              ],
            ),

            const SectionTitle('진행 방식'),
            Segmented<String>(
              value: _editMode,
              onChanged: (v) => setState(() => _editMode = v),
              options: [for (final m in _modes) (m, m)],
            ),

            const SectionTitle('모집 마감일', aside: '선택'),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickEditDeadline,
                    icon: const Icon(Icons.event_outlined, size: 18),
                    label: Text(
                      _editDeadline == null
                          ? '날짜 선택 (안 고르면 상시 모집)'
                          : _fmt(_editDeadline!),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _editDeadline == null
                          ? AppColors.muted
                          : AppColors.ink,
                      minimumSize: const Size.fromHeight(46),
                      side: const BorderSide(color: AppColors.line),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                    ),
                  ),
                ),
                if (_editDeadline != null)
                  IconButton(
                    tooltip: '마감일 지우기',
                    onPressed: () => setState(() => _editDeadline = null),
                    icon: const Icon(Icons.close, size: 18),
                  ),
              ],
            ),

            const SectionTitle('연락 방법', aside: '선택'),
            LabeledField(
              controller: _editContact,
              hint: '오픈채팅 링크 (https://open.kakao.com/...)',
              keyboardType: TextInputType.url,
            ),
            const SizedBox(height: 6),
            Text('신청이 수락된 팀원에게만 보여 줄 예정이에요.', style: AppText.caption),
            ErrorText(_error),
            ],
          ] else ...[
            const SectionTitle('프로젝트 소개'),
            Text(
              post.description.isEmpty ? post.desc : post.description,
              style: AppText.body.copyWith(fontSize: 13.5, height: 1.65),
            ),
            if (post.contactLink != null && post.contactLink!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(
                    Icons.chat_bubble_outline,
                    size: 15,
                    color: AppColors.muted,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      post.contactLink!,
                      style: AppText.caption.copyWith(color: AppColors.muted),
                    ),
                  ),
                ],
              ),
            ],
            const SectionTitle('구하는 팀원'),
            if (post.wantedRoles.isEmpty) ...[
              Text('상관없어요', style: AppText.small),
            ] else ...[
              ChipWrap(
                children: [for (final r in post.wantedRoles) _RoleTag(r)],
              ),
            ],
            const SizedBox(height: 8),
            const Divider(),
            if (!canApply) ...[
              if (_prev != null) _AppliedBanner(application: _prev),
              const SizedBox(height: 16),
              AppCard(
                color: AppColors.soft,
                child: Text(
                  _prev != null ? '모집이 마감돼서 신청을 고치거나 취소할 수 없어요.' : '모집이 끝난 팀이에요.',
                  style: AppText.small.copyWith(fontSize: 13),
                ),
              ),
            ] else ...[
              if (_prev != null)
                _AppliedBanner(application: _prev, onCancel: _cancel),
              const SectionTitle('맡고 싶은 역할'),
              ChipWrap(
                children: [
                  for (final r in {
                    ...post.wantedRoles.where((x) => x != '상관없음'),
                    '상관없어요',
                  })
                    SelectChip(
                      label: r,
                      selected: _role == r,
                      onTap: () => setState(() => _role = r),
                    ),
                ],
              ),
              const SectionTitle('참여 가능한 시간'),
              ChipWrap(
                children: [
                  for (final t in _times)
                    SelectChip(
                      label: t,
                      selected: _time == t,
                      onTap: () => setState(() => _time = t),
                    ),
                ],
              ),
              const SectionTitle('팀장에게 한마디'),
              LabeledField(
                controller: _message,
                maxLines: 4,
                maxLength: 300,
                hint: '예) 엑셀은 처음이지만 꾸준히 참여할 수 있어요!',
              ),
              SectionTitle('내 활동 기록 함께 보내기', aside: '선택'),
              for (final r in state.records)
                CheckboxListTile(
                  value: _shared.contains(r.id),
                  onChanged: (v) => setState(() {
                    if (v == true) {
                      _shared.add(r.id);
                    } else {
                      _shared.remove(r.id);
                    }
                  }),
                  title: Text(
                    r.title,
                    style: AppText.body.copyWith(fontSize: 13),
                  ),
                  subtitle: Text(
                    'STEP ${r.step} · ${r.date}',
                    style: AppText.caption.copyWith(fontSize: 11),
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: AppColors.green,
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                ),
              ErrorText(_error),
            ],
          ],
        ],
      ),
    );
  }
}

class _PostSummary extends StatelessWidget {
  const _PostSummary({required this.post});
  final TeamPost post;

  @override
  Widget build(BuildContext context) {
    final p = post;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.paper,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.greenLine, width: 2.0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(p.category, style: AppText.caption.copyWith(fontSize: 11)),
              const SizedBox(width: 6),
              TagBadge(p.recruitLabel, tone: p.isFull ? BadgeTone.gray : BadgeTone.green),
            ],
          ),
          const SizedBox(height: 6),
          Text(p.title, style: AppText.h2.copyWith(fontSize: 17)),
          Text(p.desc, style: AppText.small.copyWith(fontSize: 12.5)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              _Meta(
                Icons.calendar_today_outlined,
                '${p.weeks}주 · 주 ${p.perWeek}회',
              ),
              _Meta(Icons.place_outlined, p.mode),
              if (p.deadline != null)
                _Meta(
                  Icons.timer_outlined,
                  '${p.deadline!.substring(5).replaceAll('-', '/')} 모집 마감',
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 14, color: AppColors.muted),
      const SizedBox(width: 4),
      Text(
        text,
        style: AppText.caption.copyWith(fontSize: 12, color: AppColors.muted),
      ),
    ],
  );
}

/// 팀장 + 팀원. 누르면 팀원 프로필
class _Members extends StatelessWidget {
  const _Members({required this.post});
  final TeamPost post;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final people = [
      post.leaderId,
      ...post.memberIds,
    ].map(state.memberById).whereType<TeamMember>().toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle('팀원 ${post.current}/${post.max}'),
        SizedBox(
          height: 84,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final m in people)
                _MemberTile(
                  name: m.id == state.user.id ? '${m.name}(나)' : m.name,
                  sub: m.id == post.leaderId ? '팀장' : '팀원',
                  leader: m.id == post.leaderId,
                  onTap: () => AppNav.toMemberProfile(context, m.id),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MemberTile extends StatelessWidget {
  const _MemberTile({
    required this.name,
    required this.sub,
    required this.leader,
    required this.onTap,
  });
  final String name;
  final String sub;
  final bool leader;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: onTap,
        child: SizedBox(
          width: 64,
          child: Column(
            children: [
              Avatar(
                name: name,
                size: 46,
                color: leader ? AppColors.green : AppColors.dim,
              ),
              const SizedBox(height: 4),
              Text(
                name,
                style: AppText.bodyBold.copyWith(fontSize: 12),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                sub,
                style: AppText.caption.copyWith(
                  fontSize: 10.5,
                  color: leader ? AppColors.green : AppColors.subtle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleTag extends StatelessWidget {
  const _RoleTag(this.role);
  final String role;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.greenLight,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.greenLine),
      ),
      child: Text(
        role,
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: AppColors.greenDark,
        ),
      ),
    );
  }
}

class _AppliedBanner extends StatelessWidget {
  const _AppliedBanner({required this.application, this.onCancel});
  final TeamApplication application;

  /// null 이면 '신청 취소' 버튼을 숨겨요 (모집이 끝난 팀)
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: AppColors.greenLight,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle, size: 18, color: AppColors.green),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '신청 완료 · ${applicationStatusLabel[application.status]}\n${application.role} · ${application.availableTime}',
              style: AppText.small.copyWith(
                fontSize: 12.5,
                color: AppColors.greenDark,
              ),
            ),
          ),
          if (onCancel != null)
            TextButton(
              onPressed: onCancel,
              child: const Text(
                '신청 취소',
                style: TextStyle(fontSize: 12, color: AppColors.subtle),
              ),
            )
          else
            const SizedBox(width: 8),
        ],
      ),
    );
  }
}

/// 내 글에 들어온 신청 (팀장만). 수락하면 팀원 목록·인원에 바로 들어가요.
class _Applicants extends StatelessWidget {
  const _Applicants({required this.post});
  final TeamPost post;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final list = state.applicantsOf(post.id);
    final pending = list
        .where((a) => a.status == ApplicationStatus.pending)
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          '들어온 신청 ${list.length}',
          aside: pending > 0 ? '응답 대기 $pending' : null,
        ),
        if (state.applicantsLoading(post.id))
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (list.isEmpty)
          AppCard(
            color: AppColors.soft,
            child: Text(
              state.signedInToServer
                  ? '아직 들어온 신청이 없어요.'
                  : '서버에 로그인하면 들어온 신청을 볼 수 있어요. (미리보기 모드)',
              style: AppText.small.copyWith(fontSize: 13),
            ),
          ),
        for (final a in list) _ApplicantCard(post: post, applicant: a),
      ],
    );
  }
}

class _ApplicantCard extends StatelessWidget {
  const _ApplicantCard({required this.post, required this.applicant});
  final TeamPost post;
  final TeamApplicant applicant;

  void _decide(BuildContext context, bool accept) {
    final err = context.read<AppState>().decideApplicant(
      post.id,
      applicant.applicantId,
      accept: accept,
    );
    showToast(
      context,
      err ?? (accept ? '${applicant.applicantName}님을 팀원으로 받았어요' : '신청을 거절했어요'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = applicant;
    final app = a.application;
    final tone = switch (a.status) {
      ApplicationStatus.accepted => BadgeTone.green,
      ApplicationStatus.rejected => BadgeTone.gray,
      ApplicationStatus.pending => BadgeTone.amber,
    };
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: () => AppNav.toMemberProfile(context, a.applicantId),
            child: Row(
              children: [
                Avatar(name: a.applicantName, size: 34, color: AppColors.dim),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(a.applicantName, style: AppText.bodyBold),
                      Text(
                        '${app.role} · ${app.availableTime}',
                        style: AppText.caption.copyWith(fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                TagBadge(applicationStatusLabel[a.status]!, tone: tone),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            app.message,
            style: AppText.body.copyWith(fontSize: 13, height: 1.5),
          ),
          if (a.sharedRecords.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '함께 보낸 활동 기록 ${a.sharedRecords.length}개',
              style: AppText.caption.copyWith(fontSize: 11.5),
            ),
            for (final r in a.sharedRecords)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: InkWell(
                  onTap: () =>
                      AppNav.toMemberActivity(context, a.applicantId, tab: 1),
                  child: Text(
                    '· ${r.title} (STEP ${r.step} · ${r.date})',
                    style: AppText.small.copyWith(fontSize: 12.5),
                  ),
                ),
              ),
          ],
          const SizedBox(height: 10),
          if (a.status == ApplicationStatus.pending)
            Row(
              children: [
                Expanded(
                  child: AppButton(
                    label: '거절',
                    small: true,
                    variant: ButtonVariant.outline,
                    onPressed: () => _decide(context, false),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: AppButton(
                    label: post.isFull ? '모집 완료' : '수락',
                    small: true,
                    onPressed: post.isFull
                        ? null
                        : () => _decide(context, true),
                  ),
                ),
              ],
            )
          else
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: a.status == ApplicationStatus.rejected && post.isFull
                    ? null
                    : () => _decide(
                        context,
                        a.status == ApplicationStatus.rejected,
                      ),
                child: Text(
                  a.status == ApplicationStatus.accepted
                      ? '팀에서 빼기 (거절로 바꾸기)'
                      : '다시 수락하기',
                  style: const TextStyle(fontSize: 12, color: AppColors.subtle),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MyPostCloseBar extends StatelessWidget {
  const _MyPostCloseBar({required this.post});
  final TeamPost post;

  Future<void> _toggleClose(BuildContext context) async {
    final willClose = !post.isClosed;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(willClose ? '모집을 마감할까요?' : '모집을 다시 열까요?'),
        content: Text(
          willClose
              ? '마감하면 새 신청을 받지 않아요. (현재 ${post.current}/${post.max}명)'
              : '모집 중 상태로 되돌려 새 신청을 받을 수 있어요.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(willClose ? '마감하기' : '다시 열기'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) {
      return;
    }

    context.read<AppState>().setTeamPostClosed(post.id, willClose);
    showToast(context, willClose ? '모집을 마감했어요' : '모집을 다시 열었어요');
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            post.isClosed
                ? '현재 모집이 마감된 상태예요'
                : '모집 중 · 내용을 바로 고치고 아래 수정하기를 누르세요',
            style: AppText.caption.copyWith(
              fontSize: 12,
              color: AppColors.muted,
            ),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton.icon(
          onPressed: () => _toggleClose(context),
          icon: Icon(
            post.isClosed ? Icons.lock_open : Icons.lock_outline,
            size: 16,
          ),
          label: Text(post.isClosed ? '모집 재개' : '모집 마감'),
          style: OutlinedButton.styleFrom(
            foregroundColor: post.isClosed
                ? AppColors.greenDark
                : AppColors.ink,
            side: BorderSide(
              color: post.isClosed ? AppColors.green : AppColors.line,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
          ),
        ),
      ],
    );
  }
}
