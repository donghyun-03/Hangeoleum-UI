// 로그인
// 흐름: 청년(진단 전) → AI 대화 / 진단한 청년·기관 → 메인(홈) / 회원가입
// 서버(Firebase)가 연결되어 있으면 Firebase Authentication 으로 로그인하고, 아니면 예전처럼 샘플 사용자로 들어갑니다.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../router/main_tabs.dart';
import '../../router/routes.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _pw = TextEditingController();
  bool _showPw = false;
  bool _auto = true; // 자동 로그인 (이 기기에 저장, 다음 실행 때 로그인 이어 가기)
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // 이미 로그인된 계정이 있으면 바로 홈으로 (앱 실행당 한 번)
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryRestore());
  }

  Future<void> _tryRestore() async {
    final state = context.read<AppState>();
    if (!state.hasBackend) return;
    setState(() => _busy = true);
    final ok = await state.restoreSession();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _auto = state.autoLogin; // 마지막으로 고른 값
    });
    if (ok) _goHome(state.user.diagnosed);
  }

  @override
  void dispose() {
    _email.dispose();
    _pw.dispose();
    super.dispose();
  }

  /// 개발용 미리보기: 샘플 사용자로 들어가기 (서버에 저장 안 함)
  void _enter(UserRole role, {required bool diagnosed}) {
    context.read<AppState>().loginAs(role, diagnosed: diagnosed);
    _goHome(diagnosed);
  }

  void _goHome(bool diagnosed) {
    context.read<MainTabs>().go(MainTab.home);
    AppNav.resetTo(context, diagnosed ? Routes.main : Routes.diagnosis);
  }

  Future<void> _login() async {
    if (!RegExp(r'^\S+@\S+\.\S+$').hasMatch(_email.text.trim())) {
      setState(() => _error = '이메일을 확인해 주세요.');
      return;
    }
    if (_pw.text.isEmpty) {
      setState(() => _error = '비밀번호를 입력해 주세요.');
      return;
    }
    final state = context.read<AppState>();
    if (!state.hasBackend) {
      // 서버 없이 실행 중 (Firebase 연결 안 됨): 이 실행에서 가입한 이메일·비밀번호가 맞아야 들어가요.
      final err = state.signInLocal(_email.text, _pw.text);
      setState(() => _error = err);
      if (err == null) _goHome(state.user.diagnosed);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await state.signIn(_email.text, _pw.text, autoLogin: _auto);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
    if (err == null) _goHome(state.user.diagnosed);
  }

  Future<void> _resetPassword() async {
    if (!RegExp(r'^\S+@\S+\.\S+$').hasMatch(_email.text.trim())) {
      setState(() => _error = '비밀번호를 찾을 이메일을 위 칸에 입력해 주세요.');
      return;
    }
    final err = await context.read<AppState>().sendPasswordReset(_email.text);
    if (!mounted) return;
    setState(() => _error = err);
    if (err == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('비밀번호 재설정 메일을 보냈어요. 메일함을 확인해 주세요.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 48, 24, 32),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(color: AppColors.green, borderRadius: BorderRadius.circular(16)),
                child: Image.asset('assets/images/logo.png', width: 80, height: 80, fit: BoxFit.contain, semanticLabel: '앱 로고',),
              ),
            ),
            const SizedBox(height: 16),
            Text('한걸음', style: AppText.h1.copyWith(fontSize: 24)),
            Text('지금 할 수 있는 다음 한 걸음', style: AppText.body.copyWith(color: AppColors.muted)),
            const SizedBox(height: 40),
            // 이메일에서 엔터 → 비밀번호 칸, 비밀번호에서 엔터 → 로그인
            LabeledField(
              controller: _email,
              hint: '이메일',
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              onSubmitted: (_) => FocusScope.of(context).nextFocus(),
            ),
            const SizedBox(height: 10),
            LabeledField(
              controller: _pw,
              hint: '비밀번호',
              obscure: !_showPw,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) {
                if (!_busy) _login();
              },
              suffix: IconButton(
                tooltip: '비밀번호 보기',
                icon: Icon(_showPw ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18, color: AppColors.subtle),
                onPressed: () => setState(() => _showPw = !_showPw),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                InkWell(
                  onTap: () => setState(() => _auto = !_auto),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      Icon(_auto ? Icons.check_box : Icons.check_box_outline_blank, size: 18, color: _auto ? AppColors.green : AppColors.subtle),
                      const SizedBox(width: 6),
                      Text('자동 로그인', style: AppText.small.copyWith(fontSize: 12)),
                    ]),
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: _resetPassword,
                  child: Text('비밀번호 찾기', style: AppText.caption.copyWith(fontSize: 12)),
                ),
              ],
            ),
            ErrorText(_error),
            const SizedBox(height: 10),
            AppButton(label: _busy ? '로그인 중…' : '로그인', onPressed: _busy ? null : _login),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('아직 계정이 없나요? ', style: AppText.caption.copyWith(fontSize: 12.5)),
                GestureDetector(
                  onTap: () => Navigator.pushNamed(context, Routes.signup),
                  child: Text('회원가입', style: AppText.bodyBold.copyWith(fontSize: 12.5)),
                ),
              ],
            ),

            // 개발용 미리보기: 백엔드 없이 각 흐름 확인
            const SizedBox(height: 36),
            const TodoBox('개발용 미리보기 버튼입니다. 샘플 사용자로 들어가며 서버에 저장하지 않아요. 발표 전에 삭제하세요.'),
            AppButton(
              label: '청년 · 진단 전 → AI 대화',
              small: true,
              variant: ButtonVariant.ghost,
              onPressed: () => _enter(UserRole.youth, diagnosed: false),
            ),
            const SizedBox(height: 8),
            AppButton(
              label: '청년 · 진단 완료 → 홈',
              small: true,
              variant: ButtonVariant.ghost,
              onPressed: () => _enter(UserRole.youth, diagnosed: true),
            ),
            const SizedBox(height: 8),
            AppButton(
              label: '활동제공자 → 홈',
              small: true,
              variant: ButtonVariant.ghost,
              onPressed: () => _enter(UserRole.institution, diagnosed: true),
            ),
          ],
        ),
      ),
    );
  }
}
