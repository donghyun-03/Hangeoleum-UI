// 하단 탭 상태. 다른 화면에서 탭을 바꾸고 싶을 때 사용합니다.
//   context.read<MainTabs>().go(MainTab.step, step: 4);   // STEP 탭의 STEP 4 로 이동
import 'package:flutter/foundation.dart';

enum MainTab { home, step, record, all }

class MainTabs extends ChangeNotifier {
  MainTab _tab = MainTab.home;
  MainTab get tab => _tab;

  /// STEP 탭에서 선택된 단계 (1~4)
  int _step = 1;
  int get step => _step;

  /// 같은 탭을 다시 눌렀을 때 맨 위로 스크롤하기 위한 카운터
  int _reselectCount = 0;
  int get reselectCount => _reselectCount;

  void go(MainTab tab, {int? step}) {
    if (_tab == tab && (step == null || _step == step)) {
      _reselectCount++;
      notifyListeners();
      return;
    }
    _tab = tab;
    if (step != null) _step = step;
    notifyListeners();
  }

  void selectStep(int step) {
    _step = step;
    notifyListeners();
  }
}