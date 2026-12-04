// 지역 검색(회원가입·내 정보 수정)과 추천의 지역 맞춤
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hangeoleum/data/home_recommendation_data.dart';
import 'package:hangeoleum/data/regions.dart';
import 'package:hangeoleum/models/models.dart';
import 'package:hangeoleum/services/readiness_ai.dart';
import 'package:hangeoleum/services/readiness_service.dart';
import 'package:hangeoleum/services/recommend_ai.dart';
import 'package:hangeoleum/services/region_fit.dart';
import 'package:hangeoleum/state/app_state.dart';
import 'package:hangeoleum/widgets/region_search_field.dart';

void main() {
  group('지역 검색', () {
    test('시·군·구 이름, 시·도 짧은 이름, 붙여 쓰기로 찾는다', () {
      expect(searchRegions('구미'), ['경상북도 구미시']);
      expect(searchRegions('경북 안동'), ['경상북도 안동시']);
      expect(searchRegions('경북구미'), ['경상북도 구미시']);
      expect(searchRegions('강남').first, '서울특별시 강남구');
      expect(searchRegions('경북').first, '경상북도'); // 시·도 전체가 먼저
      expect(searchRegions('광주').take(2), ['광주광역시', '경기도 광주시']);
      expect(searchRegions('서울 중'), ['서울특별시 중구', '서울특별시 중랑구']);
      expect(searchRegions('  '), isEmpty);
      expect(searchRegions('없는동네'), isEmpty);
    });

    test('목록에 있는 지역인지', () {
      expect(isKnownRegion('경상북도 구미시'), isTrue);
      expect(isKnownRegion('경상북도'), isTrue);
      expect(isKnownRegion('서울특별시 마포구 월드컵북로'), isFalse); // 예전 주소
      expect(sidoOf('서울특별시 마포구 월드컵북로'), '서울특별시');
      expect(sidoOf(''), isNull);
    });

    testWidgets('글자를 치고 목록에서 누르면 그 지역으로 정해진다', (tester) async {
      String? picked;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: RegionSearchField(onChanged: (v) => picked = v)),
      ));
      await tester.tap(find.byKey(const ValueKey('region-search')));
      await tester.enterText(find.byKey(const ValueKey('region-search')), '구미');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('region-경상북도 구미시')));
      await tester.pump();
      expect(picked, '경상북도 구미시');
      expect(find.byKey(const ValueKey('region-경상북도 구미시')), findsNothing); // 목록 닫힘
    });
  });

  group('추천 지역 맞춤', () {
    test('지역 글자로 우리 지역·전국·다른 지역을 나눈다', () {
      expect(labelRegionFit('서울', '서울특별시'), RegionFit.mine);
      expect(labelRegionFit('경북', '경상북도'), RegionFit.mine);
      expect(labelRegionFit('경기 · 인천', '경상북도'), RegionFit.other);
      expect(labelRegionFit('전국', '경상북도'), RegionFit.nationwide);
      expect(labelRegionFit('지역 정보 없음', '경상북도'), RegionFit.unknown);
      expect(labelRegionFit('서울', null), RegionFit.unknown); // 내 지역을 안 정함
    });

    test('규칙 추천·AI 후보의 공고는 우리 지역이 먼저, 다른 지역은 맨 뒤', () {
      final state = AppState()..loginAs(UserRole.youth); // 샘플 사용자: 서울특별시 마포구
      final jobs = allHomeCandidates(state).where((c) => c.step == 4).toList();
      expect(jobs, isNotEmpty);
      final places = [for (final j in jobs) j.place];
      final firstOther = places.indexWhere((p) => p!.startsWith('다른 지역'));
      if (firstOther >= 0) {
        expect(places.skip(firstOther).every((p) => p!.startsWith('다른 지역')), isTrue);
      }
      expect(places.first, '우리 지역');
    });

    test('다른 지역 정책(STEP 3)은 후보에서 빠진다', () {
      final state = AppState()..loginAs(UserRole.youth);
      for (final c in allHomeCandidates(state).where((c) => c.step == 3)) {
        expect(c.place!.startsWith('다른 지역'), isFalse, reason: c.title);
      }
    });

    test('AI 에게는 종류별로 잘라서 최대 36개만 넘긴다', () {
      final state = AppState()..loginAs(UserRole.youth);
      final ai = aiHomeCandidates(state);
      expect(ai.length, lessThanOrEqualTo(36));
      expect(ai.length, lessThanOrEqualTo(allHomeCandidates(state).length));
      expect(ai.where((c) => c.step == 3).length, lessThanOrEqualTo(8));
      expect(ai.where((c) => c.step == 4).length, lessThanOrEqualTo(8));
    });

    test('AI 프롬프트에 사는 지역과 후보 지역이 들어간다', () {
      final state = AppState()..loginAs(UserRole.youth);
      final input = RecommendInput(
        readiness: state.readiness,
        diagnosis: state.effectiveDiagnosis,
        candidates: aiHomeCandidates(state),
        region: state.user.address,
      );
      final prompt = BazeRecommendJudge.userPrompt(input);
      expect(prompt, contains('사는 지역: ${state.user.address}'));
      expect(prompt, contains('[지역] 우리 지역'));
    });

    test('AI 가 고른 추천도 지역 표시를 그대로 갖고 있다', () {
      final state = AppState()..loginAs(UserRole.youth);
      final job = allHomeCandidates(state).firstWhere((c) => c.step == 4);
      final picked = BazeRecommendJudge.parse({
        'picks': [
          {'id': job.id, 'reason': '가까워요'},
        ],
      }, [job]);
      expect(picked.single.place, job.place);
    });

    test('지역만 바꾸면 준비도는 다시 안 부른다', () async {
      final judge = _CountingJudge();
      final state = AppState()
        ..readinessJudge = judge
        ..loginAs(UserRole.youth);
      await state.refreshReadiness();
      expect(judge.calls, 1);
      state.updateUser((u) => u.copyWith(address: '경상북도 구미시'));
      expect(state.readinessNeedsUpdate, isFalse);
      await state.refreshReadiness();
      expect(judge.calls, 1);
    });
  });
}

class _CountingJudge implements ReadinessJudge {
  int calls = 0;
  @override
  Future<ReadinessResult> judge(ReadinessInput input) async {
    calls++;
    return input.ruleResult();
  }
}
