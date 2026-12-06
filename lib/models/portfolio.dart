// 포트폴리오 탭의 카드 한 장 = 완료한 활동 하나(+ 그 활동을 끝내고 쓴 기록들), 또는 활동 없이 쓴 기록 하나
// 활동을 완료하고 기록을 안 써도 카드는 남아요. (예전에는 기록을 안 쓰면 포트폴리오에서 사라졌어요)
import 'models.dart';

class PortfolioItem {
  const PortfolioItem({
    required this.key,
    required this.title,
    required this.step,
    required this.date,
    this.activity,
    this.records = const [],
  });

  /// 공개 설정·삭제에 쓰는 키: 'act:STEP:활동id' (활동 카드) / 'rec:기록id' (기록만 있는 카드)
  final String key;
  final String title;
  final int step;

  /// 완료한 날 (활동 카드) 또는 기록한 날
  final DateTime date;

  /// 완료한 활동. 기록만 있는 카드면 null
  final DoneMission? activity;

  /// 이 활동을 끝내고 쓴 기록 (포트폴리오). 비어 있으면 '작성한 포트폴리오가 없어요'
  final List<ActivityRecord> records;

  bool get isActivity => activity != null;
  bool get hasPortfolio => records.isNotEmpty;

  static String activityKey(int step, String id) => 'act:$step:$id';
  static String recordKey(String id) => 'rec:$id';
  static String essayKey(String id) => 'essay:$id';

  /// 상세 화면의 눈 표시: 활동은 보이되 포트폴리오 내용(기록)만 숨길 때
  static String contentKey(String itemKey) => 'content:$itemKey';
}

/// 'YYYY-MM-DD' → 날짜 (못 읽으면 2000-01-01)
DateTime recordDate(String ymd) => DateTime.tryParse(ymd) ?? DateTime(2000);
