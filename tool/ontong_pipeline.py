"""온통청년 청년정책 → 한걸음 STEP 3 정책 (하루 한 번 동기화용)

hangeoreum_data 폴더의 세 스크립트를 저장소 안에서 한 번에 돌릴 수 있게 함수로 옮겼다.
    fetch_ontong.py       → fetch_all()   API 수집 (인증키는 환경변수 ONTONG_API_KEY)
    convert_ontong_v3.py  → convert()     raw → 한걸음 '프로그램' v3 형식 (코드정의서는 tool/ontong_codes.json)
    tool/ontong_to_dart.py → select()     STEP 3 · 마감 임박 · 새 소식 고르기 (같은 기준)
그리고 policy_docs() 로 Firestore YouthPolicies 문서를 만든다. 올리기는 upload_to_firestore.sync_policies().

네트워크를 쓰는 건 fetch_all() 하나뿐이다. 나머지는 순수 함수라 테스트에서 그대로 쓴다.
실제 실행은 tool/daily_sync.py 가 맡는다. (허락 전에는 실행되지 않게 막혀 있음)
표준 라이브러리만 사용.
"""
import hashlib
import json
import re
import time
import urllib.parse
import urllib.request
from datetime import date, datetime, timezone
from pathlib import Path

URL = "https://www.youthcenter.go.kr/go/ythip/getPlcy"
PAGE_SIZE = 100
CODES_PATH = Path(__file__).resolve().parent / "ontong_codes.json"

# ───────────────────────── 수집 (네트워크)


def fetch_all(key, delay=0.3, log=print):
    """온통청년 청년정책 전체 → raw 목록 (정책번호 중복 제거)"""
    if not key:
        raise SystemExit("ONTONG_API_KEY 가 없어요. (GitHub Secret 또는 환경변수)")

    def get_page(page):
        q = urllib.parse.urlencode({"apiKeyNm": key, "pageNum": page, "pageSize": PAGE_SIZE, "rtnType": "json"})
        for attempt in range(3):
            try:
                with urllib.request.urlopen(f"{URL}?{q}", timeout=60) as r:
                    return json.loads(r.read().decode("utf-8"))
            except Exception as e:  # noqa: BLE001 — 네트워크 오류는 3번까지
                log(f"  page {page} 실패 ({type(e).__name__}), 재시도 {attempt + 1}/3")
                time.sleep(2)
        raise SystemExit(f"온통청년 page {page} 를 받지 못했어요.")

    def unpack(body):
        res = body.get("result", body)
        items = res.get("youthPolicyList") or []
        pag = res.get("pagging") or res.get("paging") or {}
        total = pag.get("totCount") or res.get("totCount") or body.get("totCount")
        return items, int(total) if total else None

    first = get_page(1)
    if str(first.get("resultCode", "200")) not in ("200", "0"):
        raise SystemExit(f"온통청년 API 오류: {first.get('resultCode')} {first.get('resultMessage')}")
    items, total = unpack(first)
    policies = list(items)
    page = 1
    while items and (total is None or len(policies) < total):
        page += 1
        items, _ = unpack(get_page(page))
        policies.extend(items)
        time.sleep(delay)
    seen, unique = set(), []
    for p in policies:
        if p.get("plcyNo") not in seen:
            seen.add(p.get("plcyNo"))
            unique.append(p)
    log(f"온통청년 정책 {len(unique)}건 수집")
    return unique


# ───────────────────────── 변환 (convert_ontong_v3.py 와 같은 규칙)

LCLSF_MAP = {"복지문화": "금융･복지･문화", "교육": "교육･직업훈련", "참여권리": "참여･기반"}
MCLSF_MAP = {"문화활동": "문화활동 및 생활지원", "온라인교육": "온·오프라인교육"}


def load_codes(path=CODES_PATH):
    return json.loads(Path(path).read_text(encoding="utf-8"))["codes"]


def _s(v):
    v = str(v if v is not None else "").strip()
    return v or None


def _split(v):
    out = []
    for x in str(v or "").split(","):
        x = x.strip()
        if x and x not in out:
            out.append(x)
    return out


def _mapped(values, mapping):
    out = []
    for x in values:
        x = mapping.get(x, x)
        if x not in out:
            out.append(x)
    return out


def _to_int(v, keep_zero=False):
    try:
        n = int(str(v).strip())
    except (TypeError, ValueError):
        return None
    return n if (n > 0 or keep_zero) else None


def _yn(v):
    v = _s(v)
    return {"Y": True, "N": False}.get(v.upper()) if v else None


def _ymd(v):
    v = _s(v) or ""
    return f"{v[:4]}-{v[4:6]}-{v[6:8]}" if re.fullmatch(r"\d{8}", v) else None


def _periods(v):
    return [{"start": _ymd(a), "end": _ymd(b)} for a, b in re.findall(r"(\d{8})\s*~\s*(\d{8})", str(v or ""))]


def convert(raw_list, codes, today=None):
    """raw 정책 목록 → v3 프로그램 목록 (담당자 실명 2개 필드는 빼고)"""
    today_s = (today or date.today()).isoformat()

    def decode(v):
        v = _s(v)
        return codes.get(v, v) if v else None

    def decode_list(v):
        return [x for x in (codes.get(c, c) for c in _split(v)) if x != "제한없음"]

    def current(periods):
        for p in sorted(periods, key=lambda p: p["end"]):
            if p["end"] >= today_s:
                return p
        return periods[-1] if periods else None

    def closed_status(period_type, periods, biz_type, biz_end):
        if period_type == "마감":
            return True, "신청기간 구분이 '마감'"
        if period_type == "특정기간":
            if periods and all(p["end"] < today_s for p in periods):
                return True, "신청 마감일 지남"
            return False, None
        if biz_type == "특정기간" and biz_end and biz_end < today_s:
            return True, "상시 모집이나 사업기간 종료"
        return False, None

    all_sido = sorted({z[:2] for r in raw_list for z in _split(r.get("zipCd"))})
    out = []
    for p in raw_list:
        g = p.get
        periods = _periods(g("aplyYmd"))
        cur = current(periods)
        period_type, biz_type, biz_end = decode(g("aplyPrdSeCd")), decode(g("bizPrdSeCd")), _ymd(g("bizPrdEndYmd"))
        closed, reason = closed_status(period_type, periods, biz_type, biz_end)
        zips = _split(g("zipCd"))
        sido = sorted({z[:2] for z in zips})
        cats, subs = _mapped(_split(g("lclsfNm")), LCLSF_MAP), _mapped(_split(g("mclsfNm")), MCLSF_MAP)
        oper, sprv = _s(g("operInstCdNm")), _s(g("sprvsnInstCdNm"))
        income_type, marriage = decode(g("earnCndSeCd")), decode(g("mrgSttsCd"))
        out.append({
            "source": "API",
            "sourceName": "온통청년",
            "originalId": g("plcyNo"),
            "firstRegistered": _s(g("frstRegDt")),
            "lastModified": _s(g("lastMdfcnDt")),
            "name": _s(g("plcyNm")),
            "description": _s(g("plcyExplnCn")),
            "benefit": _s(g("plcySprtCn")),
            "providerGroup": decode(g("pvsnInstGroupCd")),
            "provisionMethod": decode(g("plcyPvsnMthdCd")),
            "organization": oper or sprv,
            "organizationRole": "운영기관" if oper else ("주관기관" if sprv else None),
            "operatingOrg": oper,
            "supervisingOrg": sprv,
            "registeringOrg": _s(g("rgtrInstCdNm")),
            "regionTopOrg": _s(g("rgtrHghrkInstCdNm")),
            "category": cats[0] if cats else None,
            "categories": cats,
            "subCategory": subs[0] if subs else None,
            "subCategories": subs,
            "keywords": _split(g("plcyKywdNm")),
            "isNationwide": bool(all_sido) and len(sido) == len(all_sido),
            "regionSidoCodes": sido,
            "regionZipCodes": zips,
            "minAge": _to_int(g("sprtTrgtMinAge")),
            "maxAge": _to_int(g("sprtTrgtMaxAge")),
            "jobConditions": decode_list(g("jobCd")),
            "educationConditions": decode_list(g("schoolCd")),
            "majorConditions": decode_list(g("plcyMajorCd")),
            "specialConditions": decode_list(g("sbizCd")),
            "marriageCondition": None if marriage == "제한없음" else marriage,
            "incomeConditionType": income_type,
            "incomeMin": _to_int(g("earnMinAmt")) if income_type == "연소득" else None,
            "incomeMax": _to_int(g("earnMaxAmt")) if income_type == "연소득" else None,
            "incomeConditionText": _s(g("earnEtcCn")),
            "extraEligibility": _s(g("addAplyQlfcCndCn")),
            "excludedTargets": _s(g("ptcpPrpTrgtCn")),
            "isFirstComeFirstServed": _yn(g("sprtArvlSeqYn")),
            "supportCount": _to_int(g("sprtSclCnt")),
            "applyPeriodType": period_type,
            "applyPeriods": periods,
            "applyStart": cur["start"] if cur else None,
            "applyEnd": cur["end"] if cur else None,
            "bizPeriodType": biz_type,
            "bizStart": _ymd(g("bizPrdBgngYmd")),
            "bizEnd": biz_end,
            "bizPeriodText": _s(g("bizPrdEtcCn")),
            "applyUrl": _s(g("aplyUrlAddr")),
            "refUrls": [u for u in [_s(g("refUrlAddr1")), _s(g("refUrlAddr2"))] if u],
            "applyMethod": _s(g("plcyAplyMthdCn")),
            "screeningMethod": _s(g("srngMthdCn")),
            "documents": _s(g("sbmsnDcmntCn")),
            "etc": _s(g("etcMttrCn")),
            "viewCount": _to_int(g("inqCnt"), keep_zero=True),
            "reviewStatus": "검수 대기",
            "closed": closed,
            "closedReason": reason,
        })
    return out


# ───────────────────────── 고르기 (tool/ontong_to_dart.py 와 같은 기준)

STEP3_CATEGORIES = {"교육･직업훈련", "일자리", "참여･기반"}
STEP3_METHODS = {"프로그램", "기타", "계약(위탁운영)"}
MONEY_WORDS = ["장려금", "보증", "임차료", "응시료", "취득비", "이용료", "정장", "보조금", "지원금", "수당", "대출",
               "보험", "월세", "적금", "통장", "자격증 취득 지원", "자격증 취득비용"]
MONEY_KEYWORDS = {"보조금", "대출", "바우처"}


def select(programs, today=None, step3_count=60, step3_local=16):
    """→ {'step3': [...], 'deadline': [...], 'new': [...]}

    정적 파일(ontong_to_dart.py)은 30건이지만 서버는 화면이 더 길어도 되니 기본 60건 (그중 지역 16건)
    """
    today = today or date.today()

    def d(v):
        return date.fromisoformat(v) if v else None

    def youth_ok(p):
        lo, hi = p.get("minAge"), p.get("maxAge")
        return (lo is None or lo <= 34) and (hi is None or hi >= 19)

    def recruiting(p, min_days=0):
        if p["closed"] or p["applyPeriodType"] != "특정기간":
            return False
        start, end = d(p.get("applyStart")), d(p.get("applyEnd"))
        return bool(start and end and start <= today and (end - today).days >= min_days)

    def step3_ok(p):
        return bool(
            recruiting(p, 3)
            and youth_ok(p)
            and set(p.get("categories") or []) & STEP3_CATEGORIES
            and (p.get("provisionMethod") or "기타") in STEP3_METHODS
            and not p.get("specialConditions")
            and not any(w in (p.get("name") or "") for w in MONEY_WORDS)
            and not set(p.get("keywords") or []) & MONEY_KEYWORDS
            and (p.get("description") or p.get("benefit"))
        )

    def seoul_or_all(p):
        return p["isNationwide"] or "11" in p["regionSidoCodes"]

    by_views = sorted(
        (p for p in programs if step3_ok(p)),
        key=lambda p: (p.get("provisionMethod") != "프로그램", -(p.get("viewCount") or 0)),
    )
    main = [p for p in by_views if seoul_or_all(p)][: step3_count - step3_local]
    local = [p for p in by_views if not seoul_or_all(p)][: step3_count - len(main)]
    step3 = sorted(main + local, key=lambda p: p["applyEnd"])

    open_youth = [p for p in programs if not p["closed"] and youth_ok(p)]
    deadline = sorted(
        (p for p in open_youth if recruiting(p) and 1 <= (d(p["applyEnd"]) - today).days <= 7),
        key=lambda p: -(p.get("viewCount") or 0),
    )[:5]
    fresh = sorted(
        (p for p in open_youth if p.get("firstRegistered") and set(p.get("categories") or []) & STEP3_CATEGORIES
         and not p.get("specialConditions") and p not in deadline),
        key=lambda p: p["firstRegistered"],
        reverse=True,
    )[:5]
    return {"step3": step3, "deadline": deadline, "new": fresh}


# ───────────────────────── Firestore 문서

# 앱(ProgramDetail.fromJson)이 읽는 필드만 올린다. 전국 정책의 시군구 코드 수백 개는 뺀다.
APP_FIELDS = [
    "source", "sourceName", "originalId", "firstRegistered", "lastModified",
    "name", "description", "benefit", "providerGroup", "provisionMethod",
    "organization", "organizationRole", "operatingOrg", "supervisingOrg", "registeringOrg", "regionTopOrg",
    "category", "categories", "subCategory", "subCategories", "keywords",
    "isNationwide", "regionSidoCodes", "regionZipCodes",
    "minAge", "maxAge", "jobConditions", "educationConditions", "majorConditions", "specialConditions",
    "marriageCondition", "incomeConditionType", "incomeMin", "incomeMax", "incomeConditionText",
    "extraEligibility", "excludedTargets", "isFirstComeFirstServed", "supportCount", "viewCount",
    "applyPeriodType", "applyPeriods", "applyStart", "applyEnd",
    "bizPeriodType", "bizStart", "bizEnd", "bizPeriodText",
    "applyUrl", "refUrls", "applyMethod", "screeningMethod", "documents", "etc",
    "reviewStatus", "closed", "closedReason",
]


def policy_docs(selection, fetched_at=None):
    """고른 정책 → {정책번호: 문서}. 문서에는 lists(['step3', 'deadline', 'new'] 중)와 내용 hash 가 붙는다.

    hash 는 viewCount 를 빼고 계산한다. (조회수만 바뀐 날은 다시 쓰지 않아 Firestore 쓰기를 아낌)
    """
    fetched_at = fetched_at or datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    docs = {}
    for name in ("step3", "deadline", "new"):
        for rank, p in enumerate(selection.get(name, [])):
            pid = p.get("originalId")
            if not pid:
                continue
            doc = docs.get(pid)
            if doc is None:
                doc = {k: p.get(k) for k in APP_FIELDS}
                if doc.get("isNationwide"):
                    doc["regionZipCodes"] = []
                doc["id"] = pid
                doc["lists"] = []
                doc["rank"] = {}
                docs[pid] = doc
            doc["lists"].append(name)
            doc["rank"][name] = rank
    for doc in docs.values():
        body = {k: v for k, v in doc.items() if k != "viewCount"}
        doc["hash"] = hashlib.sha1(json.dumps(body, ensure_ascii=False, sort_keys=True).encode("utf-8")).hexdigest()
        doc["fetchedAt"] = fetched_at
    return docs
