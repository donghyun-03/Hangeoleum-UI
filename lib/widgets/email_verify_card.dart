// 이메일 인증 안내 카드 — 서버 계정인데 아직 메일 인증을 안 했을 때 내 정보 화면 위에 보여요.
// 인증을 안 해도 앱은 다 쓸 수 있어요. (비밀번호 찾기 메일이 제대로 가는지 확인하는 용도)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'common.dart';

class EmailVerifyCard extends StatefulWidget {
  const EmailVerifyCard({super.key});

  @override
  State<EmailVerifyCard> createState() => _EmailVerifyCardState();
}

class _EmailVerifyCardState extends State<EmailVerifyCard> {
  bool _busy = false;

  Future<void> _resend() async {
    setState(() => _busy = true);
    final err = await context.read<AppState>().sendEmailVerification();
    if (!mounted) return;
    setState(() => _busy = false);
    showToast(context, err ?? '인증 메일을 보냈어요. 메일함(스팸함도)을 확인해 주세요.');
  }

  Future<void> _check() async {
    setState(() => _busy = true);
    final ok = await context.read<AppState>().checkEmailVerified();
    if (!mounted) return;
    setState(() => _busy = false);
    showToast(context, ok ? '이메일 인증이 끝났어요!' : '아직 인증 전이에요. 메일의 링크를 누른 뒤 다시 눌러 주세요.');
  }

  @override
  Widget build(BuildContext context) {
    final email = context.watch<AppState>().user.email;
    return AppCard(
      color: AppColors.soft,
      margin: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.mark_email_unread_outlined, size: 18, color: AppColors.green),
          const SizedBox(width: 6),
          Expanded(child: Text('이메일 인증이 아직 안 됐어요', style: AppText.bodyBold.copyWith(fontSize: 13.5))),
        ]),
        const SizedBox(height: 4),
        Text('$email 로 보낸 메일의 링크를 눌러 주세요.', style: AppText.small.copyWith(fontSize: 12.5)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: AppButton(
              label: '메일 다시 보내기',
              small: true,
              variant: ButtonVariant.outline,
              onPressed: _busy ? null : _resend,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: AppButton(label: '인증했어요', small: true, onPressed: _busy ? null : _check)),
        ]),
      ]),
    );
  }
}
