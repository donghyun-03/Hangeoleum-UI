"""관심기업 채용 공고 수집 (크롤링 버전) → 기업·직무별 지원 기준 + STEP 4 공고 목록 JSON

⚠ 꼭 읽기
  - 채용 공고 사이트를 허락 없이 반복·체계적으로 긁어서 서비스에 쓰면 데이터베이스권 침해·부정경쟁행위가
    될 수 있다 (잡코리아 v. 사람인, 서울고법 2016나2019365 등). 이 스크립트는 수업 시연용으로
    "직접 실행해서, 적은 양만, 천천히" 가져오도록 만들었다.
  - robots.txt 에서 막힌 경로면 바로 멈춘다. 요청 사이에 기본 3초를 쉰다. 한 번에 최대 2페이지·상세 10건.
  - 공고 본문은 저장하지 않고, 학력·학점·어학·자격증·기술 키워드 같은 '사실 정보'만 남긴다.
  - 결과 JSON 은 앱 저장소(깃)에 올리지 말고 hangeoreum_data/postings/ 처럼 바깥 폴더에 둔다.
  - 실제 서비스에서는 공식 API(고용24 OPEN-API 채용정보 등)로 바꿔야 한다.

STEP 4 공고 피드 (관심 분야별 신입 공고, tool/daily_sync.py 의 feed 작업이 하루 한 번 부름)
    crawl_feed() : 앱의 관심 분야 16개(lib/data/diagnosis_data.dart kInterestFields)마다 검색어 하나로
                   1페이지만 보고, 신입·경력무관 공고를 분야당 최대 4건, 상세는 분야당 1건만 본다.
                   (검색 16번 + 상세 16번 ≈ 요청 32번, 3초 간격이면 2분 정도)

실행 (저장소 루트에서)
    python tool/crawl_postings.py --company 네이버 --job 백엔드 --field IT·데이터 --out ../hangeoreum_data/postings
    python tool/upload_to_firestore.py --key <서비스계정키.json> ../hangeoreum_data/postings/네이버_백엔드.json
      → Firestore JobPostings(STEP 4 공고) · CompanyCriteria(관심기업 기준)에 올라가고, 앱이 바로 읽어요.

    --field : 앱의 관심 분야 묶음 (IT·데이터 / 디자인·영상 / 사무·행정 / 기타). 안 주면 직무 이름으로 추측
    --group : (예전 옵션) dev·data → IT·데이터, design → 디자인·영상, office·marketing → 사무·행정
    --pages : 검색 결과 페이지 수 (1~2, 기본 1)
    --details : 본문까지 볼 공고 수 (0~10, 기본 5)
    --delay : 요청 사이 쉬는 시간(초, 최소 2, 기본 3)
    --from-html : 저장해 둔 검색 결과 HTML 로 오프라인 실행 (네트워크 X, 테스트용)

표준 라이브러리만 사용.
"""
import argparse
import html
import json
import re
import sys
import time
import urllib.parse
import urllib.request
import urllib.robotparser
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from posting_requirements import aggregate, extract  # noqa: E402

BASE = "https://www.saramin.co.kr"
SEARCH = BASE + "/zf_user/search/recruit?searchword={q}&recruitPage={page}&recruitPageCount=40"
# STEP 4 피드는 등록일순(최신순)으로 받아요. 기본(관련도)으로 받으면 날마다 같은 공고만 나와서 새 공고가 거의 안 들어와요.
# (관심기업 공고 기준 수집은 회사 이름이 잘 맞는 게 중요해서 기본 정렬 그대로)
FEED_SEARCH = SEARCH + "&recruitSort=reg_dt"
DETAIL = BASE + "/zf_user/jobs/relay/view-detail?rec_idx={id}&rec_seq=0&t_category=relay_view&t_content=view_detail"
VIEW = BASE + "/zf_user/jobs/relay/view?rec_idx={id}"
USER_AGENT = "HangeoleumStudentBot/0.1 (KIT open-source class project; non-commercial; low-rate)"
GROUPS = ["dev", "data", "design", "office", "marketing"]
FIELDS = ["IT·데이터", "디자인·영상", "사무·행정", "기타"]
_GROUP_FIELD = {"dev": "IT·데이터", "data": "IT·데이터", "design": "디자인·영상", "office": "사무·행정", "marketing": "사무·행정"}

# 직무 이름으로 분야 추측 (lib/data/job_catalog.dart 와 같은 분야 이름)
_FIELD_WORDS = {
    "IT·데이터": ["개발", "백엔드", "프론트", "서버", "데이터", "AI", "인공지능", "보안", "클라우드", "QA", "앱", "웹", "IT", "엔지니어"],
    "디자인·영상": ["디자인", "디자이너", "영상", "편집", "UI", "UX", "모션", "일러스트", "3D", "사진"],
    "사무·행정": ["사무", "경영", "총무", "회계", "재무", "인사", "HR", "행정", "상담", "CS", "영업", "물류", "마케팅", "비서"],
}


def guess_field(job, sectors=()):
    hay = (job or "") + " " + " ".join(sectors)
    for field, words in _FIELD_WORDS.items():
        if any(w.lower() in hay.lower() for w in words):
            return field
    return "기타"


def field_of(field=None, group=None, job="", sectors=()):
    if field in FIELDS:
        return field
    if group in _GROUP_FIELD:
        return _GROUP_FIELD[group]
    return guess_field(job, sectors)


# ───────────────────────── 마감일 (목록의 "~ 12/15(월)" · "상시채용" · "채용시")

def deadline_from(text, today=None):
    """목록에 적힌 마감 → 'YYYY-MM-DD'. 상시·채용시 마감·모르면 None.

    연도가 없으므로 오늘 기준으로 정한다. (이미 60일 넘게 지난 날짜면 내년으로 봄)
    """
    today = today or date.today()
    m = re.search(r"(\d{1,2})/(\d{1,2})", text or "")
    if not m:
        return None
    month, day = int(m.group(1)), int(m.group(2))
    try:
        d = date(today.year, month, day)
    except ValueError:
        return None
    if (today - d).days > 60:
        d = date(today.year + 1, month, day)
    return d.isoformat()


_EDU_LABEL = {"none": "학력무관", "high": "고졸 이상", "college": "초대졸 이상", "univ": "대졸 이상", "graduate": "석사 이상"}
_EMPLOYMENTS = ["정규직", "계약직", "인턴", "파견직", "프리랜서", "아르바이트", "위촉직"]


def posting_fields(conditions):
    """목록 조건 4개(지역·경력·학력·고용형태) → 화면용 값. 순서가 바뀌어도 낱말로 찾음"""
    region = next((c for c in conditions if not any(k in c for k in ("경력", "신입", "학력", "졸", "↑", *_EMPLOYMENTS))), None)
    career = next((c for c in conditions if "경력" in c or "신입" in c), None)
    employment = next((c for c in conditions if any(k in c for k in _EMPLOYMENTS)), None)
    return {
        "region": (region or "").split(" ")[0] or None,  # '경기 성남시 분당구' → '경기'
        "career": career,
        "employment": employment,
    }


# ───────────────────────── HTML → 데이터

def strip_tags(fragment):
    """HTML 조각 → 글자 (줄바꿈 유지)"""
    s = re.sub(r"(?is)<(script|style|noscript)[^>]*>.*?</\1>", " ", fragment or "")
    s = re.sub(r"(?i)<br\s*/?>|</(p|li|div|tr|h\d|dd|dt|table)>", "\n", s)
    s = re.sub(r"(?s)<[^>]+>", " ", s)
    s = html.unescape(s).replace("\xa0", " ")
    lines = [re.sub(r"[ \t]+", " ", x).strip() for x in s.split("\n")]
    return "\n".join(x for x in lines if x)


def _first(pattern, text, group=1):
    m = re.search(pattern, text, re.S)
    return m.group(group) if m else None


def parse_search(page_html):
    """사람인 검색 결과 HTML → 공고 목록 [{id, title, corp, conditions, sectors}]

    구조 (2026-11 확인): div.item_recruit[value=rec_idx]
      h2.job_tit > a[title]            공고 제목
      strong.corp_name > a             회사 이름
      div.job_condition > span × 4     지역 · 경력 · 학력 · 고용형태
      div.job_sector > (b >) a …       직무 분야 태그 (span.job_day 는 등록일)
      div.job_date > span.date         마감 ("~ 12/15(월)" · "상시채용" · "채용시")
    """
    chunks = re.split(r'<div class="item_recruit"', page_html)[1:]
    items = []
    for c in chunks:
        rec_id = _first(r'^\s*value="(\d+)"', c)
        if not rec_id:
            continue
        title = _first(r'<h2 class="job_tit">.*?<a[^>]*\btitle="([^"]*)"', c)
        corp = _first(r'<strong class="corp_name">\s*<a[^>]*>(.*?)</a>', c)
        cond_block = _first(r'<div class="job_condition">(.*?)</div>', c) or ""
        conditions = [strip_tags(x).replace("\n", " ") for x in re.findall(r"<span[^>]*>(.*?)</span>", cond_block, re.S)]
        sector_block = _first(r'<div class="job_sector">(.*?)</div>', c) or ""
        sector_block = re.sub(r'(?s)<span class="job_day">.*?</span>', "", sector_block)
        sectors = [strip_tags(x) for x in re.findall(r"<a[^>]*>(.*?)</a>", sector_block, re.S)]
        date_text = strip_tags(_first(r'<div class="job_date">(.*?)</div>', c) or "")
        items.append({
            "id": rec_id,
            "title": html.unescape(title or "").strip(),
            "corp": strip_tags(corp or "").strip(),
            "conditions": [x for x in conditions if x],
            "sectors": [x for x in sectors if x],
            "dateText": date_text,
        })
    return items


_CORP_NOISE = re.compile(r"\(주\)|㈜|주식회사|\(유\)|\(재\)|\(사\)|유한회사|\s+")


def norm_corp(name):
    return _CORP_NOISE.sub("", name or "").lower()


def corp_matches(corp, company):
    """검색어에 다른 회사 공고도 섞여 나오므로 회사 이름으로 한 번 더 거른다"""
    a, b = norm_corp(corp), norm_corp(company)
    return bool(a and b) and (b in a or a in b)


def job_matches(item, job):
    """직무 검색어(띄어쓰기로 여러 개 가능)가 제목이나 직무 태그에 들어 있는지"""
    words = [w.lower() for w in (job or "").split() if w]
    hay = (item["title"] + " " + " ".join(item["sectors"])).lower()
    return bool(words) and any(w in hay for w in words)


# ───────────────────────── 네트워크

class Fetcher:
    def __init__(self, delay):
        self.delay = max(2.0, delay)
        self.last = 0.0
        self.robots = urllib.robotparser.RobotFileParser(BASE + "/robots.txt")
        self.robots_loaded = False

    def allowed(self, url):
        if not self.robots_loaded:
            self.robots.read()
            self.robots_loaded = True
        return self.robots.can_fetch(USER_AGENT, url)

    def get(self, url):
        if not self.allowed(url):
            raise SystemExit(f"robots.txt 에서 막힌 주소라 멈춥니다: {url}")
        wait = self.delay - (time.time() - self.last)
        if wait > 0:
            time.sleep(wait)
        req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept-Language": "ko"})
        try:
            with urllib.request.urlopen(req, timeout=20) as r:
                body = r.read().decode("utf-8", "replace")
        finally:
            self.last = time.time()
        return body


# ───────────────────────── STEP 4 공고 피드 (관심 분야별 신입 공고)

# 관심 분야(앱 kInterestFields) → 사람인 검색어
FEED_KEYWORDS = {
    "기획/전략/경영": "경영기획 신입",
    "인사/총무": "인사총무 신입",
    "재무/회계": "회계 신입",
    "마케팅/운영/홍보": "마케팅 신입",
    "전시/컨벤션": "전시 컨벤션 신입",
    "영업/고객상담": "영업 신입",
    "상품기획/MD": "상품기획 MD 신입",
    "구매/자재/재고": "구매 자재 신입",
    "무역사무/수출입": "무역사무 신입",
    "디자인": "디자이너 신입",
    "생산/제조": "생산관리 신입",
    "자동차/조선/기계": "기계설계 신입",
    "반도체/디스플레이": "반도체 신입",
    "연구개발/설계": "연구원 신입",
    "IT/개발/데이터": "개발자 신입",
    "금융권": "금융 신입",
}

# 관심 분야 → 앱 준비도 기준표 묶음 (lib/data/interest_groups.dart 와 같게)
FEED_FIELD = {
    "IT/개발/데이터": "IT·데이터",
    "디자인": "디자인·영상",
    "생산/제조": "기타",
    "자동차/조선/기계": "기타",
    "반도체/디스플레이": "기타",
    "연구개발/설계": "기타",
}


def is_entry_level(career):
    """신입·경력무관이거나 경력 표기가 없으면 True ('신입·경력', '경력무관' 포함)"""
    return not career or "신입" in career or "무관" in career


def feed_postings(items, interest, per_field=4, details=1, fetcher=None, seen=None):
    """검색 결과 → 신입 공고 최대 per_field 건 (앞에서 details 건만 상세 본문까지 봄)"""
    seen = set() if seen is None else seen
    out = []
    for it in items:
        if len(out) >= per_field:
            break
        fields = posting_fields(it["conditions"])
        if it["id"] in seen or not is_entry_level(fields["career"]) or not it["corp"]:
            continue
        seen.add(it["id"])
        text = ""
        if fetcher and len(out) < details:
            text = strip_tags(fetcher.get(DETAIL.format(id=it["id"])))
        out.append({
            "id": it["id"],
            "url": VIEW.format(id=it["id"]),
            "corp": it["corp"],
            "title": it["title"],
            "conditions": it["conditions"],
            "sectors": it["sectors"],
            "deadline": deadline_from(it.get("dateText", "")),
            **fields,
            "extracted": extract(it["conditions"], it["sectors"], text),
            "interest": interest,
        })
    return out


def crawl_feed(interests=None, per_field=4, details=1, delay=3.0, pages_html=None, log=print):
    """관심 분야별 신입 공고 → {"source", "fetchedAt", "feeds": [{interest, keyword, field, postings}]}

    pages_html: {관심 분야: 검색 결과 HTML} 을 주면 네트워크 없이 (테스트용)
    """
    per_field = min(max(per_field, 1), 8)
    details = min(max(details, 0), 3)
    fetcher = None if pages_html is not None else Fetcher(delay)
    seen = set()
    feeds = []
    for interest in interests or list(FEED_KEYWORDS):
        keyword = FEED_KEYWORDS.get(interest, interest)
        if pages_html is not None:
            items = parse_search(pages_html.get(interest, ""))
        else:
            try:
                items = parse_search(fetcher.get(FEED_SEARCH.format(q=urllib.parse.quote(keyword), page=1)))
            except SystemExit:
                raise  # robots.txt 에서 막히면 전체 중단
            except Exception as e:  # noqa: BLE001 — 한 분야가 실패해도 다음 분야는 계속
                log(f"  {interest}: 검색 실패 ({type(e).__name__})")
                continue
        postings = feed_postings(items, interest, per_field, details, fetcher, seen)
        log(f"  {interest} ({keyword}): 신입 공고 {len(postings)}건")
        feeds.append({"interest": interest, "keyword": keyword, "field": FEED_FIELD.get(interest, "사무·행정"),
                      "postings": postings})
    return {"source": "saramin", "fetchedAt": date.today().isoformat(), "feeds": feeds}


# ───────────────────────── 실행

def crawl(company, job, pages, details, delay, from_html=None):
    fetcher = None if from_html else Fetcher(delay)
    items = []
    if from_html:
        items = parse_search(Path(from_html).read_text(encoding="utf-8"))
    else:
        # '네이버 백엔드' 처럼 같이 검색하면 다른 회사 공고가 대부분이라, 회사 이름으로만 검색하고 직무는 아래에서 거른다
        q = urllib.parse.quote(company.strip())
        for page in range(1, pages + 1):
            got = parse_search(fetcher.get(SEARCH.format(q=q, page=page)))
            items += got
            if len(got) < 40:
                break

    seen, mine = set(), []
    for it in items:
        if it["id"] in seen or not corp_matches(it["corp"], company):
            continue
        seen.add(it["id"])
        mine.append(it)

    # 직무 검색어가 제목·직무 태그에 있는 공고만. 하나도 없으면 그 회사 공고 전체를 씀
    job_hit = [it for it in mine if job_matches(it, job)]
    if job and job_hit:
        mine = job_hit

    postings = []
    for i, it in enumerate(mine):
        text = ""
        if fetcher and i < details:
            text = strip_tags(fetcher.get(DETAIL.format(id=it["id"])))
        postings.append({
            "id": it["id"],
            "url": VIEW.format(id=it["id"]),
            "corp": it["corp"],
            "title": it["title"],
            "conditions": it["conditions"],
            "sectors": it["sectors"],
            "deadline": deadline_from(it.get("dateText", "")),
            **posting_fields(it["conditions"]),
            "extracted": extract(it["conditions"], it["sectors"], text),
        })
    return postings


def run(company, job="", field=None, group=None, pages=1, details=5, delay=3.0, from_html=None):
    """수집 → 결과 dict (못 찾으면 None). upload_to_firestore.py 의 요청 처리에서도 씀"""
    pages = min(max(pages, 1), 2)
    details = min(max(details, 0), 10)
    postings = crawl(company, job, pages, details, delay, from_html)
    agg = aggregate(postings)
    if not agg:
        return None
    sectors = [s for p in postings for s in p.get("sectors", [])]
    return {
        "source": "saramin",
        "company": company,
        "job": job,
        "field": field_of(field, group, job, sectors),
        "fetchedAt": date.today().isoformat(),
        "criteria": agg,
        "postings": postings,
    }


def main(argv=None):
    ap = argparse.ArgumentParser(description="관심기업 채용 공고 → 지원 기준 JSON (수업 시연용, 소량)")
    ap.add_argument("--company", required=True, help="관심기업 이름 (예: 네이버)")
    ap.add_argument("--job", default="", help="직무 검색어 (예: 백엔드). 공고 제목·직무 태그로 거름")
    ap.add_argument("--field", choices=FIELDS, help="앱의 관심 분야 묶음 (안 주면 직무 이름으로 추측)")
    ap.add_argument("--group", choices=GROUPS, help="(예전 옵션) 직무 묶음")
    ap.add_argument("--pages", type=int, default=1)
    ap.add_argument("--details", type=int, default=5)
    ap.add_argument("--delay", type=float, default=3.0)
    ap.add_argument("--out", default="../hangeoreum_data/postings", help="결과 JSON 폴더 (앱 저장소 밖 권장)")
    ap.add_argument("--from-html", help="저장한 검색 결과 HTML 로 오프라인 실행")
    a = ap.parse_args(argv)

    result = run(a.company, a.job, field=a.field, group=a.group, pages=a.pages, details=a.details,
                 delay=a.delay, from_html=a.from_html)
    if result is None:
        print(f"'{a.company}' 공고를 찾지 못했어요. 회사 이름이나 직무 검색어를 바꿔 보세요.")
        return 1
    agg = result["criteria"]
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    name = re.sub(r"[^\w가-힣]+", "_", f"{a.company}_{a.job or result['field']}").strip("_")
    path = out / f"{name}.json"
    path.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"공고 {agg['postingCount']}건 → {path}")
    print(json.dumps(agg, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
