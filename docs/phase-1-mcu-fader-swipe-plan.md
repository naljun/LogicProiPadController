# Phase 1 MCU 페이더 선택·상대 스와이프 계획

## 1. 작업 상태

- 상태: 진행 중
- 시작일: 2026-08-05
- 브랜치: `feature/mcu-fader-swipe`
- 대상 기기: 11형 iPad Pro 3세대(M1)
- 대상 Mac 앱: Logic Pro 12.3
- 연결 방식: Wi-Fi Network MIDI

## 2. 목표

Logic Pro에 Mackie Control로 등록되는 8채널 믹서 프로토타입을 만든다. 사용자는 먼저 채널 카드를 선택하고, 화면 하단의 공용 패드를 좌우로 스와이프해 기존 Logic 값에서 상대적으로 볼륨을 조절한다.

핵심 조작 규칙은 Phase 0과 같다.

1. 첫 접촉 위치는 값으로 사용하지 않는다.
2. 오른쪽 이동은 증가, 왼쪽 이동은 감소다.
3. 이동 거리와 속도로 상대 변화량을 만든다.
4. Logic이 보낸 최신 14비트 값을 기준으로 변화량을 더한다.
5. 손을 떼거나 입력이 취소되면 즉시 전송을 끝낸다.

## 3. 구현 범위

- 기존 CC Lab과 MCU Mixer 모드 전환
- 8개 채널 카드 선택
- 공용 하단 가로 상대 스와이프 패드
- MCU 채널 1~8 Pitch Bend 송수신
- MCU fader touch-on/touch-off
- Bank Left/Right
- MCU LCD SysEx 기반 트랙 이름과 값 문자열 표시
- Network MIDI 입력과 출력 상태 표시
- 최근 MCU 송수신 진단 표시

다음 항목은 이번 작업에서 제외한다.

- Mute/Solo
- 채널 Select 명령
- Pan, Send, EQ, 플러그인 파라미터
- Transport
- 자동 재연결
- macOS 브리지
- MCU 자동 검색 및 장치 핸드셰이크

## 4. 프로토콜 규칙

- 페이더 1~8은 MIDI 채널 1~8의 Pitch Bend를 사용한다.
- 페이더 값 범위는 `0...16383`이다.
- touch note는 `0x68...0x6F`이며 접촉은 velocity 127, 해제는 velocity 0이다.
- Bank Left/Right note는 각각 `0x2E`, `0x2F`이며 press와 release를 연속 전송한다.
- LCD 메시지는 `F0 00 00 66 14 12 <offset> <ASCII...> F7`만 처리한다.
- LCD는 56자 두 줄로 유지하며 슬롯마다 7자씩 나눈다.
- 수신 메시지는 앱 상태만 갱신하고 다시 전송하지 않는다.
- Logic 피드백이 없는 채널은 조작하지 않는다.
- Bank 이동 직후 기존 채널 상태를 지우고 새 피드백을 기다린다.

## 5. 자동 검증

- [x] 기존 Phase 0 테스트 전체 통과
- [x] 세로·가로 상대 제스처의 최초 접촉 무전송
- [x] 가로 오른쪽 증가 및 왼쪽 감소
- [x] 속도 감도와 remainder 누적
- [x] 채널 1·8 Pitch Bend와 0·8192·16383 경계값
- [x] 상대 delta 적용 후 범위 제한
- [x] touch 및 bank 메시지 바이트
- [x] 분할된 LCD SysEx와 8개 슬롯 문자열 파싱
- [x] 피드백 전 조작 차단
- [x] 수신 피드백의 재전송 방지

자동 검증 결과 (2026-08-05):

- Xcode 26.6, iOS 26.5 Simulator 사용
- 11형 iPad Pro 3세대(M1) 시뮬레이터 빌드 성공
- 기존 10개와 신규 11개를 합한 단위 테스트 21개 통과
- 가로 화면에서 8개 카드, Bank 버튼, 공용 상대 스와이프 패드 레이아웃 확인
- 실제 11형 iPad Pro 3세대(M1) 대상 자동 서명 빌드, 설치 및 앱 실행 성공
- 실제 iPad 앱에서 `MCU Network MIDI Bidirectional` 상태 확인

### 실제 기기 크래시 수정

- Logic의 MCU 피드백 수신 중 앱 강제 종료 2회 발생
- 실제 iPad crash log에서 Core MIDI 수신 콜백의 `EXC_BAD_ACCESS` 확인
- 원인: 로컬로 복사한 첫 `MIDIPacket`을 기준으로 다음 패킷 주소를 계산함
- 수정: 원본 `MIDIPacketList` 메모리를 기준으로 각 패킷을 순회하도록 변경
- 다중 패킷을 하나의 목록에서 추출하는 회귀 테스트 추가
- 수정 후 전체 단위 테스트 21개 통과

## 6. 실제 Logic 검증

| ID | 검증 항목 | 통과 기준 | 결과 | 관찰값/메모 |
|---|---|---|---|---|
| M01 | 초기 피드백 | 8개 트랙 이름과 페이더 위치 표시 | 대기 | |
| M02 | 선택 안전 | 서로 다른 카드 20회 선택 시 값 변화 없음 | 대기 | |
| M03 | 이동 방향 | 오른쪽 증가, 왼쪽 감소 각 10회 | 대기 | |
| M04 | 값 워프 방지 | 패드의 서로 다른 위치 20회 접촉 시 값 변화 없음 | 대기 | |
| M05 | 미세 조절 | 0.5dB 이하 변화 5회 연속 가능 | 대기 | |
| M06 | 속도 감도 | 같은 거리에서 빠른 이동이 더 큰 변화 | 대기 | |
| M07 | Logic 피드백 | Logic 조작과 자동화 재생이 앱에 반영 | 대기 | |
| M08 | Touch 자동화 | 접촉 중 기록되고 해제 후 기록 중단 | 대기 | |
| M09 | Bank 이동 | 새 8채널의 이름과 값 갱신 | 대기 | |
| M10 | 연결 안정성 | 활성 상태 30분 동안 해제·점프·루프 없음 | 대기 | |
| M11 | 백그라운드 안전 | 전송 종료 및 Network MIDI 안전 해제 | 대기 | |

## 7. Logic 설정

1. iPad와 Mac의 Network MIDI 세션을 연결한다.
2. Logic Pro에서 `Control Surfaces > Setup`을 연다.
3. `New > Install`에서 Mackie Control을 추가한다.
4. 장치의 MIDI Input과 Output을 Network MIDI 포트로 지정한다.
5. 기존 CC20 Controller Assignment는 MCU 검증에 사용하지 않는다.

## 8. 완료 조건

- 자동 테스트가 모두 통과한다.
- 실제 Logic 검증 M01~M11이 모두 통과한다.
- 연결 및 설정 절차를 README에 기록한다.
- 주 개발 계획의 현재 작업 상태와 결과를 갱신한다.
- 변경을 feature 브랜치에 커밋하고 원격에 push한다.
