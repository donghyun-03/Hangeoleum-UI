// 하단 탭 4개(홈 · STEP · 활동 기록 · 전체)를 묶는 메인 화면.
// 탭 화면은 IndexedStack 으로 유지되지만, 다른 탭에 갔다가 돌아오면 그 탭을 새로 그려서 스크롤이 맨 위로 가요.
// (같은 탭 안에서 상세 화면에 들어갔다 뒤로 오면 보던 자리 그대로)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../router/main_tabs.dart';
import '../../theme/app_theme.dart';
import '../all/all_screen.dart';
import '../home/home_screen.dart';
import '../record/record_list_screen.dart';
import '../step/step_screen.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  static const _pages = [HomeScreen(), StepScreen(), RecordListScreen(), AllScreen()];

  /// 탭마다 들어온 횟수. 다른 탭에서 돌아오면 1 늘어서 그 탭이 처음 상태(스크롤 맨 위)로 새로 그려져요.
  final _visits = List.filled(MainTab.values.length, 0);
  MainTab? _last;

  @override
  Widget build(BuildContext context) {
    final tabs = context.watch<MainTabs>();
    if (_last != null && _last != tabs.tab) _visits[tabs.tab.index]++;
    _last = tabs.tab;
    return Scaffold(
      body: IndexedStack(
        index: tabs.tab.index,
        children: [
          for (var i = 0; i < _pages.length; i++)
            KeyedSubtree(key: ValueKey('tab-$i-${_visits[i]}'), child: _pages[i]),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
        child: BottomNavigationBar(
          currentIndex: tabs.tab.index,
          onTap: (i) => tabs.go(MainTab.values[i]),
          type: BottomNavigationBarType.fixed,
          backgroundColor: AppColors.paper,
          elevation: 0,
          selectedItemColor: AppColors.ink,
          unselectedItemColor: AppColors.subtle,
          selectedFontSize: 11,
          unselectedFontSize: 11,
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.home_outlined), activeIcon: Icon(Icons.home), label: '홈'),
            BottomNavigationBarItem(icon: Icon(Icons.bar_chart_outlined), activeIcon: Icon(Icons.bar_chart), label: 'STEP'),
            BottomNavigationBarItem(icon: Icon(Icons.edit_outlined), activeIcon: Icon(Icons.edit), label: '활동 기록'),
            BottomNavigationBarItem(icon: Icon(Icons.grid_view_outlined), activeIcon: Icon(Icons.grid_view), label: '전체'),
          ],
        ),
      ),
    );
  }
}
