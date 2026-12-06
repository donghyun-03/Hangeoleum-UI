"""크롤링 결과 → Firestore (한걸음 서버 데이터 올리기)

crawl_postings.py 가 만든 JSON 을 Firestore 에 올리고, 앱에서 들어온 "공고 기준 요청"을 처리한다.
Firebase Admin SDK 는 보안 규칙을 거치지 않으므로, 서비스 계정 키는 절대 깃에 올리지 않는다.

  JobPostings/saramin_<공고번호>   STEP 4 채용 공고 카드 (제목·회사·지역·경력·고용형태·마감·원문 링크 + 추출한 기준)
                                  관심기업 수집 공고 + 관심 분야별 신입 공고 피드(feed: true, interest: 관심 분야)
  CompanyCriteria/<회사>__<직무>    관심기업 기준 (공고 여러 건을 모은 학력·학점·어학·자격증·기술·포트폴리오/협업 비율)
  CrawlRequests/<회사>__<직무>      앱에서 "이 회사 공고 기준 가져와 주세요" 요청 (status: pending → done / not_found / error)
  YouthPolicies/<정책번호>          온통청년 청년정책 (STEP 3 · 마감 임박 · 새 소식). sync_policies() — tool/daily_sync.py 가 부름

준비 (한 번만)
    pip install firebase-admin
    Firebase 콘솔 → 프로젝트 설정 → 서비스 계정 → [새 비공개 키 생성] → JSON 파일을 저장소 밖에 저장

실행 (저장소 루트에서)
    # 1) 미리 수집한 JSON 올리기
    python tool/upload_to_firestore.py --key ../keys/hangeoleum-admin.json ../hangeoreum_data/postings/*.json

    # 2) 앱에서 들어온 요청 처리 (요청마다 사람인에서 수집 → 올리기, 한 번에 최대 3건)
    python tool/upload_to_firestore.py --key ../keys/hangeoleum-admin.json --requests

    # 3) 마감이 지난 공고 지우기
    python tool/upload_to_firestore.py --key ../keys/hangeoleum-admin.json --prune

    --dry-run : Firestore 에 쓰지 않고 올릴 문서만 출력 (키 없이 실행 가능)
"""
import argparse
import json
import re
import sys
from datetime import date, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

SOURCE_LABEL = {"saramin": "사람인"}
EDU_LABEL = {"none": "학력무관", "high": "고졸 이상", "college": "초대졸 이상", "univ": "대졸 이상", "graduate": "석사 이상"}

# lib/models/posting_criteria.dart 의 criteriaKey 와 똑같이 맞춰야 앱이 문서를 찾는다
_CORP_NOISE = re.compile(r"\(주\)|㈜|주식회사|\(유\)|\(재\)|\(사\)|유한회사")


def _norm(v):
    return re.sub(r"[\s/.#\[\]]+", "", _CORP_NOISE.sub("", v or "")).lower()


def criteria_key(company, job=""):
    """'네이버(주)', '백엔드 개발' → '네이버__백엔드개발'"""
    return f"{_norm(company)}__{_norm(job)}"


# ───────────────────────── JSON → 문서 (순수 함수, 테스트 대상)

def posting_doc(p, *, source, company, job, field, fetched_at, criteria_key=None, interest=None):
    """공고 하나 → JobPostings 문서"""
    ex = p.get("extracted", {})
    doc = {
        "id": p["id"],
        "source": source,
        "company": company,
        "corp": p.get("corp", ""),
        "title": p.get("title", ""),
        "url": p.get("url", ""),
        "region": p.get("region"),
        "career": p.get("career"),
        "employment": p.get("employment"),
        "education": EDU_LABEL.get(ex.get("education")),
        "sectors": p.get("sectors", []),
        "deadline": p.get("deadline"),
        "field": field,
        "job": job,
        "requirements": {
            "education": ex.get("education"),
            "minGpa": ex.get("minGpa"),
            "english": ex.get("english"),
            "certificates": ex.get("certificates", []),
            "skills": ex.get("skills", []),
            "portfolio": bool(ex.get("portfolio")),
            "teamwork": bool(ex.get("teamwork")),
            "experiences": ex.get("experiences", []),
            "experienceTypes": ex.get("experienceTypes", []),
        },
        "fetchedAt": fetched_at,
    }
    if criteria_key:
        doc["criteriaKey"] = criteria_key
    if interest:
        doc["interest"] = interest
        doc["feed"] = True
    return doc


def feed_docs(feed):
    """crawl_postings.crawl_feed() 결과 → [(공고 문서 id, 문서)] (관심 분야별 신입 공고)"""
    source = SOURCE_LABEL.get(feed.get("source"), feed.get("source", ""))
    docs = []
    for f in feed.get("feeds", []):
        for p in f.get("postings", []):
            docs.append((f"{feed.get('source', 'web')}_{p['id']}", posting_doc(
                p, source=source, company=p.get("corp", ""), job=f.get("keyword", ""), field=f.get("field") or "기타",
                fetched_at=feed["fetchedAt"], interest=f.get("interest"))))
    return docs

def build_docs(result):
    """crawl_postings.run() 결과 하나 → (기준 문서 id, 기준 문서, [(공고 문서 id, 공고 문서)])"""
    c = result["criteria"]
    key = criteria_key(result["company"], result.get("job", ""))
    source = SOURCE_LABEL.get(result.get("source"), result.get("source", ""))
    field = result.get("field") or "기타"
    postings = []
    for p in result.get("postings", []):
        postings.append((f"{result.get('source', 'web')}_{p['id']}", posting_doc(
            p, source=source, company=result["company"], job=result.get("job", ""), field=field,
            fetched_at=result["fetchedAt"], criteria_key=key)))
    criteria = {
        "key": key,
        "company": result["company"],
        "job": result.get("job", ""),
        "field": field,
        "source": source,
        "fetchedAt": result["fetchedAt"],
        "postingCount": c["postingCount"],
        "detailCount": c.get("detailCount", 0),
        "education": c.get("education"),
        "minGpa": c.get("minGpa"),
        "minEnglish": c.get("minEnglish"),
        "englishPreferred": bool(c.get("englishPreferred")),
        "portfolioRate": c.get("portfolioRate", 0),
        "teamworkRate": c.get("teamworkRate", 0),
        "skills": c.get("skills", []),
        "certificates": c.get("certificates", []),
        "careers": c.get("careers", []),
        "experiences": c.get("experiences", []),
        "experienceRates": c.get("experienceRates", {}),
        "postingIds": [pid for pid, _ in postings],
    }
    return key, criteria, postings


def expired(posting, today=None, keep_days=45, feed_keep_days=5):
    """마감이 지났거나, 마감이 없는 공고는 수집한 지 keep_days 가 지났으면 True
    피드 공고(관심 분야별 신입)는 매일 새로 받으니 feed_keep_days 동안 다시 안 보이면 지운다 (목록이 쌓이지 않게)"""
    today = today or date.today()
    fetched = posting.get("fetchedAt")
    if posting.get("feed") and fetched and date.fromisoformat(fetched) < today - timedelta(days=feed_keep_days):
        return True
    d = posting.get("deadline")
    if d:
        return date.fromisoformat(d) < today
    return bool(fetched) and date.fromisoformat(fetched) < today - timedelta(days=keep_days)


# ───────────────────────── Firestore

def connect(key_path):
    import firebase_admin
    from firebase_admin import credentials, firestore

    if not firebase_admin._apps:
        firebase_admin.initialize_app(credentials.Certificate(key_path))
    return firestore.client()


def _now():
    from firebase_admin import firestore

    return firestore.SERVER_TIMESTAMP


def upload(db, result, dry_run=False):
    key, criteria, postings = build_docs(result)
    if dry_run:
        print(json.dumps({"CompanyCriteria/" + key: criteria}, ensure_ascii=False, indent=2))
        for pid, doc in postings:
            print(f"JobPostings/{pid}: {doc['corp']} · {doc['title']} (마감 {doc['deadline'] or '상시'})")
        return key
    batch = db.batch()
    batch.set(db.collection("CompanyCriteria").document(key), {**criteria, "updatedAt": _now()})
    for pid, doc in postings:
        batch.set(db.collection("JobPostings").document(pid), {**doc, "updatedAt": _now()})
    batch.commit()
    print(f"올림: CompanyCriteria/{key} · 공고 {len(postings)}건")
    return key


def _where(query, field, op, value):
    try:  # 새 버전 SDK
        from google.cloud.firestore_v1.base_query import FieldFilter

        return query.where(filter=FieldFilter(field, op, value))
    except ImportError:
        return query.where(field, op, value)


def process_requests(db, limit=3, delay=3.0, details=5, dry_run=False):
    """CrawlRequests 중 pending 을 최대 limit 건 처리"""
    from crawl_postings import run

    query = _where(db.collection("CrawlRequests"), "status", "==", "pending").limit(limit)
    done = 0
    for snap in query.stream():
        req = snap.to_dict() or {}
        company, job = req.get("company", "").strip(), req.get("job", "").strip()
        print(f"요청 처리: {company} / {job or '(직무 없음)'}")
        status, message = "done", ""
        try:
            result = run(company, job, field=req.get("field"), details=details, delay=delay)
            if result is None:
                status, message = "not_found", "공고를 찾지 못했어요"
            else:
                upload(db, result, dry_run=dry_run)
                message = f"공고 {result['criteria']['postingCount']}건"
        except SystemExit as e:  # robots.txt 차단 등
            status, message = "error", str(e)
        except Exception as e:  # noqa: BLE001 — 한 건이 실패해도 다음 요청은 처리
            status, message = "error", f"{type(e).__name__}: {e}"
        if not dry_run:
            snap.reference.update({"status": status, "message": message, "updatedAt": _now()})
        print(f"  → {status} {message}")
        done += 1
    if done == 0:
        print("처리할 요청이 없어요.")
    return done


def prune(db, dry_run=False):
    removed = 0
    for snap in db.collection("JobPostings").stream():
        if expired(snap.to_dict() or {}):
            removed += 1
            if not dry_run:
                snap.reference.delete()
    print(f"마감 지난 공고 {removed}건 {'(지우지 않음, dry-run)' if dry_run else '삭제'}")
    return removed


def feed_to_write(docs, existing):
    """관심기업 수집으로 이미 있는 공고(feed 가 아닌 문서)는 건드리지 않음. existing: {문서 id: feed 여부}"""
    return [(pid, doc) for pid, doc in docs if existing.get(pid, True)]


def upload_feed(db, docs, dry_run=False):
    """feed_docs() 결과 → JobPostings (관심기업 공고 기준에 묶인 공고는 그대로 둠)"""
    if dry_run or db is None:
        print(f"STEP 4 피드 공고 {len(docs)}건 (dry-run, 쓰지 않음)")
        for pid, doc in docs[:10]:
            print(f"  JobPostings/{pid}: [{doc.get('interest')}] {doc['corp']} · {doc['title']} (마감 {doc['deadline'] or '상시'})")
        return len(docs)
    col = db.collection("JobPostings")
    existing = {snap.id: bool((snap.to_dict() or {}).get("feed")) for snap in col.select(["feed"]).stream()}
    docs = feed_to_write(docs, existing)
    for i in range(0, len(docs), 400):
        batch = db.batch()
        for pid, doc in docs[i:i + 400]:
            batch.set(col.document(pid), {**doc, "updatedAt": _now()})
        batch.commit()
    print(f"STEP 4 피드 공고 {len(docs)}건 올림")
    return len(docs)


def run_feed(db, per_field=4, details=1, delay=3.0, dry_run=False, interests=None):
    """관심 분야별 신입 공고 수집 → 올리기 (tool/daily_sync.py 의 feed 작업)"""
    from crawl_postings import crawl_feed

    feed = crawl_feed(interests=interests, per_field=per_field, details=details, delay=delay)
    return upload_feed(db, feed_docs(feed), dry_run=dry_run)


def stale_criteria(db, days=7, limit=2, today=None):
    """수집한 지 days 일이 지난 관심기업 기준 → [(회사, 직무, 분야)] (오래된 순, 최대 limit 건)"""
    today = today or date.today()
    cutoff = (today - timedelta(days=days)).isoformat()
    rows = []
    for snap in _where(db.collection("CompanyCriteria"), "fetchedAt", "<", cutoff).stream():
        d = snap.to_dict() or {}
        if d.get("company"):
            rows.append((d.get("fetchedAt", ""), d["company"], d.get("job", ""), d.get("field")))
    rows.sort()
    return [(c, j, f) for _, c, j, f in rows[:limit]]


def recrawl(db, targets, delay=3.0, details=5, dry_run=False):
    """stale_criteria() 결과를 다시 수집해서 덮어쓰기. 못 찾으면 예전 기준을 그대로 둔다"""
    from crawl_postings import run

    updated = 0
    for company, job, field in targets:
        print(f"기준 다시 수집: {company} / {job or '(직무 없음)'}")
        try:
            result = run(company, job, field=field, details=details, delay=delay)
        except SystemExit as e:
            print(f"  → 건너뜀 ({e})")
            continue
        if result is None:
            print("  → 공고 없음, 예전 기준 유지")
            continue
        upload(db, result, dry_run=dry_run)
        updated += 1
    return updated


def sync_policies(db, docs, dry_run=False):
    """온통청년 정책 문서({정책번호: 문서}, ontong_pipeline.policy_docs) → YouthPolicies

    - 내용(hash)이 같은 문서는 lists·rank 만 바뀌었을 때만 고쳐 쓴다 (Firestore 하루 쓰기 2만 건 한도 아끼기)
    - 이번에 고르지 않은 문서는 지운다 (마감·조건 변경으로 빠진 정책)
    → (새로 씀, 고침, 지움, 그대로)
    """
    existing = {}
    if db is not None:
        for snap in db.collection("YouthPolicies").select(["hash", "lists", "rank"]).stream():
            existing[snap.id] = snap.to_dict() or {}
    created = changed = same = 0
    writes = []
    for pid, doc in docs.items():
        old = existing.get(pid)
        if old is None:
            created += 1
            writes.append((pid, doc))
        elif old.get("hash") != doc["hash"] or old.get("lists") != doc["lists"] or old.get("rank") != doc["rank"]:
            changed += 1
            writes.append((pid, doc))
        else:
            same += 1
    removed = [pid for pid in existing if pid not in docs]
    print(f"YouthPolicies: 새로 {created} · 고침 {changed} · 지움 {len(removed)} · 그대로 {same}"
          + (" (dry-run, 쓰지 않음)" if dry_run else ""))
    if dry_run or db is None:
        return created, changed, len(removed), same
    col = db.collection("YouthPolicies")
    ops = [("set", pid, doc) for pid, doc in writes] + [("delete", pid, None) for pid in removed]
    for i in range(0, len(ops), 400):  # batch 한 번에 500건까지
        batch = db.batch()
        for op, pid, doc in ops[i:i + 400]:
            if op == "set":
                batch.set(col.document(pid), {**doc, "updatedAt": _now()})
            else:
                batch.delete(col.document(pid))
        batch.commit()
    return created, changed, len(removed), same


def main(argv=None):
    ap = argparse.ArgumentParser(description="크롤링 결과 → Firestore")
    ap.add_argument("files", nargs="*", help="crawl_postings.py 결과 JSON")
    ap.add_argument("--key", help="Firebase 서비스 계정 키 JSON (저장소 밖에 두세요)")
    ap.add_argument("--requests", action="store_true", help="앱에서 들어온 CrawlRequests 처리")
    ap.add_argument("--limit", type=int, default=3, help="--requests 한 번에 처리할 요청 수 (최대 5)")
    ap.add_argument("--prune", action="store_true", help="마감 지난 JobPostings 삭제")
    ap.add_argument("--dry-run", action="store_true", help="쓰지 않고 출력만")
    a = ap.parse_args(argv)

    if not (a.files or a.requests or a.prune):
        ap.error("올릴 JSON 파일, --requests, --prune 중 하나는 있어야 해요")
    if not a.key and not (a.dry_run and a.files and not a.requests and not a.prune):
        ap.error("--key (서비스 계정 키 JSON) 가 필요해요")

    db = connect(a.key) if a.key else None
    for f in a.files:
        upload(db, json.loads(Path(f).read_text(encoding="utf-8")), dry_run=a.dry_run)
    if a.requests:
        process_requests(db, limit=min(max(a.limit, 1), 5), dry_run=a.dry_run)
    if a.prune:
        prune(db, dry_run=a.dry_run)
    return 0


if __name__ == "__main__":
    sys.exit(main())
