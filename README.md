# Logic Pro iPad Controller

Logic Pro의 현재 값을 덮어쓰지 않고 손가락 이동량만 전송하는 iPad용 상대식 MIDI 컨트롤러다.

## 현재 구현 범위

- iPadOS 17 이상
- 단일 수직 상대식 페이더
- 터치 시작 시 MIDI 무전송
- 이동 속도 기반 감도 프로필 3종
- Core MIDI 출력 대상 선택
- Wi-Fi Network MIDI 세션과 Mac 연결 상태 표시
- 앱 백그라운드 진입 시 Network MIDI 전송 중지
- CC20 상대값 송신 및 진단값 표시
- MCU 8채널 페이더 값과 LCD 트랙 이름 수신
- 채널 선택 후 공용 하단 패드의 좌우 상대 스와이프
- MCU fader touch와 Bank Left/Right
- MCU PAN 상대 스와이프와 V-Pot ring 피드백
- 같은 종류의 PAN 또는 볼륨 다중 선택·그룹 상대 조작
- CC Lab 4개 세로 상대 패드와 상대 XY 패드
- MIDI 채널별 CC/Pitch Bend Assign, Logic 절대 피드백 및 프리셋
- CC Hold/Return과 XY 크로스헤어
- Logic OSC 전환 검증용 1채널 상대 볼륨 Lab

## CC Lab 연결

1. Mac과 iPad를 같은 Wi-Fi 네트워크에 연결한다.
2. iPad에서 앱을 실행하고 로컬 네트워크 접근을 허용한다.
3. Mac의 Audio MIDI Setup에서 MIDI Network Setup을 열고 iPad 세션에 연결한다.
4. 앱에서 `Network MIDI`가 연결 상태인지 확인한다.
5. 앱의 `MIDI Output`에서 Network Session 대상을 선택한다.
6. Logic Pro에서 조절할 채널 Volume의 Controller Assignment 학습을 시작한다.
7. 앱 페이더를 움직여 CC20을 학습시킨다.
8. Expert View에서 입력값 모드를 `Relative`, 입력 형식을 2의 보수로 설정한다.
9. 위로 움직일 때 증가하고 아래로 움직일 때 감소하는지 확인한다.

상세한 실제 기기 검증 절차와 결과는 [Phase 0 Logic 검증 계획](docs/phase-0-logic-validation-plan.md)에 기록한다.

현재 상대값 인코딩은 2의 보수 방식이다. 양수 `1...63`, 음수 `127...65`를 사용한다.

## MCU Mixer 연결

1. Mac과 iPad의 Network MIDI 세션을 연결한다.
2. 앱에서 `MCU Mixer`를 선택하고 상태가 `Bidirectional`인지 확인한다.
3. Logic Pro에서 `Control Surfaces > Setup`을 연다.
4. `New > Install`에서 `Mackie Control`을 찾아 수동으로 추가한다.
5. 추가한 장치의 MIDI Input과 MIDI Output을 모두 연결된 Network MIDI 포트로 지정한다.
6. 앱의 8개 카드에 Logic 트랙 이름과 페이더 위치가 표시될 때까지 기다린다.
7. 조절할 채널 카드를 선택한다. Logic에서도 같은 트랙이 선택된다.
8. 하단 패드를 좌우로 스와이프한다.
9. Bank Left/Right로 다음 또는 이전 8채널을 불러온다.

MCU Mixer에서는 Controller Assignment를 학습하지 않는다. Network MIDI를 다시 연결한 경우에도 기존 Mackie Control 장치를 그대로 사용한다. Logic 피드백이 오기 전에는 값 워프를 막기 위해 스와이프 조작이 비활성화된다.

상세 구현 범위와 실제 기기 검증 항목은 [Phase 1 MCU 페이더 선택·상대 스와이프 계획](docs/phase-1-mcu-fader-swipe-plan.md)에 기록한다.

PAN·그룹 컨트롤의 구현 범위와 검증 항목은 [Phase 2 PAN·그룹 상대 컨트롤 계획](docs/phase-2-pan-group-control-plan.md)에 기록한다. 일반 탭은 해당 카드 하나를 선택한다. 한 카드를 계속 누른 상태에서 같은 종류의 다른 카드를 탭하면 그룹에 추가하거나 그룹에서 제거한다.

## CC Lab 멀티패드

CC Lab은 왼쪽의 세로 상대 패드 4개와 오른쪽 XY 상대 패드로 구성된다. 각 패드 또는 축의 설정 버튼에서 이름, MIDI 채널, CC/Pitch Bend, 감도, 가속 및 CC release 동작을 지정한다. Pitch Bend는 증분 메시지 직후 항상 중앙으로 복귀한다.

Logic의 Controller Assignment는 CC 입력을 Relative 및 2의 보수 포맷으로 설정한다. 현재값 표시를 사용하려면 Logic 컨트롤 서피스 장치의 입력과 출력 포트를 모두 iPad Network MIDI 세션으로 지정한다. 피드백 전에도 상대 조작은 가능하지만 값 마커, XY 크로스헤어 및 Return은 피드백을 받은 뒤 활성화된다.

CC Assign의 기본 `Output`은 `Instrument`다. 제스처는 상대 방식 그대로지만 앱이 시작값(기본 64)에 증분을 누적해 절대 CC `0...127`을 보낸다. Logic Controller Assignment를 사용할 때만 `Controller Assignment` 출력을 명시적으로 선택한다. 현재 Network 포트를 Mackie Control 입력으로 지정하면 Logic이 일반 악기 CC까지 가져가므로, Instrument 검증 중에는 Mackie Control의 입력 포트에서 Network를 해제해야 한다. MCU와 Instrument의 동시 사용을 위한 포트 분리는 후속 범위다.

프리셋은 `Save`, `Save As`, `Rename`, `Delete`로 관리한다. CC는 기본적으로 손을 놓은 현재 위치를 유지하며 Assign에서 Return을 명시적으로 켠 경우에만 지정값으로 복귀한다. 상세 구현과 검증은 [Phase 3 CC Lab 멀티패드·XY·프리셋 계획](docs/phase-3-cc-lab-multipad-plan.md)에 기록한다.

## OSC Mixer 검증

`OSC Lab`은 MCU를 제거하기 전 Logic의 공식 UDP/IPv4 OSC 제어와 피드백을 1채널로 검증한다. 앱에서 Mac의 IPv4 주소, Logic 수신 포트(기본 `9000`)와 iPad 피드백 포트(기본 `9001`)를 입력한다.

실제 검증에서 앱의 Bonjour 광고와 LogicPad 장치 연결은 성공했지만, Logic의 내장 LogicPad 플러그인이 앱의 사용자 `/lpic/...` 경로에 반응하지 않았다. 따라서 직접 OSC Mixer 확장은 중단하고 기존 MCU Mixer를 유지한다.

MCU Mixer와 CC Lab 악기 MIDI를 동시에 사용하기 위한 다음 경로는 Mac MIDI Bridge의 포트 분리다. 상세 검증 결과는 [Phase 4 OSC Mixer 검증 계획](docs/phase-4-osc-mixer-validation-plan.md)에 기록한다.

다음 구현에서는 Wi-Fi 없이 USB/IDAM만으로도 전체 기능을 사용할 수 있게 한다. Mac Bridge가 MCU와 Instrument 가상 MIDI 포트를 분리하는 단계별 목표와 실기 검증 기준은 [Phase 5 Mac MIDI Bridge 및 USB 연결 계획](docs/phase-5-mac-bridge-usb-plan.md)에 기록한다.

개발 중인 메뉴 막대 Bridge는 `cd MacBridge && swift run LogicProMIDIRecordBridge`로 실행한다. Audio MIDI Setup에서 USB iPad를 활성화하면 `iPad Controller MCU To Logic`, `iPad Controller MCU From Logic`, `iPad Controller Instrument To Logic` 가상 포트를 만든다. iPad에서는 MIDI Output을 `IDAM MIDI Host`로 선택한다.

Logic Mackie Control의 입력 포트는 `iPad Controller MCU To Logic`, 출력 포트는 `iPad Controller MCU From Logic`으로 지정한다. `iPad Controller Instrument To Logic`은 일반 악기 CC 전용이며 Mackie Control에 지정하지 않는다. USB 케이블을 다시 연결한 경우 Audio MIDI Setup에서 iPad의 `활성화`를 다시 누르면 기존 Logic 설정으로 복구된다.

## 개발 환경

전체 앱 빌드와 테스트에는 Xcode가 필요하다. 프로젝트의 최소 배포 대상은 iPadOS 17.0이다.
