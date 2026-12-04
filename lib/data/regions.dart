// 지역 목록 — 회원가입·내 정보 수정에서 주소 대신 시·도 → 시·군·구를 고릅니다.
// 저장은 '서울특별시 강남구' 처럼 시·도 이름으로 시작해서, 프로그램 상세의 '내 지역 맞음' 비교(regionMatches)가 그대로 돼요.
// 구가 있는 큰 시(수원시·청주시 등)는 시까지만 고릅니다.
// 2026-07 인천 행정구역 개편(제물포구·영종구·검단구) 반영.

const kRegions = <String, List<String>>{
  '서울특별시': [
    '강남구', '강동구', '강북구', '강서구', '관악구', '광진구', '구로구', '금천구', '노원구',
    '도봉구', '동대문구', '동작구', '마포구', '서대문구', '서초구', '성동구', '성북구', '송파구',
    '양천구', '영등포구', '용산구', '은평구', '종로구', '중구', '중랑구',
  ],
  '부산광역시': [
    '강서구', '금정구', '기장군', '남구', '동구', '동래구', '부산진구', '북구', '사상구',
    '사하구', '서구', '수영구', '연제구', '영도구', '중구', '해운대구',
  ],
  '대구광역시': ['군위군', '남구', '달서구', '달성군', '동구', '북구', '서구', '수성구', '중구'],
  '인천광역시': [
    '검단구', '계양구', '남동구', '미추홀구', '부평구', '서구', '연수구', '영종구', '제물포구',
    '강화군', '옹진군',
  ],
  '광주광역시': ['광산구', '남구', '동구', '북구', '서구'],
  '대전광역시': ['대덕구', '동구', '서구', '유성구', '중구'],
  '울산광역시': ['남구', '동구', '북구', '울주군', '중구'],
  '세종특별자치시': ['세종시'],
  '경기도': [
    '가평군', '고양시', '과천시', '광명시', '광주시', '구리시', '군포시', '김포시', '남양주시',
    '동두천시', '부천시', '성남시', '수원시', '시흥시', '안산시', '안성시', '안양시', '양주시',
    '양평군', '여주시', '연천군', '오산시', '용인시', '의왕시', '의정부시', '이천시', '파주시',
    '평택시', '포천시', '하남시', '화성시',
  ],
  '강원특별자치도': [
    '강릉시', '고성군', '동해시', '삼척시', '속초시', '양구군', '양양군', '영월군', '원주시',
    '인제군', '정선군', '철원군', '춘천시', '태백시', '평창군', '홍천군', '화천군', '횡성군',
  ],
  '충청북도': ['괴산군', '단양군', '보은군', '영동군', '옥천군', '음성군', '제천시', '증평군', '진천군', '청주시', '충주시'],
  '충청남도': [
    '계룡시', '공주시', '금산군', '논산시', '당진시', '보령시', '부여군', '서산시', '서천군',
    '아산시', '예산군', '천안시', '청양군', '태안군', '홍성군',
  ],
  '전북특별자치도': [
    '고창군', '군산시', '김제시', '남원시', '무주군', '부안군', '순창군', '완주군', '익산시',
    '임실군', '장수군', '전주시', '정읍시', '진안군',
  ],
  '전라남도': [
    '강진군', '고흥군', '곡성군', '광양시', '구례군', '나주시', '담양군', '목포시', '무안군',
    '보성군', '순천시', '신안군', '여수시', '영광군', '영암군', '완도군', '장성군', '장흥군',
    '진도군', '함평군', '해남군', '화순군',
  ],
  '경상북도': [
    '경산시', '경주시', '고령군', '구미시', '김천시', '문경시', '봉화군', '상주시', '성주군',
    '안동시', '영덕군', '영양군', '영주시', '영천시', '예천군', '울릉군', '울진군', '의성군',
    '청도군', '청송군', '칠곡군', '포항시',
  ],
  '경상남도': [
    '거제시', '거창군', '고성군', '김해시', '남해군', '밀양시', '사천시', '산청군', '양산시',
    '의령군', '진주시', '창녕군', '창원시', '통영시', '하동군', '함안군', '함양군', '합천군',
  ],
  '제주특별자치도': ['서귀포시', '제주시'],
};

/// '서울특별시 강남구' → ('서울특별시', '강남구'). 목록에 없는 예전 주소면 (null, null)
(String?, String?) splitRegion(String address) {
  final parts = address.trim().split(RegExp(r'\s+'));
  if (parts.isEmpty || !kRegions.containsKey(parts.first)) return (null, null);
  final sido = parts.first;
  final sigungu = parts.length > 1 && kRegions[sido]!.contains(parts[1]) ? parts[1] : null;
  return (sido, sigungu);
}

/// 시·도 짧은 이름 (검색·추천 비교용). '경북 구미' 처럼 쳐도 찾을 수 있게
const kSidoShort = {
  '서울특별시': '서울',
  '부산광역시': '부산',
  '대구광역시': '대구',
  '인천광역시': '인천',
  '광주광역시': '광주',
  '대전광역시': '대전',
  '울산광역시': '울산',
  '세종특별자치시': '세종',
  '경기도': '경기',
  '강원특별자치도': '강원',
  '충청북도': '충북',
  '충청남도': '충남',
  '전북특별자치도': '전북',
  '전라남도': '전남',
  '경상북도': '경북',
  '경상남도': '경남',
  '제주특별자치도': '제주',
};

/// 목록에 있는 지역인지 ('경상북도' 처럼 시·도만 있어도 됨)
bool isKnownRegion(String address) {
  final parts = address.trim().split(RegExp(r'\s+'));
  final (sido, sigungu) = splitRegion(address);
  if (sido == null) return false;
  return parts.length == 1 || (parts.length == 2 && sigungu != null);
}

/// '구미시' → '구미', '강남구' → '강남' (두 글자 이름 '중구' 등은 그대로)
String _regionStem(String name) =>
    name.length > 2 && (name.endsWith('시') || name.endsWith('군') || name.endsWith('구'))
        ? name.substring(0, name.length - 1)
        : name;

/// 지역 검색 → '시·도 시·군·구' 목록 (잘 맞는 것 먼저)
///   '구미' → 경상북도 구미시 / '경북 안동' → 경상북도 안동시 / '경북' → 경상북도, 경상북도 경산시 …
///   '광주' → 광주광역시, 경기도 광주시, 광주광역시 광산구 … / '경북구미' 처럼 붙여 써도 찾아요
List<String> searchRegions(String query) {
  final tokens = query.trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
  if (tokens.isEmpty) return const [];
  final compact = tokens.join();
  final hits = <({int score, int order, String name})>[];
  var order = 0;
  kRegions.forEach((sido, list) {
    final short = kSidoShort[sido] ?? sido;
    bool sidoHit(String t) => sido.startsWith(t) || short.startsWith(t);
    if (tokens.every(sidoHit)) hits.add((score: 0, order: order++, name: sido));
    for (final g in list) {
      var score = 0;
      var usedSigungu = false;
      var ok = true;
      for (final t in tokens) {
        final s = (g == t || _regionStem(g) == t)
            ? 0
            : g.startsWith(t)
                ? 1
                : g.contains(t)
                    ? 2
                    : null;
        if (s != null) {
          score += s;
          usedSigungu = true;
        } else if (!sidoHit(t)) {
          ok = false;
          break;
        }
      }
      if (ok) {
        // 시·도 이름만 쳤으면 시·도 전체(위)보다 뒤에
        hits.add((score: score + (usedSigungu ? 0 : 1), order: order++, name: '$sido $g'));
      } else if ('$short$g'.contains(compact) || '$sido$g'.contains(compact)) {
        hits.add((score: 3, order: order++, name: '$sido $g'));
      }
    }
  });
  hits.sort((a, b) => a.score != b.score ? a.score - b.score : a.order - b.order);
  return [for (final h in hits) h.name];
}

/// 주소의 시·도 ('경상북도 구미시' → '경상북도'). 목록에 없으면 null
String? sidoOf(String address) => splitRegion(address).$1;
