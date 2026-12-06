// 활동제공자 시연용 샘플 — 로그인 화면 '활동제공자 → 홈'(미리보기)으로 들어가면 넣어요. 서버에는 저장하지 않아요.
//  - 내가 등록한 활동 2개 (STEP 3 부트캠프 · STEP 4 채용 공고)
//  - 각 활동의 참가자 (성별 · 나이 · 지역 · 관심 직무가 고르게 섞이게, 미입력 1명 포함)
//  - STEP 4 에서 지원 완료한 사람은 제출한 자기소개서도 있어요
// 참가자 id 가 tm1~tm6 이면 샘플 팀원이라 프로필(포트폴리오)도 열려요.
import '../models/models.dart';
import '../models/program_applicant.dart';
import '../models/saved_essay.dart';

const sampleProgramPrefix = 'pg-sample-';

String _ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

List<Program> sampleProviderPrograms({required String ownerUid, required String org, DateTime? today}) {
  final t = today ?? DateTime.now();
  return [
    Program(
      id: '${sampleProgramPrefix}job',
      step: 4,
      kind: OpportunityKind.job,
      title: '2027 신입 데이터 분석가 채용',
      org: org,
      region: '경상북도 구미시',
      capacity: '2명',
      deadline: _ymd(t.add(const Duration(days: 21))),
      startDate: '',
      endDate: '',
      target: '',
      desc: '사내 데이터를 정리하고 대시보드를 만드는 업무예요. 서류 → 실무 면접 → 최종 면접 순으로 진행해요.',
      link: '',
      ownerUid: ownerUid,
      job: '데이터 분석',
      employment: '정규직',
      career: '신입',
      education: '대졸 이상',
      minGpa: 3.0,
      certificates: ['ADsP', '컴퓨터활용능력 1급'],
      skills: ['SQL', 'Python', 'Excel'],
      experiences: ['데이터 분석 프로젝트 경험'],
      portfolio: true,
    ),
    Program(
      id: '${sampleProgramPrefix}camp',
      step: 3,
      kind: OpportunityKind.bootcamp,
      title: '청년 데이터 분석 입문 부트캠프',
      org: org,
      region: '경상북도 구미시',
      capacity: '20명',
      deadline: _ymd(t.add(const Duration(days: 10))),
      startDate: _ymd(t.add(const Duration(days: 14))),
      endDate: _ymd(t.add(const Duration(days: 42))),
      target: '만 19-34세 미취업 청년',
      desc: '4주 동안 엑셀 · SQL · 파이썬 기초를 배우고 작은 분석 프로젝트를 해요.',
      link: '',
      ownerUid: ownerUid,
    ),
  ];
}

// (id, 이름, 성별, 나이, 지역, 관심 직무, 상태)
const _people = [
  ('tm1', '서연', 'female', 24, '서울특별시 강남구', '데이터 분석', ProgramApplicantStatus.done),
  ('tm6', '현우', 'male', 27, '경상북도 구미시', '백엔드 개발', ProgramApplicantStatus.applied),
  ('tm2', '민준', 'male', 22, '경기도 구리시', '마케팅·기획', ProgramApplicantStatus.added),
  ('tm3', '하은', 'female', 26, '서울특별시 구로구', '디자인·영상', ProgramApplicantStatus.done),
  ('sample-1', '지민', 'female', 31, '경상북도 구미시', '데이터 분석', ProgramApplicantStatus.applied),
  ('sample-2', '태호', 'male', 45, '대구광역시 수성구', '회계', ProgramApplicantStatus.added),
  ('sample-3', '수아', 'female', 19, '경상북도 안동시', '사무·행정', ProgramApplicantStatus.scrapped),
  ('sample-4', '준서', 'male', 29, '경기도 수원시', '데이터 분석', ProgramApplicantStatus.done),
  ('sample-5', '예린', 'female', 52, '부산광역시 해운대구', '사무·행정', ProgramApplicantStatus.applied),
  ('sample-6', '동건', 'male', 63, '경상북도 구미시', '데이터 분석', ProgramApplicantStatus.scrapped),
  ('sample-7', '유나', 'female', 23, '서울특별시 마포구', 'IT·데이터', ProgramApplicantStatus.applied),
  ('sample-8', '새싹', '', 0, '', '', ProgramApplicantStatus.added), // 내 정보를 안 채운 사람 → 미입력
];

List<ProgramApplicant> sampleProgramApplicants(Program p, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final job = p.step == 4;
  // 부트캠프는 7명만 (공고와 다르게 보이도록)
  final people = job ? _people : [for (var i = 0; i < _people.length; i++) if (i.isEven || i == 7) _people[i]];
  return [
    for (var i = 0; i < people.length; i++)
      if (people[i] case (final id, final name, final gender, final age, final region, final want, final status))
        ProgramApplicant(
          programId: p.id,
          uid: id,
          name: name,
          status: status,
          gender: gender,
          age: age,
          region: region,
          job: want,
          updatedAt: n.subtract(Duration(hours: 5 + i * 7)),
          essay: job && status == ProgramApplicantStatus.done
              ? SavedEssay(
                  id: 'sample-essay-$id',
                  createdAt: n.subtract(Duration(days: 2 + i)),
                  company: p.org,
                  job: p.title,
                  companyType: '중소기업',
                  question: '지원 동기와 입사 후 하고 싶은 일을 적어 주세요.',
                  questionKey: '지원 동기',
                  limit: 500,
                  title: '[$name] 숫자로 문제를 정리하는 사람',
                  body: '아르바이트를 하며 매출을 엑셀로 정리해 재고 낭비를 줄인 경험이 있습니다. '
                      '한걸음에서 데이터 분석 미션과 팀 프로젝트를 하며 SQL 로 데이터를 모으고 '
                      '파이썬으로 시각화하는 방법을 익혔습니다. 입사 후에는 현장의 데이터를 정리해 '
                      '누구나 볼 수 있는 대시보드를 만들고 싶습니다.',
                  opportunityId: p.id,
                )
              : null,
        ),
  ];
}
