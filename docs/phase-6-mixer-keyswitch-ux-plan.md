# Phase 6 Mixer 제스처·Keyswitch Grid·화면 공간 개선 계획

## 상태

- 상태: 완료
- 시작일: 2026-08-06
- 기준 브랜치: `feature/mac-midi-bridge-usb`
- 작업 브랜치: `feature/mixer-keyswitch-ux`

## 목표

- 실패한 OSC Lab을 제거하고 MCU Mixer와 CC Lab에 화면을 집중한다.
- 큰 제목과 본문 모드 선택기를 상단 toolbar로 합쳐 11형 iPad의 조작 영역을 넓힌다.
- MCU PAN의 L–R 범위와 현재 위치를 명확하게 표시한다.
- 기존 멀티터치 그룹 선택을 유지하면서 위/아래 방향 제스처로 그룹 Solo/Mute를 조작한다.
- CC Lab 프리셋마다 오른쪽 패널을 XY 또는 Kontakt용 Keyswitch Grid로 선택한다.
- USB 우선 및 Network fallback에서 기존 MCU/Instrument 분리를 유지한다.

## 확정 설계

### OSC와 상단 구조

- OSC 뷰·매니저·프로토콜·테스트·Xcode 참조를 제거하고 과거 Phase 4 문서는 보존한다.
- 앱 모드는 MCU Mixer와 CC Lab 두 개다.
- 큰 Navigation 제목을 제거하고 toolbar 중앙에 segmented mode picker를 배치한다.

### PAN과 Solo/Mute

- PAN 카드는 둥근 L–R 트랙, 중앙 표시 및 피드백 위치 마커를 사용한다.
- 볼륨 카드 press는 기존 단일/그룹 선택을 유지한다.
- 수직 44pt 이상이며 수직 이동이 수평보다 우세할 때 위는 Solo, 아래는 Mute 후보가 된다.
- 손을 떼면 선택된 볼륨 그룹 전체에 한 번 토글하고 중앙 복귀 시 취소한다. 좌우에는 명령을 배정하지 않는다.
- Logic의 MCU LED 피드백으로 각 카드의 Solo/Mute 상태를 표시한다.

### Keyswitch Grid

- 프리셋별 오른쪽 패널 모드는 `XY` 또는 `Keyswitch Grid`다. 기존 preset은 XY로 migration한다.
- Grid 기본 크기는 2×4, 행·열은 각각 1~4이며 최대 16개 셀 설정을 보존한다.
- 셀은 이름, 채널 1~16, optional Note 0~127, Velocity 1~127, Toggle/Key 방식을 저장한다.
- 새 셀은 Note 미지정이며 설정 전에는 MIDI를 보내지 않는다.
- Toggle은 첫 탭 Note On/다음 탭 Note Off, Key는 press Note On/release Note Off다.
- preset 전환, background, 연결 해제 및 화면 이탈 시 열린 Note를 모두 해제한다.
- Learn은 현재 iPad MIDI 입력의 다음 유효한 Note On에서 채널·Note·Velocity를 채우고 사용자가 Done으로 확정한다.

### 후속 Controller

- 이번에는 Controller 탭이나 placeholder를 만들지 않는다.
- 원형 값 표시+좌우 상대 swipe encoder와 Play/Stop/Record MCU Transport는 후속 저우선도 단계로 둔다.

## 구현 및 검증 게이트

### P0 — 정리와 레이아웃

- [x] OSC 런타임·소스·테스트 참조 제거
- [x] 두 모드 toolbar picker와 축소된 상단 여백
- [x] 전체 자동 테스트 통과

### P1 — MCU 조작

- [x] PAN L/Center/R 위치 계산 및 실제 표시
- [x] Solo/Mute MCU encode·LED feedback parse
- [x] 방향 임계값·취소·그룹 적용·한 번 실행 테스트
- [x] 실제 Logic에서 단일/그룹 Solo/Mute 및 bank reset 확인

### P2 — Keyswitch Grid

- [x] 기존 preset backward-compatible decode
- [x] XY/Grid 선택, 1~4×1~4 layout 및 숨은 셀 설정 보존
- [x] Note/Velocity 직접 입력과 현재 MIDI 입력 Learn
- [x] Toggle/Key Note lifecycle 및 stuck-note 방지 테스트
- [x] 실제 Kontakt keyswitch와 preset 전환 확인

### P3 — 회귀

- [x] M1 11형 iPad 가로 레이아웃 확인
- [x] USB 우선 MCU Mixer·CC Lab 동시 동작
- [x] USB 분리 후 Network fallback 동시 동작
- [x] 문서 결과 갱신, 단계별 커밋 및 원격 push

## 자동 검증 기록

- 2026-08-06: `generic/platform=iOS` 기기 빌드 성공 (`CODE_SIGNING_ALLOWED=NO`).
- 2026-08-06: `Logic Controller - iPad Pro 11 M1` 시뮬레이터 전체 테스트 성공.
- 2026-08-06: 연결된 11형 M1 iPad용 개발자 서명 빌드 및 앱 설치 성공. 레이아웃과 실제 MIDI 동작 확인은 P2/P3 실기 항목으로 남긴다.
- Keyswitch 검증에는 legacy preset migration, 16셀 보존, Note encode/running-status Learn parse, Toggle/Key 및 일괄 Note Off 수명주기를 포함한다.

## 실기 검증 결과와 후속 항목

- 2026-08-06: 사용자가 11형 M1 iPad에서 PAN 표시, 그룹 Solo/Mute, XY/Keyswitch 전환, Kontakt Note 제어, Toggle/Key 및 preset 동작을 정상으로 확인했다.
- 2026-08-07: 후속 Phase 7 실기 검증에서 USB 우선 및 Network fallback 연결의 MCU Mixer·CC Lab 회귀가 없음을 확인했다.
- 현재 Learn은 앱이 연결한 단일 MIDI 입력 source의 다음 Note On만 인식한다. Mac 또는 Logic에 연결된 임의의 키보드까지 자동 감시하지 않는다.
- 임의 외부 키보드 Learn은 후속 저우선도 항목으로 둔다. 구현 후보는 Mac Bridge의 독립 Learn 입력 포트 또는 Logic 내부 Thru이며, MCU/Instrument 데이터와 섞이지 않는 전용 lane을 우선 검토한다.

## 완료 조건

- OSC가 앱에서 완전히 제거되고 두 핵심 화면의 사용 영역이 증가한다.
- PAN 범위, 그룹 Solo/Mute 및 Logic 피드백이 실제 기기에서 일치한다.
- 프리셋별 XY/Keyswitch Grid 전환과 Kontakt Note 제어가 안정적으로 작동한다.
- transport 전환과 preset/lifecycle 변화에서도 stuck note나 기존 MCU/CC 회귀가 없다.
