# Phase 3 CC Lab 멀티패드·XY·프리셋 계획

## 상태

- 상태: 구현 중
- 시작일: 2026-08-06
- 브랜치: `feature/cc-lab-multipad`

## 목표

- 가로 화면 왼쪽 절반에 상하 상대 스와이프 세로 스트립 4개를 배치한다.
- 오른쪽 절반에 X/Y 상대 스와이프 패드를 배치한다.
- 6개 Assign마다 이름, MIDI 채널, CC/Pitch Bend, 감도, 가속 및 release 동작을 설정한다.
- Logic의 절대값 피드백을 `0...127`로 표시하고 XY 크로스헤어에 반영한다.
- 이름을 가진 여러 프리셋을 저장·불러오기·이름 변경·삭제한다.
- CC는 기본 Hold로 현 위치를 유지하고, 사용자가 명시적으로 켠 경우에만 지정값 Return을 제공한다.
- 악기 플러그인용 Instrument 출력에서는 상대 제스처를 앱 내부 절대값에 누적해 일반 CC `0...127`로 전송한다.

## 확정 설계

- 기본 매핑은 Ch1의 Pad 1=CC1, Pad 2=CC11, Pad 3=CC21, Pad 4=CC2, X=CC1, Y=CC11이다.
- CC는 2의 보수 상대값을 사용한다.
- Pitch Bend는 `8192±delta` 직후 `8192`를 보내 항상 중앙에서 다음 증분을 시작한다.
- Pitch Bend는 별도 Hold 설정과 무관하게 매 증분 직후 중앙으로 복귀한다.
- 현재값은 프리셋에 저장하거나 앱에서 추정하지 않고 Logic의 피드백을 우선한다.
- 피드백 전에도 상대 조작은 허용하지만 표시와 Return은 비활성화한다.
- 같은 MIDI 주소를 가진 Assign은 하나의 피드백 값을 공유한다.
- 스트립 마커와 XY 크로스헤어는 새 Logic 피드백을 받을 때 보간 없이 즉시 해당 위치로 이동한다.
- 감도, 입력 가속, Hold/Return, Return 목표·시간·곡선은 Assign별로 저장한다.
- CC Return을 명시적으로 켤 때 기본값은 목표 64, 0.5초, Ease Out이며 새 터치·프리셋 전환·연결 해제 시 취소한다.
- 프리셋 편집은 명시적 Save/Save As/Rename/Delete 방식이다.
- CC Assign은 `Controller Assignment` 상대 출력과 `Instrument` 절대 출력 중 하나를 선택한다.
- Instrument 출력은 Assign별 시작값(기본 64)에서 시작하고, 같은 MIDI 주소는 현재 세션의 누적값을 공유한다.
- CC의 기본 출력은 `Instrument`이며, 출력 설정이 없는 기존 프리셋도 로드 시 `Instrument`와 시작값 64를 적용한다.
- Logic Controller Assignment용 상대 출력은 Assign에서 사용자가 명시적으로 선택한다.
- Instrument 시작값은 `0...127` 슬라이더로 빠르게 조절하고 숫자 입력칸으로 직접 지정할 수 있다.
- XY 가속도는 축별 속도의 합이 아니라 손가락의 2D 벡터 속도 `hypot(dx, dy) / elapsed`를 사용한다.
- X/Y 값 증분에는 원래 축별 `dx`, `dy`를 그대로 사용해 손가락 좌표를 앞서가는 대각선 배율을 적용하지 않는다.
- Pitch Bend는 기존 중앙 기준 증분 동작만 사용하며 Instrument 절대 CC 출력 설정의 대상이 아니다.

## Instrument 출력 추가 목표 (2026-08-06)

- 확인된 현상: Mackie Control의 입력 포트가 `네트워크`이면 일반 악기 CC가 해당 포트에서 차단된다.
- 확인된 현상: Mackie 입력을 해제하면 악기는 CC Lab의 상대값 `1/127`을 절대값으로 읽어 Min/Max로 움직인다.
- 이번 범위: MCU 입력을 잠시 해제한 환경에서 CC Lab이 일반 악기를 자연스럽게 절대 CC로 조작하도록 한다.
- 다음 범위: MCU와 Instrument를 동시에 사용할 수 있도록 Mac 측 MIDI 입력 포트를 분리한다.

## 구현 단계

### 1차 — MIDI 송수신과 6축 UI

- [x] 채널 지정 상대 CC 및 중앙 복귀 Pitch Bend 인코딩
- [x] 일반 CC/Pitch Bend 절대 피드백 파싱과 주소별 상태
- [x] 4개 세로 스트립과 XY 상대 제스처
- [x] Assign별 편집 UI
- [ ] 실제 Logic 양방향 피드백 검증
- [x] Instrument 절대 CC 출력과 앱 내부 누적값

### 2차 — 프리셋·표시·Return

- [x] Codable 프리셋 모델과 로컬 저장소
- [x] Save/Save As/Rename/Delete 및 미저장 변경 보호
- [x] 스트립 값 마커와 XY 크로스헤어
- [x] Hold 및 시간·곡선 기반 Return 엔진
- [ ] 전체 테스트와 실제 M1 iPad 검증
- [x] README 갱신
- [ ] 상위 계획 문서 완료 기록

## 완료 조건

1. 6개 Assign이 설정된 채널과 CC/Pitch Bend로 상대 메시지를 보낸다.
2. Logic 피드백이 값 표시와 XY 크로스헤어에 반영된다.
3. 프리셋 CRUD와 재실행 복원이 정상 동작한다.
4. Return이 실제 피드백을 기준으로 동작하며 취소 조건을 지킨다.
5. 단위 테스트, 실제 M1 iPad 빌드 및 Logic 검증을 통과한다.
6. Instrument 출력에서 첫 터치는 값을 보내지 않고, 이후 증분은 시작값 또는 현재 세션 값에 누적된 절대 CC를 보낸다.

## 자동 검증 기록 (2026-08-06)

- Xcode 26.6 (`17F113`), iOS 26.5 SDK 사용
- 기존 MCU 회귀 테스트를 포함한 전체 단위 테스트 38개 통과
- 채널 지정 CC 2의 보수 및 Pitch Bend 증분 후 중앙 복귀 인코딩 통과
- CC running status와 Pitch Bend 절대 피드백 파싱 통과
- 기본 매핑, Return 곡선·목표 합계 및 프리셋 저장·재로드 통과
- 실제 11형 M1 iPad용 서명 빌드, 설치 및 실행 성공
- Instrument 절대 CC 인코딩, 누적값 상·하한 및 기존 프리셋 기본값 마이그레이션 테스트 통과
- Instrument 출력 추가 후 M1 11형 iPad 시뮬레이터 전체 회귀 테스트 통과, 실제 M1 iPad 서명 빌드 및 설치 성공
- XY 공통 2D 벡터 속도, 축별 증분 비율 및 기존 축 단독 출력 회귀 테스트 통과
- XY 벡터 속도 수정 후 실제 M1 11형 iPad 서명 빌드 및 설치 성공

## 실제 Logic 검증 대기 항목

- [ ] C01: 4개 세로 패드가 기본 CC1/11/21/2를 상대 모드로 조작한다.
- [ ] C02: XY가 기본 CC1/11을 동시에 상대 조작하며 첫 터치 값 점프가 없다.
- [ ] C03: Logic 직접 변경값이 스트립 숫자·마커와 XY 크로스헤어에 즉시 반영된다.
- [ ] C04: MIDI 채널과 CC 변경 후 해당 주소만 송수신한다.
- [ ] C05: Pitch Bend가 증분 후 매번 중앙으로 복귀하고 가능한 피드백을 표시한다.
- [ ] C06: Hold는 손을 놓은 위치를 유지하고 명시적 Return만 지정값으로 움직인다.
- [ ] C07: Return 시간·곡선, 재터치 취소 및 연결 해제 안전성이 정상이다.
- [ ] C08: 프리셋 Save/Save As/Rename/Delete와 재실행 복원이 정상이다.
- [ ] C09: Mackie 입력을 해제하고 Instrument 출력으로 설정하면 악기 CC가 Min/Max 점프 없이 연속 조작된다.
- [ ] C10: Instrument 시작값, Hold 및 Return이 앱 내부 절대값을 기준으로 동작한다.
- [ ] C11: XY의 수평·수직·대각선 이동이 손가락을 자연스럽게 따르며 대각선에서 가속 반응이 둔해지지 않는다.
