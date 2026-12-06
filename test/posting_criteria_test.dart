// 관심기업 공고 기준(크롤링) · 러프 기준 · 지금 상황 반영 · 관심 분야 검색 · STEP 1 미션 상세 데이터 테스트
// flutter test test/posting_criteria_test.dart
import 'package:flutter_test/flutter_test.dart';

import 'package:hangeoleum/data/diagnosis_data.dart';
import 'package:hangeoleum/data/interest_groups.dart';
import 'package:hangeoleum/data/json_codec.dart';
import 'package:hangeoleum/data/mock_data.dart';
import 'package:hangeoleum/models/diagnosis_profile.dart';
import 'package:hangeoleum/models/models.dart';
import 'package:hangeoleum/models/posting_criteria.dart';
import 'package:hangeoleum/services/essay_service.dart' show essayPostingNotes;
import 'package:hangeoleum/services/readiness_ai.dart';
import 'package:hangeoleum/services/readiness_service.dart';

const _naver = PostingCriteria(
  key: '네이버__백엔드',
  company: '네이버',
  job: '백엔드',
  field: 'IT·데이터',
  fetchedAt: '2026-11-30',
  postingCount: 6,
  detailCount: 5,
  education: EduLevel.univ,
  minGpa: 3.4,
  minEnglish: 750,
  portfolioRate: 0.67,
  teamworkRate: 0.8,
  skills: ['Java', 'Spring', 'Docker', '백엔드/서버개발'],
  certificates: ['정보처리기사'],
  careers: ['신입', '경력무관'],
);

const _diag = DiagnosisProfile({
  'current_status': '이력서나 포트폴리오를 준비하며 취업 준비 중이에요.',
  'interest': 'IT·데이터',
  'company_preference': '대기업',
  'target_clarity': '목표 기업과 직무 모두 있어요',
  'target_company_name': '네이버',
  'target_job_name': '백엔드 개발',
});

ReadinessResult _eval(DiagnosisProfile d, {PostingCriteria? posting, AppUser user = mockUser}) =>
    ReadinessService.evaluate(
      user: user,
      diagnosis: d,
      records: mockRecords,
      acceptedTeams: const [],
      doneTeamIds: const {},
      posting: posting,
    );

void main() {
  group('문서 id · 회사 맞추기', () {
    test('criteriaKey 는 크롤러(upload_to_firestore.py)와 같은 규칙', () {
      expect(criteriaKey('네이버(주)', '백엔드 개발'), '네이버__백엔드개발');
      expect(criteriaKey('㈜ 카카오'), '카카오__');
      expect(criteriaKey('Toss', 'UI/UX'), 'toss__uiux');
    });

    test('관심기업·희망 직무에 맞는 기준 고르기', () {
      const all = [
        PostingCriteria(key: 'a', company: '네이버', postingCount: 10),
        _naver,
        PostingCriteria(key: 'c', company: '카카오', job: '데이터', postingCount: 3),
      ];
      expect(matchCriteria(all, company: '네이버(주)', job: '백엔드 개발')?.key, '네이버__백엔드');
      expect(matchCriteria(all, company: '네이버', job: '디자인')?.key, 'a'); // 직무가 안 맞으면 회사 전체
      expect(matchCriteria(all, company: '삼성전자', job: '백엔드'), isNull); // → 러프 기준
      expect(matchCriteria(all, company: null), isNull);
    });

    test('회원 학력 → 학력 단계', () {
      expect(eduLevelOfUser('대졸 예정'), EduLevel.univ);
      expect(eduLevelOfUser('대학 재학'), EduLevel.high);
      expect(eduLevelOfUser('대학교 졸업'), EduLevel.univ);
      expect(eduLevelOfUser('고교 졸업'), EduLevel.high);
      expect(eduLevelOfUser('고졸 미만'), EduLevel.none);
      expect(eduLevelOfUser('석·박사'), EduLevel.graduate);
      expect(eduLevelOfUser('기타'), isNull);
    });
  });

  group('1. 관심기업 공고를 가져온 경우', () {
    test('학점·어학 목표가 공고 값으로 바뀌고 기준이 공고로 표시된다', () {
      final r = _eval(_diag, posting: _naver);
      expect(r.target.fromPosting, isTrue);
      expect(r.target.gpa45, 3.4);
      expect(r.target.toeicCutoff, 750);
      expect(r.target.toeic, 850); // 러프 목표(850)와 공고 커트라인+100 중 큰 값
      expect(r.target.basisLabel, contains('네이버 백엔드 공고 6건'));
    });

    test('공고가 보는 항목은 비중이 오르고, 언급하지 않는 항목은 내려간다', () {
      final rough = _eval(_diag);
      const noEnglish = PostingCriteria(key: 'k', company: '네이버', postingCount: 4, detailCount: 4);
      final r = _eval(_diag, posting: noEnglish);
      double w(ReadinessResult x, ReadinessArea a) => x.area(a).weight;
      expect(w(r, ReadinessArea.language), lessThan(w(rough, ReadinessArea.language)));
      expect(w(r, ReadinessArea.certificate), lessThan(w(rough, ReadinessArea.certificate)));
      // 포트폴리오를 많이 언급하면 포트폴리오 비중이 오름
      expect(w(_eval(_diag, posting: _naver), ReadinessArea.portfolio), greaterThan(w(rough, ReadinessArea.portfolio)));
      // 본문을 못 읽은 공고면 비중은 러프 그대로
      const imageOnly = PostingCriteria(key: 'i', company: '네이버', postingCount: 3);
      expect(w(_eval(_diag, posting: imageOnly), ReadinessArea.language), closeTo(w(rough, ReadinessArea.language), 1e-9));
    });

    test('공고에 나온 기술 중 기록에 없는 것을 알려 주고, 공고 자격증을 추천한다', () {
      final r = _eval(_diag, posting: _naver);
      final job = r.area(ReadinessArea.jobSkill);
      expect(job.gaps.join(), contains('Spring'));
      expect(job.gaps.join(), isNot(contains('백엔드/서버개발'))); // 직무 분류 태그는 기술로 안 봄
      expect(r.area(ReadinessArea.certificate).nextAction, contains('정보처리기사'));
    });

    test('학력 미달은 점수와 따로 "지원 자격"으로 알려 준다', () {
      final highSchool = mockUser.copyWith(education: '고교 졸업');
      final r = _eval(_diag, posting: _naver, user: highSchool);
      expect(r.hasBlocker, isTrue);
      expect(r.levelLabel, '지원 자격 확인 필요');
      // 같은 사람 러프 기준이면 지원 자격 안내 없음
      expect(_eval(_diag, user: highSchool).eligibility, isEmpty);
      // 공고가 1건뿐이면 참고용이라고 알려 줌
      const thin = PostingCriteria(key: 't', company: '네이버', postingCount: 1, detailCount: 1);
      expect(_eval(_diag, posting: thin).eligibility.join(), contains('참고용'));
    });

    test('AI 프롬프트에 공고 기준 블록이 들어간다', () {
      final input = ReadinessInput(
        user: mockUser,
        diagnosis: _diag,
        records: mockRecords,
        acceptedTeams: const [],
        doneTeamIds: const {},
        posting: _naver,
      );
      final prompt = BazeReadinessJudge.userPrompt(input, input.ruleResult());
      expect(prompt, contains('[공고 기준]'));
      expect(prompt, contains('관심기업 실제 공고'));
      expect(prompt, contains('정보처리기사'));
      // 공고 기준이 바뀌면 AI 를 다시 부름
      final other = ReadinessInput(
        user: mockUser,
        diagnosis: _diag,
        records: mockRecords,
        acceptedTeams: const [],
        doneTeamIds: const {},
      );
      expect(input.signature, isNot(other.signature));
    });
  });

  group('2. 공고를 못 가져온 경우 (러프 기준)', () {
    test('기업 유형 × 관심 분야 기준값을 쓰고 프롬프트에 러프 기준이라고 적는다', () {
      final r = _eval(_diag);
      expect(r.target.fromPosting, isFalse);
      expect(r.target.gpa45, ReadinessService.companyTargets['대기업']!.$1);
      expect(r.eligibility, isEmpty);
      expect(r.target.basisLabel, startsWith('러프 기준'));
      final input = ReadinessInput(
        user: mockUser,
        diagnosis: _diag,
        records: mockRecords,
        acceptedTeams: const [],
        doneTeamIds: const {},
      );
      final prompt = BazeReadinessJudge.userPrompt(input, input.ruleResult());
      expect(prompt, contains('러프 기준'));
      expect(prompt, isNot(contains('[공고 기준]')));
    });
  });

  group('지금 상황 반영', () {
    test('점수는 그대로, 생활 리듬 단계·하루 10분이면 "지금 할 일"만 작게', () {
      final ready = _eval(_diag);
      final rhythm = _eval(DiagnosisProfile({..._diag.answers, 'current_status': stageAnswers[UserStage.rhythm]!}));
      final tenMin = _eval(DiagnosisProfile({..._diag.answers, 'time_commitment': '10분 정도'}));
      expect(rhythm.score, ready.score);
      expect(tenMin.score, ready.score);
      expect(rhythm.area(ReadinessArea.jobSkill).nextAction, contains('영상 하나 보기'));
      expect(ready.area(ReadinessArea.jobSkill).nextAction, isNot(contains('영상 하나 보기')));
      expect(tenMin.area(ReadinessArea.portfolio).nextAction, '오늘 한 일 한 줄 기록하기');
    });
  });

  group('관심 분야 → 준비도 묶음', () {
    test('진단 관심 분야(kInterestFields)는 모두 묶음이 있고, 예전 이름도 그대로 쓴다', () {
      for (final f in kInterestFields) {
        expect(interestGroupOf(f), isNotNull, reason: f);
      }
      expect(interestGroupOf('IT/개발/데이터'), 'IT·데이터');
      expect(interestGroupOf('디자인'), '디자인·영상');
      expect(interestGroupOf('재무/회계'), '사무·행정');
      expect(interestGroupOf('반도체/디스플레이'), '기타');
      expect(interestGroupOf('IT·데이터'), 'IT·데이터');
      expect(interestGroupOf('목록에 없는 것'), '기타');
      expect(interestGroupOf(interestUnknown), isNull);
      expect(interestKeywords('재무/회계'), contains('회계'));
    });

    test('세부 분야를 골라도 준비도는 묶음 기준표로 계산하고, 세부 낱말로 직무 기록을 찾는다', () {
      const d = DiagnosisProfile({'interest': '재무/회계', 'company_preference': '대기업'});
      expect(d.interestGroup, '사무·행정');
      expect(visibleQuestions(d.answers).map((q) => q.slotKey), contains('target_clarity'));
      final r = _eval(d);
      expect(r.target.field, '사무·행정');
      expect(r.target.interestName, '재무/회계');
      expect(DiagnosisProfile.fallback(interests: ['IT/개발/데이터']).interestGroup, 'IT·데이터');
    });
  });

  group('크롤링 공고 카드', () {
    test('크롤링 공고 → STEP 4 카드 (마감 지난 공고는 빠짐, 상시는 상시)', () {
      final now = DateTime(2026, 11, 30);
      final o = jobPostingFromJson('saramin_1', {
        'source': '사람인',
        'company': '네이버',
        'corp': '네이버(주)',
        'title': '백엔드 신입',
        'url': 'https://www.saramin.co.kr/zf_user/jobs/relay/view?rec_idx=1',
        'region': '경기',
        'career': '신입',
        'employment': '정규직',
        'education': '대졸 이상',
        'sectors': ['백엔드/서버개발'],
        'deadline': '2026-12-15',
        'requirements': {
          'english': {'exam': 'TOEIC', 'score': '700', 'toeic': 700, 'required': true},
          'certificates': ['정보처리기사'],
          'skills': ['Java'],
        },
      }, now: now)!;
      expect(o.step, 4);
      expect(o.dday, 15);
      expect(o.isCrawled, isTrue);
      expect(o.requirements, contains('어학: TOEIC 700 이상'));
      expect(ProgramDetail.fromOpportunity(o).linkUrl, o.url);
      expect(jobPostingFromJson('x', {'title': 'a', 'deadline': '2026-11-01'}, now: now), isNull);
      expect(jobPostingFromJson('y', {'title': 'b'}, now: now)!.ddayLabel, '상시');
    });
  });

  group('관련 경험 (공고가 원하는 경험)', () {
    final c = PostingCriteria.fromJson({
      'key': 'k',
      'company': '테스트',
      'postingCount': 3,
      'experiences': ['Python 을 활용한 데이터 분석 경험', '관련 직무 인턴 경험'],
      'experienceRates': {'인턴': 0.67, '프로젝트': 0.33},
    });

    test('서버 문서에서 읽고, 예전 문서(필드 없음)는 비어 있다', () {
      expect(c.experiences, hasLength(2));
      expect(c.experienceRateLabel, '인턴 67% · 프로젝트 33%');
      expect(PostingCriteria.fromJson(c.toJson()).experienceRates['인턴'], 0.67);
      final old = PostingCriteria.fromJson({'key': 'o', 'company': '예전', 'postingCount': 2});
      expect(old.experiences, isEmpty);
      expect(old.experienceRates, isEmpty);
    });

    test('준비도 AI 프롬프트 · 자기소개서 AI 에 관련 경험이 들어간다', () {
      final lines = BazeReadinessJudge.postingLines(c, const []);
      expect(lines, contains('공고가 원하는 관련 경험: Python 을 활용한 데이터 분석 경험, 관련 직무 인턴 경험'));
      expect(lines, contains('인턴 67%'));
      final notes = essayPostingNotes(c);
      expect(notes.join('\n'), contains('관련 직무 인턴 경험'));
      expect(essayPostingNotes(null), isEmpty);
    });

    test('채용 공고 카드 요건에 관련 경험 한 줄', () {
      final o = jobPostingFromJson('p1', {
        'title': '데이터 분석',
        'requirements': {'experiences': ['인턴 경험', '프로젝트 경험']},
      }, now: DateTime(2026, 12, 6))!;
      expect(o.requirements, contains('관련 경험: 인턴 경험 / 프로젝트 경험'));
    });
  });
}
