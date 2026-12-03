// 회원가입 (청년 / 활동기관)
// 서버(Firebase)가 연결되어 있으면 Firebase Authentication 계정을 만들고 Users/{uid} 문서에 가입 정보를 저장합니다.
// 서버 없이 실행 중이어도 비밀번호(6자 이상 · 확인 일치)는 꼭 받고, 그 실행 동안 이메일·비밀번호로 로그인할 수 있어요.
// 이메일은 형식이 틀리면 칸 아래에 바로 알려 주고, 생년월일(YYYYMMDD)로 만 나이를 계산하고,
// 연락처는 숫자만 쳐도 010-0000-0000 모양으로 바뀌고, 주소는 시·도 → 시·군·구를 골라요.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../data/regions.dart';
import '../../models/models.dart';
import '../../router/routes.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  UserRole _role = UserRole.youth;
  String _gender = 'female';
  Education? _education;
  bool _agree = false;
  bool _busy = false;
  bool _showPw = false;
  String? _error;

  /// 주소: 시·도 / 시·군·구
  String? _sido;
  String? _sigungu;
  final _f = {
    for (final k in ['email', 'password', 'password2', 'name', 'birth', 'phone', 'major'])
      k: TextEditingController(),
  };

  @override
  void dispose() {
    for (final c in _f.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final state = context.read<AppState>();
    String? err;
    final birthText = _f['birth']!.text.trim();
    final birth = parseBirth(birthText);
    if (!isEmailFormat(_f['email']!.text)) {
      err = '이메일 형식이 아니에요. 예: example@email.com';
    } else if (_f['password']!.text.isEmpty) {
      err = '비밀번호를 입력해 주세요.';
    } else if (_f['password']!.text.length < 6) {
      err = '비밀번호는 6자 이상으로 정해 주세요.';
    } else if (_f['password2']!.text.isEmpty) {
      err = '비밀번호를 한 번 더 입력해 주세요.';
    } else if (_f['password']!.text != _f['password2']!.text) {
      err = '비밀번호 확인이 맞지 않아요.';
    } else if (_f['name']!.text.trim().isEmpty) {
      err = _role == UserRole.youth ? '이름을 입력해 주세요.' : '기관명을 입력해 주세요.';
    } else if (_role == UserRole.youth && birthText.isNotEmpty && birth == null) {
      err = '생년월일을 YYYYMMDD 8자리로 맞게 적어 주세요. 예: 20010306';
    } else if (!_agree) {
      err = '개인정보 수집·이용에 동의해 주세요.';
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    AppUser fill(AppUser u) => u.copyWith(
          email: _f['email']!.text.trim(),
          name: _f['name']!.text.trim(),
          age: birth == null ? 0 : ageOn(birth, DateTime.now()),
          birthDate: birth == null ? '' : _ymd(birth),
          gender: _gender,
          phone: _f['phone']!.text,
          major: _f['major']!.text,
          education: _role == UserRole.youth ? (_education?.label ?? '') : '',
          address: [?_sido, ?_sigungu].join(' '),
          addressDetail: '',
        );

    if (state.hasBackend) {
      setState(() {
        _busy = true;
        _error = null;
      });
      final failed = await state.signUp(
        email: _f['email']!.text,
        password: _f['password']!.text,
        role: _role,
        fill: fill,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = failed;
      });
      if (failed != null) return;
      showToast(context, '가입했어요! ${_f['email']!.text.trim()} 로 인증 메일을 보냈어요.');
    } else {
      // 서버 없이 실행 중: 이 실행 동안만 계정을 기억합니다. (로그인할 때 비밀번호 확인)
      final failed = state.signUpLocal(email: _f['email']!.text, password: _f['password']!.text, role: _role, fill: fill);
      if (failed != null) {
        setState(() => _error = failed);
        return;
      }
    }
    if (!mounted) return;
    AppNav.resetTo(context, _role == UserRole.youth ? Routes.diagnosis : Routes.main);
  }

  // 폼 배치를 바꾸지 않고 입력칸 아래에 메뉴를 겹쳐 표시합니다.
  Widget _buildEducationField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('학력', style: AppText.small.copyWith(fontSize: 12)),
        const SizedBox(height: 4),
        Builder(builder: (fieldContext) {
          return InkWell(
            onTap: () async {
              final field = fieldContext.findRenderObject() as RenderBox;
              final overlay = Overlay.of(fieldContext)
                  .context.findRenderObject() as RenderBox;
              final origin = field.localToGlobal(Offset.zero, ancestor: overlay);
              final media = MediaQuery.of(fieldContext);
              final top = origin.dy + field.size.height + 4;
              final bottom = overlay.size.height -
                  media.viewInsets.bottom - media.padding.bottom - 8;
              final height = (bottom - top).clamp(0.0, 192.0).toDouble();
              if (height < 48) return;
              final selected = await showGeneralDialog<Education>(
                context: context,
                useRootNavigator: false,
                barrierDismissible: true,
                barrierLabel: MaterialLocalizations.of(context)
                    .modalBarrierDismissLabel,
                barrierColor: AppColors.ink.withValues(alpha: 0),
                transitionDuration: const Duration(milliseconds: 300),
                pageBuilder: (menuContext, animation, secondaryAnimation) {
                  return Material(
                    color: AppColors.paper,
                    surfaceTintColor: AppColors.paper,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      side: const BorderSide(color: AppColors.line),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: SizedBox(
                      height: height,
                      child: ListView.builder(
                        primary: false,
                        padding: EdgeInsets.zero,
                        itemExtent: 48,
                        itemCount: Education.values.length,
                        itemBuilder: (context, index) {
                          final option = Education.values[index];
                          return InkWell(
                            onTap: () => Navigator.of(menuContext).pop(option),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  option.label,
                                  style: AppText.body.copyWith(fontSize: 14),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  );
                },
                transitionBuilder: (context, animation, secondaryAnimation, child) {
                  final curve = CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                    reverseCurve: Curves.easeInCubic,
                  );
                  // 배경과 글자를 포함한 메뉴 전체에 같은 애니메이션 적용.
                  return Stack(
                    children: [
                      Positioned(
                        left: origin.dx,
                        top: top,
                        width: field.size.width,
                        child: SizeTransition(
                          sizeFactor: curve,
                          alignment: Alignment.center,
                          child: FadeTransition(opacity: animation, child: child),
                        ),
                      ),
                    ],
                  );
                },
              );
              if (!mounted || selected == null) return;
              setState(() => _education = selected);
            },
            child: InputDecorator(
              isEmpty: _education == null,
              decoration: const InputDecoration(),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _education?.label ?? '선택',
                      style: _education == null
                          ? AppText.body.copyWith(fontSize: 14).merge(
                              Theme.of(context).inputDecorationTheme.hintStyle,
                            )
                          : AppText.body.copyWith(fontSize: 14),
                    ),
                  ),
                  const Icon(Icons.expand_more, color: AppColors.muted),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  // 세로 배치에서는 Expanded를 쓰지 않아 스크롤 높이 충돌을 피합니다.
  Widget _pairChild({required bool narrow, required Widget child}) {
    return narrow ? child : Expanded(child: child);
  }

  @override
  Widget build(BuildContext context) {
    final youth = _role == UserRole.youth;
    return LayoutBuilder(
      builder: (context, viewport) {
        // 웹의 가로 폭 전체로 입력칸이 늘어나지 않도록 제한합니다.
        const maxFormWidth = 480.0;
        final horizontal = (viewport.maxWidth * 0.05).clamp(16.0, 24.0).toDouble();
        return Scaffold(
          appBar: AppBar(title: const Text('회원가입')),
          bottomNavigationBar: BottomBar(
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: maxFormWidth),
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppButton(label: _busy ? '가입 중…' : '가입하기', onPressed: _busy ? null : _submit),
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '이미 계정이 있나요? ',
                              style: AppText.small.copyWith(fontSize: 12.5),
                            ),
                            GestureDetector(
                              onTap: () => Navigator.pushNamed(context, Routes.login),
                              child: Text(
                                '로그인',
                                style: AppText.body.copyWith(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.black,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 25)
                    ],
                  ),
                ),
              ),
            ),
          ),
          body: SafeArea(
            bottom: false,
            child: LayoutBuilder(
              builder: (context, bodySize) {
                final vertical = (bodySize.maxHeight * 0.025).clamp(12.0, 24.0).toDouble();
                return SingleChildScrollView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.symmetric(horizontal: horizontal, vertical: vertical),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: maxFormWidth),
                      child: LayoutBuilder(
                        builder: (context, formSize) {
                          final narrow = formSize.maxWidth < 340;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
          Text('가입 정보를 입력해 주세요', style: AppText.h1),
          const SizedBox(height: 12),
          Segmented<UserRole>(
            value: _role,
            onChanged: (v) => setState(() => _role = v),
            options: const [(UserRole.youth, '청년'), (UserRole.institution, '활동 제공자')],
          ),
          const SizedBox(height: 16),
          LabeledField(
            label: '이메일',
            hint: 'example@email.com',
            controller: _f['email'],
            keyboardType: TextInputType.emailAddress,
            onChanged: (_) => setState(() {}),
            // 적는 중에 형식이 틀리면 바로 알려 줘요
            errorText: _f['email']!.text.trim().isEmpty || isEmailFormat(_f['email']!.text) ? null : '이메일 형식이 아니에요',
          ),
          const SizedBox(height: 12),
          LabeledField(
            label: '비밀번호',
            hint: '6자 이상',
            controller: _f['password'],
            obscure: !_showPw,
            suffix: IconButton(
              tooltip: '비밀번호 보기',
              icon: Icon(_showPw ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: AppColors.subtle),
              onPressed: () => setState(() => _showPw = !_showPw),
            ),
          ),
          const SizedBox(height: 8),
          LabeledField(hint: '비밀번호 확인', controller: _f['password2'], obscure: !_showPw),
          const SizedBox(height: 12),
          if (youth) ...[
            Row(children: [
              Expanded(flex: 2, child: LabeledField(label: '이름', hint: '이름', controller: _f['name'])),
              const SizedBox(width: 10),
              Expanded(
                child: LabeledField(
                  label: '생년월일',
                  hint: 'YYYYMMDD',
                  controller: _f['birth'],
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => setState(() {}),
                  errorText: _f['birth']!.text.length == 8 && parseBirth(_f['birth']!.text) == null ? '날짜를 확인해 주세요' : null,
                ),
              ),
            ]),
            const SizedBox(height: 12),
            Flex(
              direction: narrow ? Axis.vertical : Axis.horizontal,
              crossAxisAlignment: narrow ? CrossAxisAlignment.stretch : CrossAxisAlignment.end,
              children: [
              _pairChild(narrow: narrow,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('성별', style: AppText.small.copyWith(fontSize: 12)),
                  const SizedBox(height: 6),
                  Segmented<String>(
                    value: _gender,
                    onChanged: (v) => setState(() => _gender = v),
                    options: const [('female', '여성'), ('male', '남성')],
                  ),
                ]),
              ),
              SizedBox(width: narrow ? 0 : 10, height: narrow ? 12 : 0),
              _pairChild(narrow: narrow, child: LabeledField(label: '연락처', hint: '010-0000-0000', controller: _f['phone'], keyboardType: TextInputType.phone, inputFormatters: [PhoneFormatter()])),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: LabeledField(label: '학부', hint: '예: 경영학부', controller: _f['major'])),
              const SizedBox(width: 10),
              Expanded(child: _buildEducationField()),
            ]),
          ] else ...[
            LabeledField(label: '기관명', hint: '예: 서울청년센터', controller: _f['name']),
            const SizedBox(height: 12),
            LabeledField(label: '담당자 연락처', hint: '02-000-0000', controller: _f['phone'], keyboardType: TextInputType.phone, inputFormatters: [PhoneFormatter()]),
            const TodoBox('기관 인증 항목(사업자등록번호, 증빙 서류 등) 정해지면 추가'),
          ],
          const SizedBox(height: 4),
          // 주소: 시·도 → 시·군·구 선택 (상세 주소는 받지 않아요)
          Text('지역', style: AppText.small.copyWith(fontSize: 12)),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: const ValueKey('sido'),
                initialValue: _sido,
                isExpanded: true,
                hint: const Text('시·도', style: TextStyle(fontSize: 14)),
                style: AppText.body.copyWith(fontSize: 14),
                items: [
                  for (final s in kRegions.keys) DropdownMenuItem(value: s, child: Text(s)),
                ],
                onChanged: (v) => setState(() {
                  _sido = v;
                  _sigungu = null;
                }),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String>(
                // 시·도가 바뀌면 시·군·구 칸을 새로 그려서 비워요
                key: ValueKey('sigungu-$_sido'),
                initialValue: _sigungu,
                isExpanded: true,
                hint: const Text('시·군·구', style: TextStyle(fontSize: 14)),
                style: AppText.body.copyWith(fontSize: 14),
                items: [
                  for (final g in kRegions[_sido] ?? const <String>[]) DropdownMenuItem(value: g, child: Text(g)),
                ],
                onChanged: _sido == null ? null : (v) => setState(() => _sigungu = v),
              ),
            ),
          ]),
          const SizedBox(height: 16),
          InkWell(
  onTap: () => setState(() => _agree = !_agree),
  child: Padding(
    padding: const EdgeInsets.symmetric(vertical: 0),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // 흰색 배경 위에 검정 체크박스 아이콘 표시.
        Icon(
  _agree
      ? Icons.check_box
      : Icons.check_box_outline_blank,
  size: 20,
  color: _agree
      ? AppColors.ink
      : AppColors.subtle,
),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '[필수] 개인정보 수집·이용 동의',
            style: AppText.body.copyWith(fontSize: 14),
          ),
        ),
      ],
    ),
  ),
),

          ErrorText(_error),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

// ───────────────────────── 입력 확인 도우미 (테스트에서도 씀)

/// 이메일 형식인지 (아이디@도메인.끝)
bool isEmailFormat(String v) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v.trim());

/// 'YYYYMMDD' → 날짜. 없는 날짜(20010230)나 미래, 1900년 이전이면 null
DateTime? parseBirth(String v) {
  if (!RegExp(r'^\d{8}$').hasMatch(v)) return null;
  final y = int.parse(v.substring(0, 4));
  final m = int.parse(v.substring(4, 6));
  final d = int.parse(v.substring(6, 8));
  final date = DateTime(y, m, d);
  if (date.year != y || date.month != m || date.day != d) return null;
  if (y < 1900 || date.isAfter(DateTime.now())) return null;
  return date;
}

/// [birth] 기준 [today] 의 만 나이
int ageOn(DateTime birth, DateTime today) {
  var age = today.year - birth.year;
  if (today.month < birth.month || (today.month == birth.month && today.day < birth.day)) age--;
  return age;
}

String _ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// 숫자만 쳐도 010-1234-5678 모양으로 (서울 02 번호는 02-123-4567 / 02-1234-5678)
class PhoneFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final text = formatPhone(newValue.text);
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

String formatPhone(String input) {
  var d = input.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('02')) {
    if (d.length > 10) d = d.substring(0, 10);
    if (d.length <= 2) return d;
    if (d.length <= 5) return '${d.substring(0, 2)}-${d.substring(2)}';
    if (d.length <= 9) return '${d.substring(0, 2)}-${d.substring(2, 5)}-${d.substring(5)}';
    return '${d.substring(0, 2)}-${d.substring(2, 6)}-${d.substring(6)}';
  }
  if (d.length > 11) d = d.substring(0, 11);
  if (d.length <= 3) return d;
  if (d.length <= 7) return '${d.substring(0, 3)}-${d.substring(3)}';
  if (d.length <= 10) return '${d.substring(0, 3)}-${d.substring(3, 6)}-${d.substring(6)}';
  return '${d.substring(0, 3)}-${d.substring(3, 7)}-${d.substring(7)}';
}
