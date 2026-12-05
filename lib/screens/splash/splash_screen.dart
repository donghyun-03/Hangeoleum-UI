// 앱을 처음 켤 때 잠깐 보이는 시작 화면: 초록 배경 + 가운데 앱 로고 + 아래 흰색 "한걸음".
// 잠시 뒤 로그인 화면으로 넘어갑니다 (자동 로그인은 로그인 화면이 그대로 처리).

import 'dart:async';

import 'package:flutter/material.dart';

import '../../router/routes.dart';
import '../../theme/app_theme.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  Timer? _timer;

  @override
  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 1800), () {
      if (!mounted) return;
      AppNav.resetTo(context, Routes.login); // pushReplacementNamed 대신 사용
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Stack(
            children: [
              Center(
                child: Image.asset(
                  'assets/images/flash_logo.png',
                  width: 128,
                  height: 128,
                  fit: BoxFit.contain,
                  semanticLabel: '앱 로고',
                ),
              ),
              const Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: EdgeInsets.only(bottom: 56),
                  child: Text(
                    '한걸음',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2,
                      color: AppColors.ink,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
