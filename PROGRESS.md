# PROGRESS — RouteLine

> 앱 규칙 원본(평소 읽지 않음, 앱 고유 제약이 필요할 때만): `/Volumes/Data/Project/_backup/app-claude-md/RouteLine.md`

## 현재 상태
- MVP + 기간 선택 + 심층 분석 25종(A~G) 구현, 빌드 통과. 2026-11-27 최신 빌드 iPhone 16 Pro에 설치·실행(화면 확인은 사용자 대기)
- 심층 분석: Trends 상단 "Deep analysis" → 비교·기록·지구력·회복·습관·지도·레이스·장비. 상세 화면에 오르막·피로 시점·속도/심박 색 지도
- 미검증: 실제 데이터로 화면·계산 확인, HealthKit 권한 흐름, 대용량 성능
- origin(outinletter/routeline) main에 푸시됨. 이후 변경(테마 외)은 미커밋

## 다음 할 일
- [ ] 1.1 심사 제출: ASC에 버전 1.1 초안 저장됨(빌드 2, 새로운 기능, 심사 메모 2~6, 승인 후 자동 출시). 실기기 녹화 영상 첨부 → 메모에 1번(파일명) 추가 → 키워드 중복 수정 여부 결정 → 제출
- [ ] 1.1 분석 추가분 화면 확인(랩·인터벌 표, 구간 선택, Training load 화면, 파워 프로필, 임계 속도, HRV 밴드) (커밋·푸시 8fe1f58, TestFlight 1.1 업로드됨) (Views/ActivityDetailView.swift, Views/Analysis/LoadStatsView.swift)
- [ ] 1.1 남은 항목: 러닝 역학·좌우 밸런스(Sample 확장, HealthKit 권한), HRR·VO2max 추세, 내구성 분석
- [ ] 실기기 설치 후 가져오기와 분석 화면 확인 (Import/, Views/Analysis/)
- [ ] 기존 기록은 Settings → Recalculate 해야 aerobicOutput·avgTemp가 채워짐(안내 문구 필요 여부 결정)
- [ ] 수천 건 성능 점검: 중복 검사·코스 매칭 O(n²), PR 타임라인·탐험 계산 (ImportCoordinator, CourseMatcher, Analytics)
- [ ] 워크아웃 만들기·내보내기, 위젯·워치, Garmin/Wahoo API
- [ ] 한국어 현지화(String Catalog)

## 주의사항 / 결정된 사항
- ASC 앱 ID 6840080366. 스크린샷 슬롯은 6.3형(1206x2622)만 받음 → screenshots-6.3/ 사용
- 이름: 앱 RouteLine(홈 화면), ASC 이름 "RouteLine: Ride & Run". git origin은 outinletter/routeline.git. 옛 번들 com.addvalue.ridgeline App ID는 개발자 포털에 남아 있음
- 내비게이션·경로 작성·공개 소셜 피드·전체 사용자 히트맵·글로벌 리더보드는 제외
- 기본 분석은 무료 유지 원칙
- 중복 판정: 같은 종목 + 시작 2분 이내
- 프로필 변경·새 지표 추가 후에는 Settings의 Recalculate 필요
- 지역명 표시만 네트워크 사용(CLGeocoder, 사용자가 버튼을 눌러야 함). 나머지는 전부 기기 내
- 기온: FIT record 13번 필드, GPX atemp, HealthKit 날씨 메타데이터. 실내·폰 기록엔 없음
- 샘플 코스: Resources/SampleCourses.json = 행안부 자전거길DB 좌표. kind "short"(한강 왕복 5개: 라이딩 3·러닝 2) + "long"(국토종주 등 8km 이상 구간 76개, 80m 간격). 생성 스크립트는 세션 스크래치(chunks.py·bundle.py), 재생성 시 CSV는 cp949. 출처 표기 필수
- 샘플 일정: 2년, 화·목 러닝, 수 짧은 라이딩, 토 장거리(겨울·회복주는 한강), 일 러닝. 5초 간격 저장(분석은 1Hz로 재표본). 심박·파워·고도 합성
- 공식 코스 후보(2026-11-27 조사): 행안부 자전거길DB(data.go.kr 3038533, 이용허락 제한 없음, 한강종주 좌표) 사용 가능. 서울 둘레길 선형(15125790)은 공공누리 4유형(상업·변경 금지)이라 앱 사용 불가
- 외부 샘플: SampleGPX/(110개, 2초 간격, 파워·심박·고도 합성)는 앱 번들에 넣지 않고 Settings Import로 가져옴. 서울 둘레길 데이터(OA-11986)는 JSON·CSV에 실제 선형 좌표가 없음(경계상자·대표점뿐), 자전거길 안내지도는 PDF 그림, 수자원공사 코스는 좌표 없음 → 경로로 못 씀
- 샘플 데이터: Import/SampleData.swift, source "Sample"·uid "sample-…"로 구분, Settings에서 추가/삭제. 출시 전 숨길지 결정 필요
- 레이아웃 규칙: 지표 타일은 `metricColumns`(adaptive), 폼 입력은 `NumberField`/LabeledContent, 고정 폭 frame 금지, 카드 기간 표시는 subtitle
- pbxproj는 직접 작성(objectVersion 77). 타입 체크 시간 초과 시 View 본문을 함수로 쪼갤 것

## 최근 세션 로그
- 2026-12-11 — 1.0 판매 중 확인, 1.1 버전 초안 작성·저장 / 녹화 영상 받은 뒤 제출
- 2026-12-11 — 남은 옛 이름 정리(git origin 주소, 로컬 SampleGPX creator) / 개발자 포털의 옛 App ID만 남음
- 2026-12-11 — Wahoo FIT 파일의 경로 반영 검증(좌표 일치, 간소화 오차 최대 22m), 히트맵 선 대비 개선(경로 10개 이하 100%·50개 이하 80%·그 이상 60%, 굵게; 빌드 통과), iPhone 설치·실행, TestFlight 1.1(2) 업로드 / 화면 확인 남음
- 2026-11-29 — 1.1 분석 추가: 랩·하드 에포트 표+차트 구간 선택·지도 강조, Training load(달력·monotony·strain·ramp·80/20), 파워 프로필·체질, 러닝 임계 속도, HRV·안정심박 정상 범위 밴드. 기기 설치, 1.1로 올려 푸시·TestFlight 업로드 / 화면 확인 남음
- 2026-11-28 — 의료 기기 아님 신고 후 RouteLine 1.0(1) 심사 제출 완료 / 심사 결과 대기, 변경분 미커밋
- 2026-11-28 — ASC 메타데이터·스크린샷 5장·심사 연락처·메모·빌드 선택·카테고리·콘텐츠 권한·연령 등급(9+)·가격(무료)·사용 가능 국가·개인정보 답변 입력 / 심사 제출만 남음
- 2026-11-28 — RidgeLine→RouteLine 전면 변경(폴더·프로젝트·번들 com.addvalue.routeline·처리방침 routeline.html·GitHub repo), ASC 앱 "RouteLine: Ride & Run" 생성(RouteLine 단독명은 사용 중), 빌드 업로드 / 메타데이터·스크린샷 입력·심사 제출 남음
- 2026-11-27 — 심사 준비: 처리방침 routeline.html 게시(200), 설정 About에 링크·의료 면책, PrivacyInfo.xcprivacy, 스크린샷 5장·메타데이터 초안. 업로드는 ASC 앱 레코드 없음으로 실패 / 앱 생성 승인 대기
- 2026-11-27 — TestFlight 업로드 시도: archive 성공, 업로드 실패(ASC에 앱 레코드 없음 missingApp) / 사용자 앱 등록 대기
- 2026-11-27 — 아이콘 배경 G6 그래파이트 그라데이션(6B7280→0B0F17) 적용·푸시, 기기 설치 / 홈 화면 확인 대기
