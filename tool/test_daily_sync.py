"""ontong_pipeline.py · daily_sync.py · upload_to_firestore.sync_policies 테스트 (네트워크 X, Firebase X)

실행 (저장소 루트에서):
    python tool/test_daily_sync.py
"""
import io
import sys
import unittest
from contextlib import redirect_stdout
from datetime import date, timedelta
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))

import daily_sync  # noqa: E402
import ontong_pipeline  # noqa: E402
from ontong_pipeline import convert, load_codes, policy_docs, select  # noqa: E402
import upload_to_firestore  # noqa: E402
from upload_to_firestore import sync_policies  # noqa: E402

TODAY = date(2026, 11, 30)


def ymd(d):
    return d.strftime("%Y%m%d")


def raw(no, name="청년 취업 아카데미", start=-5, end=20, cats="교육", method="0042002", zips="11110,11140",
        min_age="19", max_age="34", sbiz="0014010", period="0057001", views="100", reg_days=3, kw="교육지원"):
    return {
        "plcyNo": no, "plcyNm": name, "plcyExplnCn": "설명", "plcySprtCn": "지원",
        "pvsnInstGroupCd": "0054001", "plcyPvsnMthdCd": method,
        "operInstCdNm": "운영", "sprvsnInstCdNm": "주관", "rgtrInstCdNm": "등록", "rgtrHghrkInstCdNm": "상위",
        "lclsfNm": cats, "mclsfNm": "취업", "plcyKywdNm": kw, "zipCd": zips,
        "sprtTrgtMinAge": min_age, "sprtTrgtMaxAge": max_age,
        "jobCd": "0013010", "schoolCd": "0049010", "plcyMajorCd": "0011009", "sbizCd": sbiz,
        "mrgSttsCd": "0055003", "earnCndSeCd": "0043001",
        "aplyPrdSeCd": period, "aplyYmd": f"{ymd(TODAY + timedelta(days=start))} ~ {ymd(TODAY + timedelta(days=end))}",
        "bizPrdSeCd": "0056001", "bizPrdBgngYmd": ymd(TODAY), "bizPrdEndYmd": ymd(TODAY + timedelta(days=90)),
        "aplyUrlAddr": "https://example.org", "refUrlAddr1": "", "refUrlAddr2": "",
        "inqCnt": views, "frstRegDt": f"{ymd(TODAY - timedelta(days=reg_days))}090000", "lastMdfcnDt": "20261101090000",
        "sprvsnInstPicNm": "홍길동", "operInstPicNm": "김철수",
    }


class FakeSnap:
    def __init__(self, sid, data):
        self.id, self._d = sid, data

    def to_dict(self):
        return dict(self._d)


class FakeCol:
    def __init__(self, db, name):
        self.db, self.name = db, name

    def select(self, _fields):
        return self

    def stream(self):
        return [FakeSnap(k, v) for k, v in self.db.data.get(self.name, {}).items()]

    def document(self, sid):
        return (self.name, sid)


class FakeBatch:
    def __init__(self, db):
        self.db, self.ops = db, []

    def set(self, ref, doc):
        self.ops.append(("set", ref, doc))

    def delete(self, ref):
        self.ops.append(("delete", ref, None))

    def commit(self):
        for op, (col, sid), doc in self.ops:
            store = self.db.data.setdefault(col, {})
            if op == "set":
                store[sid] = doc
                self.db.writes += 1
            else:
                store.pop(sid, None)
                self.db.deletes += 1


class FakeDb:
    def __init__(self):
        self.data, self.writes, self.deletes = {}, 0, 0

    def collection(self, name):
        return FakeCol(self, name)

    def batch(self):
        return FakeBatch(self)


class ConvertTest(unittest.TestCase):
    def setUp(self):
        self.codes = load_codes()

    def test_codes_and_privacy(self):
        p = convert([raw("1")], self.codes, today=TODAY)[0]
        self.assertEqual(p["provisionMethod"], "프로그램")
        self.assertEqual(p["applyPeriodType"], "특정기간")
        self.assertEqual(p["categories"], ["교육･직업훈련"])  # 교육 → 교육･직업훈련
        self.assertEqual(p["jobConditions"], [])  # 제한없음은 빈 목록
        self.assertFalse(p["closed"])
        self.assertNotIn("홍길동", str(p))  # 담당자 실명은 빼기
        self.assertNotIn("김철수", str(p))

    def test_closed(self):
        ps = convert([raw("1", start=-30, end=-1), raw("2", period="0057003"), raw("3", period="0057002")],
                     self.codes, today=TODAY)
        self.assertEqual([p["closed"] for p in ps], [True, True, False])


class SelectTest(unittest.TestCase):
    def setUp(self):
        self.codes = load_codes()

    def pick(self, raws, **kw):
        return select(convert(raws, self.codes, today=TODAY), today=TODAY, **kw)

    def test_step3_rules(self):
        sel = self.pick([
            raw("ok"),
            raw("money", name="청년 월세 지원금"),  # 돈 지원은 STEP 3 에서 뺌
            raw("old", min_age="40", max_age="60"),  # 청년 나이 밖
            raw("soon", end=1),  # 3일 안에 마감 → STEP 3 X (마감 임박 O)
            raw("special", sbiz="0014005"),  # 특정 대상
            raw("housing", cats="주거"),
            raw("voucher", kw="바우처"),
        ])
        self.assertEqual([p["originalId"] for p in sel["step3"]], ["ok"])
        self.assertIn("soon", [p["originalId"] for p in sel["deadline"]])

    def test_local_quota_and_order(self):
        raws = [raw(f"s{i}", views=str(100 + i), end=10 + i) for i in range(5)]
        raws += [raw(f"l{i}", zips="47170", views=str(900 + i)) for i in range(5)]
        sel = self.pick(raws, step3_count=6, step3_local=2)
        ids = [p["originalId"] for p in sel["step3"]]
        self.assertEqual(len(ids), 6)
        self.assertEqual(sum(i.startswith("l") for i in ids), 2)  # 지역 몫은 2건
        ends = [p["applyEnd"] for p in sel["step3"]]
        self.assertEqual(ends, sorted(ends))  # 마감 순

    def test_new_list(self):
        sel = self.pick([raw("n1", reg_days=1), raw("n2", reg_days=10)])
        self.assertEqual([p["originalId"] for p in sel["new"]][:2], ["n1", "n2"])


class DocsAndUploadTest(unittest.TestCase):
    def setUp(self):
        patcher = mock.patch.object(upload_to_firestore, "_now", lambda: "NOW")  # firebase_admin 없이
        patcher.start()
        self.addCleanup(patcher.stop)
        codes = load_codes()
        self.sel = select(convert([raw("a"), raw("b"), raw("c", end=2)], codes, today=TODAY), today=TODAY)

    def test_docs_have_lists_rank_hash(self):
        docs = policy_docs(self.sel, fetched_at="t")
        self.assertIn("step3", docs["a"]["lists"])
        self.assertIn("deadline", docs["c"]["lists"])
        self.assertEqual(docs["a"]["id"], "a")
        self.assertEqual(len(docs["a"]["hash"]), 40)
        self.assertNotIn("sprvsnInstPicNm", docs["a"])

    def test_hash_ignores_views(self):
        d1 = policy_docs(self.sel, fetched_at="t")
        for p in self.sel["step3"]:
            p["viewCount"] = (p["viewCount"] or 0) + 50
        d2 = policy_docs(self.sel, fetched_at="t2")
        self.assertEqual(d1["a"]["hash"], d2["a"]["hash"])

    def test_sync_writes_only_changes_and_deletes_dropped(self):
        db = FakeDb()
        docs = policy_docs(self.sel, fetched_at="t")
        with redirect_stdout(io.StringIO()):
            self.assertEqual(sync_policies(db, docs)[:3], (len(docs), 0, 0))
            writes = db.writes
            self.assertEqual(sync_policies(db, policy_docs(self.sel, fetched_at="t2")), (0, 0, 0, len(docs)))
            self.assertEqual(db.writes, writes)  # 같은 날 다시 돌려도 쓰기 0
            fewer = {k: v for k, v in docs.items() if k != "b"}
            sync_policies(db, fewer)
        self.assertNotIn("b", db.data["YouthPolicies"])
        self.assertEqual(db.deletes, 1)

    def test_dry_run_writes_nothing(self):
        db = FakeDb()
        with redirect_stdout(io.StringIO()):
            sync_policies(db, policy_docs(self.sel), dry_run=True)
        self.assertEqual(db.writes, 0)


class GateTest(unittest.TestCase):
    def test_gate_needs_both(self):
        self.assertFalse(daily_sync.gate_open(False, {"HANGEOLEUM_SYNC_ENABLED": "1"}))
        self.assertFalse(daily_sync.gate_open(True, {}))
        self.assertFalse(daily_sync.gate_open(True, {"HANGEOLEUM_SYNC_ENABLED": "true"}))
        self.assertTrue(daily_sync.gate_open(True, {"HANGEOLEUM_SYNC_ENABLED": "1"}))

    def test_without_gate_nothing_is_called(self):
        boom = mock.Mock(side_effect=AssertionError("네트워크를 부르면 안 됨"))
        env = {k: v for k, v in __import__("os").environ.items() if k != "HANGEOLEUM_SYNC_ENABLED"}
        with mock.patch.object(ontong_pipeline, "fetch_all", boom), \
                mock.patch.object(ontong_pipeline.urllib.request, "urlopen", boom), \
                mock.patch.dict("os.environ", env, clear=True):
            out = io.StringIO()
            with redirect_stdout(out):
                self.assertEqual(daily_sync.main(["--run"]), 0)  # --run 만 있고 환경변수 없음
                self.assertEqual(daily_sync.main([]), 0)
        self.assertIn("계획만", out.getvalue())
        boom.assert_not_called()

    def test_fetch_requires_key(self):
        with self.assertRaises(SystemExit):
            ontong_pipeline.fetch_all("")


if __name__ == "__main__":
    unittest.main(verbosity=2)
