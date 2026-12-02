"""한걸음 하루 한 번 서버 데이터 갱신 (온통청년 정책 + 관심기업 공고)

⚠ 기본으로는 아무것도 실행하지 않는다. (온통청년 API 호출 횟수 · 사람인 요청을 아끼려고)
   실제로 돌리려면 두 가지가 모두 있어야 한다.
     1) 명령에 --run
     2) 환경변수 HANGEOLEUM_SYNC_ENABLED=1
   GitHub Actions(.github/workflows/daily-sync.yml)에서는 저장소 변수 DAILY_SYNC_ENABLED 를 true 로 바꿔야
   이 환경변수가 1 이 된다. 그 전에는 매일 예약 실행이 와도 작업이 건너뛰어진다.

하는 일 (순서대로, --only 로 골라서 실행 가능)
  ontong   온통청년 정책 전체 받기 → 변환 → STEP 3·마감 임박·새 소식 고르기 → YouthPolicies (바뀐 것만 씀)
  feed     관심 분야 16개별 신입 공고 (분야당 최대 4건) → JobPostings — STEP 4 가 관심기업 없이도 채워짐
  requests 앱에서 들어온 "공고 기준 요청"(CrawlRequests) 처리 (최대 3건, 사람인 요청 사이 3초)
  recrawl  수집한 지 7일 지난 관심기업 기준 다시 수집 (하루 최대 2건)
  prune    마감 지난 JobPostings 지우기

실행 예 (저장소 루트에서)
    python tool/daily_sync.py                                  # 계획만 출력 (네트워크·Firestore 안 씀)
    python tool/daily_sync.py --from-raw ../hangeoreum_data/raw/ontong_raw.json
                                                               # 이미 받아 둔 raw 로 고르기만 확인 (API 안 씀)
    HANGEOLEUM_SYNC_ENABLED=1 python tool/daily_sync.py --run --dry-run --only ontong
                                                               # API 는 부르고 Firestore 에는 안 씀
    HANGEOLEUM_SYNC_ENABLED=1 ONTONG_API_KEY=... python tool/daily_sync.py --run --key ../keys/admin.json
                                                               # 진짜 실행

Windows PowerShell 에서는:  $env:HANGEOLEUM_SYNC_ENABLED="1"; $env:ONTONG_API_KEY="..."; python tool/daily_sync.py --run ...
인증키와 서비스 계정 키는 절대 깃에 올리지 않는다.
"""
import argparse
import json
import os
import sys
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

TASKS = ("ontong", "feed", "requests", "recrawl", "prune")
GATE_ENV = "HANGEOLEUM_SYNC_ENABLED"


def gate_open(run_flag, env=None):
    env = os.environ if env is None else env
    return bool(run_flag) and env.get(GATE_ENV, "").strip() == "1"


def plan_text(tasks, a):
    lines = ["오늘 할 일 (실행하지 않음 — 계획만):"]
    if "ontong" in tasks:
        lines.append(f"  ontong   온통청년 API 전체 수집 (페이지당 100건, 약 30~40번 호출) → STEP 3 {a.step3}건 · 마감 임박 · 새 소식"
                     " → YouthPolicies 바뀐 문서만 쓰기")
    if "feed" in tasks:
        lines.append(f"  feed     관심 분야 16개 × 사람인 검색 1번 + 상세 {a.feed_details}번 (요청 사이 {a.delay:g}초)"
                     f" → 분야당 신입 공고 최대 {a.feed_per_field}건 → JobPostings")
    if "requests" in tasks:
        lines.append(f"  requests CrawlRequests pending 최대 {a.limit}건 → 사람인 검색·상세 (요청 사이 {a.delay:g}초)")
    if "recrawl" in tasks:
        lines.append(f"  recrawl  {a.stale_days}일 지난 CompanyCriteria 최대 {a.recrawl}건 다시 수집")
    if "prune" in tasks:
        lines.append("  prune    마감 지난 JobPostings 삭제")
    lines.append("")
    lines.append(f"실행하려면 --run 과 환경변수 {GATE_ENV}=1 이 둘 다 필요해요.")
    return "\n".join(lines)


def ontong_selection(raw, step3):
    from ontong_pipeline import convert, load_codes, select

    programs = convert(raw, load_codes())
    sel = select(programs, step3_count=step3, step3_local=max(step3 // 4, 0))
    print(f"변환 {len(programs)}건 → STEP 3 {len(sel['step3'])} · 마감 임박 {len(sel['deadline'])} · 새 소식 {len(sel['new'])}")
    return sel


def run_ontong(db, a):
    from ontong_pipeline import fetch_all, policy_docs
    from upload_to_firestore import sync_policies

    raw = fetch_all(os.environ.get("ONTONG_API_KEY", "").strip())
    if a.save_raw:
        out = Path(a.save_raw)
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(json.dumps(raw, ensure_ascii=False), encoding="utf-8")
        print(f"raw 저장: {out}")
    docs = policy_docs(ontong_selection(raw, a.step3))
    if len(docs) < 5:
        # API 가 비정상 응답을 준 날 기존 정책을 몽땅 지우지 않도록
        print(f"고른 정책이 {len(docs)}건뿐이라 이번에는 올리지 않아요. (API 응답 확인 필요)")
        return
    sync_policies(db, docs, dry_run=a.dry_run)


def main(argv=None):
    ap = argparse.ArgumentParser(description="한걸음 하루 한 번 서버 데이터 갱신 (기본: 계획만 출력)")
    ap.add_argument("--run", action="store_true", help=f"실제로 실행 (환경변수 {GATE_ENV}=1 도 필요)")
    ap.add_argument("--only", default=",".join(TASKS), help="쉼표로 골라서: " + ",".join(TASKS))
    ap.add_argument("--key", help="Firebase 서비스 계정 키 JSON 경로 (--dry-run 이 아니면 필요)")
    ap.add_argument("--dry-run", action="store_true", help="수집은 하되 Firestore 에 쓰지 않음")
    ap.add_argument("--from-raw", help="이미 받아 둔 온통청년 raw JSON 으로 고르기 결과만 출력 (API·Firestore 안 씀)")
    ap.add_argument("--save-raw", help="받은 온통청년 raw 를 이 경로에 저장 (저장소 밖 권장)")
    ap.add_argument("--step3", type=int, default=60, help="STEP 3 에 올릴 정책 수")
    ap.add_argument("--feed-per-field", type=int, default=4, help="피드: 관심 분야당 공고 수 (1~8)")
    ap.add_argument("--feed-details", type=int, default=1, help="피드: 관심 분야당 상세 본문까지 볼 공고 수 (0~3)")
    ap.add_argument("--limit", type=int, default=3, help="CrawlRequests 처리 수 (최대 5)")
    ap.add_argument("--recrawl", type=int, default=2, help="다시 수집할 관심기업 기준 수 (최대 5)")
    ap.add_argument("--stale-days", type=int, default=7)
    ap.add_argument("--delay", type=float, default=3.0, help="사람인 요청 사이 초 (3 미만으로 내리지 마세요)")
    a = ap.parse_args(argv)
    a.delay = max(a.delay, 3.0)

    tasks = [t.strip() for t in a.only.split(",") if t.strip()]
    unknown = [t for t in tasks if t not in TASKS]
    if unknown:
        ap.error(f"모르는 작업: {', '.join(unknown)}")

    # 오프라인 확인: 이미 받은 raw 로 고르기만 (네트워크 안 씀, 게이트 필요 없음)
    if a.from_raw:
        from ontong_pipeline import policy_docs

        raw = json.loads(Path(a.from_raw).read_text(encoding="utf-8"))
        if isinstance(raw, dict):
            raw = raw.get("youthPolicyList") or raw.get("result", {}).get("youthPolicyList") or []
        docs = policy_docs(ontong_selection(raw, a.step3))
        for pid, d in list(docs.items())[:10]:
            print(f"  {pid}  {','.join(d['lists']):<14} ~{d.get('applyEnd') or '상시'}  {d['name']}")
        return 0

    if not gate_open(a.run):
        print(plan_text(tasks, a))
        return 0

    if not a.dry_run and not a.key:
        ap.error("--key (서비스 계정 키 JSON) 가 필요해요. 쓰지 않고 보려면 --dry-run")
    if "ontong" in tasks and not os.environ.get("ONTONG_API_KEY", "").strip():
        ap.error("ontong 작업에는 환경변수 ONTONG_API_KEY 가 필요해요")

    from upload_to_firestore import connect, process_requests, prune, recrawl, run_feed, stale_criteria

    db = connect(a.key) if a.key else None
    print(f"== 한걸음 daily sync {date.today().isoformat()} ({'dry-run' if a.dry_run else '실행'}) ==")
    failed = []

    def step(name, fn):
        print(f"\n[{name}]")
        try:
            fn()
        except SystemExit as e:
            print(f"  실패: {e}")
            failed.append(name)
        except Exception as e:  # noqa: BLE001 — 한 작업이 실패해도 다음 작업은 진행
            print(f"  실패: {type(e).__name__}: {e}")
            failed.append(name)

    if "ontong" in tasks:
        step("ontong", lambda: run_ontong(db, a))
    needs_db = db is not None
    if "feed" in tasks:
        # dry-run 이면 db 없이도 수집 결과만 출력
        step("feed", lambda: run_feed(db, per_field=a.feed_per_field, details=a.feed_details, delay=a.delay,
                                      dry_run=a.dry_run or db is None))
    if "requests" in tasks:
        if needs_db:
            step("requests", lambda: process_requests(db, limit=min(max(a.limit, 1), 5), delay=a.delay, dry_run=a.dry_run))
        else:
            print("\n[requests] --key 가 없어 건너뜀 (요청 목록을 읽으려면 Firestore 가 필요)")
    if "recrawl" in tasks:
        if needs_db:
            step("recrawl", lambda: recrawl(db, stale_criteria(db, a.stale_days, min(max(a.recrawl, 0), 5)),
                                            delay=a.delay, dry_run=a.dry_run))
        else:
            print("\n[recrawl] --key 가 없어 건너뜀")
    if "prune" in tasks:
        if needs_db:
            step("prune", lambda: prune(db, dry_run=a.dry_run))
        else:
            print("\n[prune] --key 가 없어 건너뜀")

    print("\n끝." + (f" 실패한 작업: {', '.join(failed)}" if failed else ""))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
