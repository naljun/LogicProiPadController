# Phase 7 MCU 플러그인 파라미터 Controller 계획

## 상태

- 상태: 완료
- 시작일: 2026-08-06
- 기준 브랜치: `feature/mixer-keyswitch-ux`
- 작업 브랜치: `feature/mcu-plugin-controller`

## 목표

- 앱에 세 번째 `Controller` 화면을 추가한다.
- 선택 트랙의 Insert 1~8을 앱에서 선택하고 Logic의 MCU Plug-in Edit 파라미터를 자동 추적한다.
- 8개 V-Pot을 1행으로 표시하고 상하 상대 드래그로 조작한다.
- 파라미터 이름·값·ring 피드백을 표시하고 별도 Push 버튼으로 기본값 또는 이진값을 조작한다.
- Controller를 떠날 때 PAN 모드로 복귀해 기존 MCU Mixer와 충돌하지 않는다.

## 확정 범위

- Insert 효과만 지원한다. Instrument와 Channel EQ 전용 모드는 후속 범위다.
- 파라미터 순서는 Logic이 제공하는 8개 단위 페이지를 그대로 사용한다.
- 사용자 MIDI Learn, 재배치, 즐겨찾기 페이지는 포함하지 않는다.
- Controller 안에서 이전/다음 트랙, Insert, 파라미터 페이지를 이동한다.

## 구현 게이트

### P0 — 프로토콜과 상태

- [x] 범용 V-Pot 회전·Push 및 Assignment/Cursor 버튼 인코딩
- [x] Mixer/Controller LCD·ring 수신 상태 격리
- [x] 결정적인 Insert 목록 진입과 PAN 복귀 시퀀스
- [x] 프로토콜·상태·시퀀스 단위 테스트

### P1 — Controller UI

- [x] 세 번째 Controller 탭과 1행 8노브
- [x] 상하 상대 드래그, 독립 Sensitivity/Acceleration, 별도 Push
- [x] Insert 선택, Page/Insert/Track 이동, Name/Value
- [x] 연결 종료·background·화면 이탈 안전 처리

### P2 — 검증

- [x] M1 11형 iPad 시뮬레이터 전체 테스트
- [x] 실제 M1 iPad 서명 빌드 및 설치
- [x] Logic에서 Insert 이름과 서드파티 EQ/Compressor 파라미터 확인
- [x] Controller 이탈 후 MCU PAN·볼륨 회귀 확인
- [x] USB 우선과 Network fallback 실기 확인
- [x] 문서 갱신, 단계별 커밋 및 원격 push

## 완료 조건

- 선택 트랙과 Insert를 앱에서 이동하고 8개 파라미터를 상대 조작할 수 있다.
- Logic LCD와 V-Pot ring 피드백이 Controller 카드에 반영된다.
- Controller와 MCU Mixer 사이를 이동해도 플러그인 값과 PAN이 서로 잘못 조작되지 않는다.

## 자동 검증 기록

- 2026-08-06: M1 11형 iPad 시뮬레이터 전체 테스트 통과.
- V-Pot·Push·Assignment·Cursor 인코딩, Insert/Track 전환 순서, LCD/ring 상태와 Mixer/Controller 수신 격리를 단위 테스트로 확인했다.
- 2026-08-06: 연결된 M1 iPad 대상 서명 빌드 및 앱 설치 성공.
- 2026-08-07: 실제 Logic에서 Insert 및 플러그인 파라미터 조작, MCU Mixer 복귀, USB와 Network 연결 동작을 확인했다.
