// 활동이 사용자 지역(내 정보의 '지역', 예: '경상북도 구미시')과 맞는지 — 홈 추천(규칙 추천 · AI 후보)에서 씁니다.
//  - STEP 3 온통청년 정책: 정책의 지원 지역(시·도 코드)으로 판단. 다른 지역 정책은 대부분 그 지역 주민만 신청할 수 있어서 추천하지 않아요.
//  - STEP 4 공고·샘플: 카드의 지역 글자('서울', '경기', '전국' …)로 판단. 다른 지역 공고는 맨 뒤로.
//  - 미션·팀 프로젝트: 지역이 없어요 (미션은 어디서나, 팀은 온라인/오프라인 표시만).

import '../data/mock_data.dart';
import '../data/regions.dart';
import '../models/models.dart';

enum RegionFit { mine, nationwide, unknown, other }

/// AI 후보 줄에 붙이는 말
String regionFitLabel(RegionFit f, String region) => switch (f) {
      RegionFit.mine => '우리 지역',
      RegionFit.nationwide => '전국·온라인',
      RegionFit.unknown => '지역 정보 없음',
      RegionFit.other => region.trim().isEmpty ? '다른 지역' : '다른 지역(${region.trim()})',
    };

/// 정렬 순서 (작을수록 먼저)
int regionFitRank(RegionFit f) => switch (f) {
      RegionFit.mine => 0,
      RegionFit.nationwide => 1,
      RegionFit.unknown => 2,
      RegionFit.other => 3,
    };

/// 지역 글자('서울', '경기 · 인천', '전국')가 사용자 시·도([sido], 예: '경상북도')와 맞는지
RegionFit labelRegionFit(String label, String? sido) {
  final l = label.trim();
  if (l.contains('전국') || l.contains('온라인') || l.contains('재택')) return RegionFit.nationwide;
  if (l.isEmpty || l.contains('정보 없음')) return RegionFit.unknown;
  if (sido == null) return RegionFit.unknown;
  final short = kSidoShort[sido] ?? sido;
  return l.contains(short) || l.contains(sido) ? RegionFit.mine : RegionFit.other;
}

/// 교육·공모전·정책·공고가 사용자 주소([address])와 맞는지. 주소가 없으면 전국 것만 nationwide, 나머지는 unknown
RegionFit opportunityRegionFit(Opportunity o, String address) {
  final sido = sidoOf(address);
  if (o.step == 3) {
    final p = findOntongProgram(o.id);
    if (p != null) {
      if (p.isNationwide) return RegionFit.nationwide;
      if (sido == null) return RegionFit.unknown;
      final m = p.regionMatches(address);
      if (m != null) return m ? RegionFit.mine : RegionFit.other;
    }
  }
  return labelRegionFit(o.region, sido);
}
