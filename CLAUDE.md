# RouteLine

## 개요·기술 스택
- 러너·사이클리스트용 훈련 분석 앱(내비게이션 없음). 번들 ID `com.addvalue.routeline`, 팀 A7QB8PT33N
- SwiftUI, iOS 17+, SwiftData(Activity, Gear), @Observable(ImportCoordinator, WellnessStore), Swift Charts, MapKit, HealthKit(읽기 전용)
- 폴더 동기화 그룹(objectVersion 77): 파일만 만들면 프로젝트에 포함됨. UI 문자열은 영어

## 폴더 구조
```
RouteLine/
  App/        앱 진입점, 탭 구성
  Models/     Activity·Gear(SwiftData), Sample, Profile(UserDefaults 임계값)
  Import/     FIT·GPX 파서, gzip, HealthKit, ImportCoordinator(중복 제거·코스 묶기)
  Analysis/   지표 계산(TSS·NP·CP/W′·VDOT·GAP·PMC·ACWR·Readiness·코스 매칭), 설명 문구
  Views/      Today, Activities, Detail, Trends, Heatmap, Settings, Gear, 공유 카드, PeriodBar
    Analysis/ 심층 분석 허브(비교·기록·지구력·회복·습관·지도·레이스)
RouteLine.entitlements  HealthKit
```

## 규칙
- 오프라인 우선: 모든 데이터·계산은 기기 안. 서버·계정·외부 API 없음(추가 시 처리방침 갱신)
- HealthKit은 읽기 전용. 공유 카드에 지도·위치를 넣지 않음
- 추정치(FTP, VO2max, CP)는 추정임을 표시. 의학적 판단 표현 금지
- 무거운 계산은 Task.detached에서 ActivityDraft로 만든 뒤 메인에서 모델에 반영

## 명령어
- 스킴·타깃: `RouteLine`
```bash
xcodebuild -project RouteLine.xcodeproj -scheme RouteLine -destination 'generic/platform=iOS Simulator' -quiet CODE_SIGNING_ALLOWED=NO build
```

## 빌드 넘버 / 배포 규칙

- TestFlight 업로드 또는 App Store 심사 신청 시를 제외하고는 빌드 넘버(CFBundleVersion / CURRENT_PROJECT_VERSION)를 올리지 않는다.
- 일반 작업 후에는 빌드 넘버를 그대로 둔 채 GitHub에 푸시하고 아이폰에 설치한다.
