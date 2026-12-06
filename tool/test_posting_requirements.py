"""crawl_postings.py · posting_requirements.py · upload_to_firestore.py 테스트 (네트워크 X, Firebase X)

실행 (저장소 루트에서):
    python tool/test_posting_requirements.py
"""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from datetime import date  # noqa: E402

from crawl_postings import (  # noqa: E402
    FEED_KEYWORDS,
    FEED_SEARCH,
    SEARCH,
    corp_matches,
    crawl_feed,
    is_entry_level,
    deadline_from,
    field_of,
    job_matches,
    parse_search,
    posting_fields,
    strip_tags,
)
from upload_to_firestore import build_docs, criteria_key, expired, feed_docs, feed_to_write  # noqa: E402
from posting_requirements import (  # noqa: E402
    experiences_from_text,
    aggregate,
    edu_from_condition,
    edu_from_text,
    english_from_text,
    extract,
    gpa_from_text,
)

# 사람인 검색 결과와 같은 구조로 만든 가짜 HTML (2026-11 구조 기준)
SEARCH_HTML = """
<div class="item_recruit" value="111" data-data_layer="x">
  <div class="area_job">
    <h2 class="job_tit"><a title="2026 하반기 신입 백엔드 개발자" href="/zf_user/jobs/relay/view?rec_idx=111"><span>2026 하반기 신입 백엔드 개발자</span></a></h2>
    <div class="job_condition">
      <span><a href="#">경기</a> <a href="#">성남시 분당구</a></span>
      <span>신입</span> <span>대졸↑</span> <span>정규직</span>
    </div>
    <div class="job_sector"><b><a href="#">백엔드/서버개발</a></b>, <a href="#">Java</a> <span class="job_day">등록일 26/11/01</span></div>
    <div class="job_date"><span class="date">~ 12/15(화)</span></div>
  </div>
  <div class="area_corp"><strong class="corp_name"><a href="#"> <b>네이버</b>(주) </a></strong></div>
</div>
<div class="item_recruit" value="222">
  <div class="area_job">
    <h2 class="job_tit"><a title="[다른회사] 서버 개발" href="#"><span>x</span></a></h2>
    <div class="job_condition"><span>서울</span><span>경력무관</span><span>초대졸↑</span><span>정규직</span></div>
    <div class="job_sector"><a href="#">웹개발</a></div>
  </div>
  <div class="area_corp"><strong class="corp_name"><a href="#">엔에이치엔(주)</a></strong></div>
</div>
"""


class ParseSearchTest(unittest.TestCase):
    def test_items(self):
        items = parse_search(SEARCH_HTML)
        self.assertEqual([i["id"] for i in items], ["111", "222"])
        a = items[0]
        self.assertEqual(a["title"], "2026 하반기 신입 백엔드 개발자")
        self.assertEqual(a["corp"], "네이버 (주)")
        self.assertEqual(a["conditions"], ["경기 성남시 분당구", "신입", "대졸↑", "정규직"])
        self.assertEqual(a["sectors"], ["백엔드/서버개발", "Java"])
        self.assertEqual(a["dateText"], "~ 12/15(화)")
        self.assertEqual(items[1]["dateText"], "")

    def test_corp_filter(self):
        self.assertTrue(corp_matches("네이버 (주)", "네이버"))
        self.assertTrue(corp_matches("㈜카카오", "카카오"))
        self.assertFalse(corp_matches("엔에이치엔(주)", "네이버"))

    def test_job_filter(self):
        a = parse_search(SEARCH_HTML)[0]
        self.assertTrue(job_matches(a, "백엔드"))
        self.assertTrue(job_matches(a, "java"))
        self.assertFalse(job_matches(a, "디자인"))
        self.assertFalse(job_matches(a, ""))

    def test_strip_tags(self):
        self.assertEqual(strip_tags("<p>자격요건</p><ul><li>학점 3.0 이상</li></ul><script>x()</script>"), "자격요건\n학점 3.0 이상")


class ExtractTest(unittest.TestCase):
    def test_edu_condition(self):
        self.assertEqual(edu_from_condition("대졸↑"), "univ")
        self.assertEqual(edu_from_condition("초대졸↑"), "college")
        self.assertEqual(edu_from_condition("고졸↑"), "high")
        self.assertEqual(edu_from_condition("학력무관"), "none")
        self.assertIsNone(edu_from_condition("정규직"))
        self.assertIsNone(edu_from_condition("경기 성남시"))

    def test_edu_text(self):
        self.assertEqual(edu_from_text("• 4년제 대학 졸업(예정)자 이상"), "univ")
        self.assertEqual(edu_from_text("• 전문대학 졸업 이상"), "college")
        self.assertEqual(edu_from_text("• 석사 학위 이상 우대"), None)  # 우대는 필수가 아님

    def test_gpa(self):
        self.assertEqual(gpa_from_text("• 학점 3.0 이상"), 3.0)
        self.assertEqual(gpa_from_text("• 평점 3.2/4.3 이상"), 3.35)
        self.assertEqual(gpa_from_text("• GPA 3.0 이상 (4.0 만점)"), 3.38)
        self.assertIsNone(gpa_from_text("• 학점 3.5 이상 우대"))

    def test_english_required_beats_preferred(self):
        text = "• 최종 학점 3.0 이상 / 오픽 IM1 이상 또는 이에 준하는 성적(토익 700점, 토익스피킹 IM1)\n• TOEIC 900점 이상 우대"
        e = english_from_text(text)
        self.assertEqual(e["required"], True)
        self.assertEqual(e["toeic"], 650)  # OPIc IM1 ≈ 650 (같은 줄에서는 먼저 나온 시험)

    def test_english_preferred_only(self):
        e = english_from_text("• 토익 800점 이상 우대")
        self.assertEqual(e, {"exam": "TOEIC", "score": "800", "toeic": 800, "required": False})

    def test_toeic_speaking(self):
        self.assertEqual(english_from_text("• 토익스피킹 Lv.6 이상")["toeic"], 700)
        self.assertEqual(english_from_text("• TOEIC Speaking 130점 이상")["toeic"], 700)
        self.assertEqual(english_from_text("• 토익스피킹 IH 이상")["toeic"], 850)

    def test_extract(self):
        text = (
            "자격요건\n• 4년제 대학 졸업(예정)자\n• Java, Spring 기반 개발 경험\n• 동료와 협업하며 문제를 해결한 경험\n"
            "우대사항\n• 정보처리기사 소지자 우대\n• 깃허브 포트폴리오 제출 시 우대\n" + "본문 " * 60
        )
        e = extract(["경기", "신입", "대졸↑", "정규직"], ["백엔드/서버개발"], text)
        self.assertEqual(e["education"], "univ")
        self.assertEqual(e["career"], "신입")
        self.assertIsNone(e["minGpa"])
        self.assertIsNone(e["english"])
        self.assertIn("정보처리기사", e["certificates"])
        self.assertTrue({"Java", "Spring", "백엔드/서버개발"} <= set(e["skills"]))
        self.assertTrue(e["portfolio"])
        self.assertTrue(e["teamwork"])
        self.assertTrue(e["detailText"])

    def test_image_only_posting(self):
        e = extract(["서울", "경력무관", "고졸↑", "정규직"], ["전자"], "")
        self.assertEqual(e["education"], "high")
        self.assertFalse(e["detailText"])
        self.assertFalse(e["portfolio"])


class AggregateTest(unittest.TestCase):
    def _p(self, **kw):
        base = {"education": "univ", "career": "신입", "minGpa": None, "english": None, "certificates": [],
                "skills": [], "portfolio": False, "teamwork": False, "detailText": True, "preferredLines": 0}
        base.update(kw)
        return {"extracted": base}

    def test_aggregate(self):
        ps = [
            self._p(minGpa=3.0, english={"exam": "TOEIC", "score": "700", "toeic": 700, "required": True},
                    skills=["Java", "Spring"], portfolio=True, teamwork=True),
            self._p(minGpa=3.4, english={"exam": "OPIc", "score": "IM2", "toeic": 700, "required": True},
                    skills=["Java"], teamwork=True),
            self._p(education="college", skills=["Python"]),
        ]
        a = aggregate(ps)
        self.assertEqual(a["postingCount"], 3)
        self.assertEqual(a["education"], "univ")
        self.assertEqual(a["minGpa"], 3.2)
        self.assertEqual(a["minEnglish"], 700)
        self.assertEqual(a["portfolioRate"], 0.33)
        self.assertEqual(a["teamworkRate"], 0.67)
        self.assertEqual(a["skills"], ["Java"])

    def test_rarely_mentioned_is_dropped(self):
        ps = [self._p(minGpa=3.5)] + [self._p() for _ in range(5)]
        self.assertIsNone(aggregate(ps)["minGpa"])  # 6건 중 1건만 적음 → 기준으로 안 씀

    def test_empty(self):
        self.assertIsNone(aggregate([]))


class PostingListTest(unittest.TestCase):
    def test_deadline(self):
        today = date(2026, 11, 30)
        self.assertEqual(deadline_from("~ 12/15(화)", today), "2026-12-15")
        self.assertEqual(deadline_from("~ 01/05(월)", today), "2027-01-05")  # 해를 넘긴 마감
        self.assertEqual(deadline_from("~ 11/20(금)", today), "2026-11-20")  # 막 지난 마감은 올해
        self.assertIsNone(deadline_from("상시채용", today))
        self.assertIsNone(deadline_from("채용시", today))

    def test_posting_fields(self):
        self.assertEqual(
            posting_fields(["경기 성남시 분당구", "신입", "대졸↑", "정규직"]),
            {"region": "경기", "career": "신입", "employment": "정규직"},
        )
        self.assertEqual(posting_fields(["서울", "경력 3년↑", "학력무관", "계약직"])["career"], "경력 3년↑")

    def test_field_of(self):
        self.assertEqual(field_of("디자인·영상"), "디자인·영상")
        self.assertEqual(field_of(None, "dev"), "IT·데이터")
        self.assertEqual(field_of(None, None, "백엔드"), "IT·데이터")
        self.assertEqual(field_of(None, None, "회계 사무"), "사무·행정")
        self.assertEqual(field_of(None, None, "요리"), "기타")


class ExperienceTest(unittest.TestCase):
    """관련 경험 (자격요건·우대사항의 '경험' 구절)"""

    TEXT = """[자격요건]
- Python 을 활용한 데이터 분석 경험이 있으신 분
- 경력 3년 이상
[우대사항]
• SQL, Excel 등 데이터 도구를 다뤄 본 경험
• 데이터 분석 공모전 수상 경험자 우대
• 관련 직무 인턴 경험 우대, 고객 응대 경험
"""

    def test_phrases_and_types(self):
        phrases, types = experiences_from_text(self.TEXT)
        self.assertEqual(phrases[0], "Python 을 활용한 데이터 분석 경험")  # 필수가 앞
        self.assertIn("SQL, Excel 등 데이터 도구를 다뤄 본 경험", phrases)
        self.assertIn("관련 직무 인턴 경험", phrases)
        self.assertIn("고객 응대 경험", phrases)
        self.assertFalse(any("3년" in p for p in phrases))  # 연차 조건은 빼요
        self.assertEqual(set(types), {"인턴", "공모전·수상", "고객 응대"})
        self.assertTrue(all(len(p) <= 40 for p in phrases))

    def test_aggregate_rates(self):
        a = extract(["서울", "신입"], [], self.TEXT)
        b = extract(["서울", "신입"], [], "• 인턴 경험 우대 • 프로젝트 경험이 있으신 분")
        c = aggregate([{"extracted": a}, {"extracted": b}])
        self.assertEqual(c["experienceRates"]["인턴"], 1.0)
        self.assertEqual(c["experienceRates"]["프로젝트"], 0.5)
        self.assertIn("프로젝트 경험", c["experiences"])
        self.assertLessEqual(len(c["experiences"]), 8)

    def test_old_extracted_without_experience(self):
        # 예전에 뽑아 둔 결과(경험 필드 없음)도 합칠 수 있어요
        old = extract(["서울"], [], "")
        old.pop("experiences"); old.pop("experienceTypes")
        c = aggregate([{"extracted": old}])
        self.assertEqual(c["experienceRates"], {})
        self.assertEqual(c["experiences"], [])


class FeedTest(unittest.TestCase):
    """STEP 4 피드 (관심 분야별 신입 공고)"""

    def test_feed_search_is_newest_first(self):
        # 피드만 등록일순, 관심기업 수집은 기본 정렬
        self.assertIn("recruitSort=reg_dt", FEED_SEARCH)
        self.assertNotIn("recruitSort", SEARCH)

    def test_keywords_cover_app_interests(self):
        # lib/data/diagnosis_data.dart kInterestFields 와 같은 16개
        self.assertEqual(len(FEED_KEYWORDS), 16)
        self.assertIn("IT/개발/데이터", FEED_KEYWORDS)

    def test_entry_level(self):
        self.assertTrue(is_entry_level("신입"))
        self.assertTrue(is_entry_level("신입·경력"))
        self.assertTrue(is_entry_level("경력무관"))
        self.assertTrue(is_entry_level(None))
        self.assertFalse(is_entry_level("경력 3년↑"))

    def test_crawl_feed_offline(self):
        senior = SEARCH_HTML.replace('value="111"', 'value="333"').replace("<span>신입</span>", "<span>경력 3년↑</span>")
        feed = crawl_feed(
            interests=["IT/개발/데이터", "디자인"],
            per_field=4,
            pages_html={"IT/개발/데이터": SEARCH_HTML, "디자인": SEARCH_HTML + senior},
            log=lambda *_: None,
        )
        it, design = feed["feeds"]
        self.assertEqual([p["id"] for p in it["postings"]], ["111", "222"])  # 신입 · 경력무관
        self.assertEqual(it["field"], "IT·데이터")
        self.assertEqual(design["postings"], [], msg="이미 다른 분야에서 받은 공고는 빼고, 경력 공고도 뺌")

        docs = feed_docs(feed)
        self.assertEqual([pid for pid, _ in docs], ["saramin_111", "saramin_222"])
        doc = docs[0][1]
        self.assertTrue(doc["feed"])
        self.assertEqual(doc["interest"], "IT/개발/데이터")
        self.assertEqual(doc["company"], doc["corp"])  # 피드는 공고의 회사 이름 그대로
        self.assertNotIn("criteriaKey", doc)

    def test_feed_does_not_touch_company_postings(self):
        docs = [("saramin_1", {}), ("saramin_2", {}), ("saramin_3", {})]
        existing = {"saramin_1": False, "saramin_2": True}  # 1 = 관심기업 수집 공고, 2 = 예전 피드
        self.assertEqual([pid for pid, _ in feed_to_write(docs, existing)], ["saramin_2", "saramin_3"])

    def test_feed_expires_after_few_days(self):
        today = date(2026, 12, 2)
        self.assertFalse(expired({"feed": True, "deadline": "2026-12-31", "fetchedAt": "2026-11-30"}, today))
        self.assertTrue(expired({"feed": True, "deadline": "2026-12-31", "fetchedAt": "2026-11-20"}, today))


class UploadDocsTest(unittest.TestCase):
    def test_key(self):
        # 앱(lib/models/posting_criteria.dart criteriaKey)과 같은 규칙
        self.assertEqual(criteria_key("네이버(주)", "백엔드 개발"), "네이버__백엔드개발")
        self.assertEqual(criteria_key("㈜ 카카오", ""), "카카오__")
        self.assertEqual(criteria_key("Toss", "UI/UX"), "toss__uiux")

    def test_build_docs(self):
        result = {
            "source": "saramin", "company": "네이버", "job": "백엔드", "field": "IT·데이터", "fetchedAt": "2026-11-30",
            "criteria": {"postingCount": 2, "detailCount": 1, "education": "univ", "minGpa": None, "minEnglish": 700,
                         "englishPreferred": False, "portfolioRate": 0.5, "teamworkRate": 1.0,
                         "skills": ["Java"], "certificates": [], "careers": ["신입"]},
            "postings": [{
                "id": "111", "url": "https://x/111", "corp": "네이버(주)", "title": "백엔드 신입",
                "conditions": ["경기", "신입", "대졸↑", "정규직"], "sectors": ["Java"], "deadline": "2026-12-15",
                "region": "경기", "career": "신입", "employment": "정규직",
                "extracted": {"education": "univ", "minGpa": None, "english": None, "certificates": [],
                              "skills": ["Java"], "portfolio": True, "teamwork": False},
            }],
        }
        key, criteria, postings = build_docs(result)
        self.assertEqual(key, "네이버__백엔드")
        self.assertEqual(criteria["source"], "사람인")
        self.assertEqual(criteria["postingIds"], ["saramin_111"])
        self.assertEqual(criteria["minEnglish"], 700)
        pid, doc = postings[0]
        self.assertEqual(pid, "saramin_111")
        self.assertEqual(doc["education"], "대졸 이상")
        self.assertEqual(doc["criteriaKey"], key)
        self.assertTrue(doc["requirements"]["portfolio"])
        self.assertNotIn("conditions", doc)  # 원문 그대로는 올리지 않음

    def test_expired(self):
        today = date(2026, 11, 30)
        self.assertTrue(expired({"deadline": "2026-11-29"}, today))
        self.assertFalse(expired({"deadline": "2026-11-30"}, today))
        self.assertFalse(expired({"deadline": None, "fetchedAt": "2026-11-01"}, today))
        self.assertTrue(expired({"deadline": None, "fetchedAt": "2026-10-01"}, today))


if __name__ == "__main__":
    unittest.main()
