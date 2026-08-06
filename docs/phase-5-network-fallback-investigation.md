# Phase 5 Network fallback 중간 조사

## 문서 목적

USB 우선 Mac Bridge에서 RTP-MIDI를 fallback 전송 경로로 추가하는 작업의 현재 상태를 고정한다. 확인된 사실과 가설을 구분하고, Logic의 Mackie Control 포트를 다시 바꾸지 않아도 되는 Network fallback 완성 절차를 정의한다.

작성일: 2026-08-06

## 작업 중인 목표

- Logic의 Mackie Control 입력과 출력을 아래 Bridge 가상 포트에 계속 고정한다.
  - 입력: `iPad Controller MCU To Logic`
  - 출력: `iPad Controller MCU From Logic`
- USB/IDAM 연결이 있으면 USB를 우선 사용한다.
- USB가 없고 RTP-MIDI가 연결되어 있으면 Network MIDI로 MCU 입력과 Logic 피드백을 중계한다.
- 전송 경로가 바뀌어도 CC Lab Instrument 데이터와 MCU 데이터를 분리한다.
- Logic의 Control Surface 설정을 USB/Network 전환 때마다 수정하지 않는다.

## 현재 구현 상태

### 완료된 부분

- USB/IDAM에서 MCU와 Instrument lane을 자체 SysEx 프레임으로 구분한다.
- Bridge가 세 개의 고정 가상 MIDI endpoint를 제공한다.
- USB에서는 MCU Mixer 양방향 피드백과 CC Lab Instrument 제어가 동시에 동작한다.
- iPad는 Bridge handshake를 받은 전송 경로에서만 lane 프레임을 사용한다.
- Bridge는 USB가 연결되어 있으면 Logic MCU 피드백을 USB로 우선 전송한다.
- 프레임 codec 단위 테스트 3개가 통과했다.

### Network fallback에서 시도한 부분

1. Bridge 프로세스의 `MIDINetworkSession.default()` endpoint와 connection 목록을 사용했다.
2. 별도 진단 프로세스에서 해당 세션의 connection/contact가 비어 있는 것을 확인했다.
3. macOS Audio MIDI 설정이 제공하는 전역 endpoint의 표시명이 `Network`일 것으로 보고, Bridge가 정확히 같은 이름의 source/destination을 찾도록 변경했다.
4. 실제 실행 결과 Bridge 메뉴의 `Network MIDI`는 계속 `Waiting`이었다.

## 발생한 문제

### 관찰 결과

- iPad 앱 상태: `MCU MIDI Network MIDI Bidirectional`.
- Audio MIDI 설정: iPad RTP-MIDI 세션 연결 완료.
- USB가 없어도 CC Lab의 Instrument MIDI 데이터는 Logic 악기에 도달한다. 따라서 iPad에서 Mac으로 향하는 RTP-MIDI 입력은 정상이다.
- 같은 상태에서 MCU Mixer는 Bridge 가상 MCU 포트를 통해 Logic을 제어하지 못한다.
- Bridge 메뉴의 `Network MIDI` 상태는 `Waiting`이다.

### 직접적인 코드상 원인

현재 Bridge는 다음 두 조건이 모두 만족되어야 Network를 `Connected`로 판정한다.

1. 표시명이 정확히 `Network`인 Core MIDI source를 찾아 입력 포트에 연결한다.
2. 표시명이 정확히 `Network`인 Core MIDI destination을 찾는다.

둘 중 하나라도 찾지 못하면 handshake를 보내지 않는다. iPad는 handshake를 받지 못하면 기존 호환 동작에 따라 MCU를 raw MIDI로 보낸다. 그러나 Logic의 Mackie Control 입력은 이제 `Network`가 아니라 Bridge 가상 포트에 고정되어 있으므로 raw MCU는 Bridge MCU 포트로 전달되지 않는다.

CC Lab이 동작하는 것은 Network fallback이 완성됐다는 의미가 아니다. CC Lab의 raw Instrument MIDI가 macOS의 RTP-MIDI 입력을 통해 Logic 악기에 직접 도달한 것으로 판단된다. 이는 iPad에서 Mac으로 향하는 입력과 iPad 송신이 정상이라는 강한 증거지만, Bridge가 해당 경로를 구독했거나 Mac에서 iPad로 향하는 출력이 정상이라는 증거는 아니다.

### 추가 코드 검토 결과

#### 프로토콜 상수 중복

- 프레임 prefix가 `BridgeFrameCodec` 내부와 `MIDIManager`의 프레임 시작 판정에 각각 존재한다.
- handshake payload `LPIC-BRIDGE-1`이 Mac Bridge와 iPad 코드에 각각 존재한다.
- 한쪽 리터럴만 변경해도 컴파일 오류 없이 handshake 또는 프레임 판정이 조용히 실패할 수 있다.

해결 원칙:

- handshake payload를 `BridgeProtocol`의 공개 공유 상수로 이동한다.
- 호출부가 prefix 배열을 복제하지 않도록 `BridgeFrameCodec`에 프레임 시작 판정 API를 제공한다.
- 공유 상수와 판정 API를 단위 테스트로 고정한다.

#### 포트 리네이밍 변경 분리

- `LogicProMCP`에서 `iPad Controller`로 변경한 메뉴 이름과 가상 포트 이름은 사용자가 다른 프로젝트의 포트와 구분하기 위해 요청한 변경이다.
- 새 이름은 README와 Phase 5 문서에 반영됐고 USB 실기에서도 동작을 확인했다.
- 다만 Network fallback 변경과 같은 diff에 섞여 있어 회귀 원인을 분리하기 어렵다.
- endpoint Unique ID는 유지했지만 Logic이 설정을 보존하는 기준을 이름이라고 가정하지 않는다. 실제 Logic 입출력 포트와 USB 동작 확인을 최종 근거로 삼는다.

처리 원칙:

- 리네이밍과 문서 반영을 Network fallback 구현과 별도 커밋 이력으로 분리한다.
- 리네이밍 커밋에는 Unique ID 유지와 USB 실기 확인 결과를 기록한다.

## 원인 가설

### 1순위 — endpoint 표시명 불일치

Bridge가 `kMIDIPropertyDisplayName`이 정확히 `Network`인 endpoint만 찾고 있다. 실제 표시명은 로컬 세션명, 장치명, 포트 접미사 또는 다른 지역화된 이름일 수 있다. 이 경우 RTP-MIDI는 정상이어도 Bridge만 endpoint를 찾지 못한다.

### 2순위 — Network session의 프로세스별 연결 상태

Audio MIDI 설정이나 Logic에서 성립한 RTP connection이 Bridge 프로세스의 `MIDINetworkSession.default()` connection 목록에 자동으로 나타나지 않을 수 있다. 앞선 독립 진단에서 connection/contact가 0이었던 결과가 이 가능성을 뒷받침한다.

### 3순위 — Core MIDI endpoint와 RTP connection의 소유 범위 차이

화면에서 보이는 `Network` 포트가 모든 클라이언트가 같은 방식으로 열 수 있는 단일 전역 endpoint가 아닐 수 있다. Bridge가 자체 `MIDINetworkSession`을 활성화하고 상대 host에 직접 connection을 추가해야 할 가능성이 있다.

### 4순위 — endpoint 탐색 시점 문제

Bridge 시작 시에는 endpoint가 없고 RTP 연결 이후 생성되지만, Core MIDI 알림에서 이름 또는 endpoint 변경을 올바르게 다시 탐색하지 못했을 수 있다. 다만 현재 `refresh()`가 MIDI 알림에서 호출되므로 위 세 가설보다 우선순위는 낮다.

## 해결 계획

### N0 — 관찰 기능부터 추가

- Bridge 진단 화면에 현재 보이는 모든 MIDI source/destination의 표시명, endpoint ID 및 식별 속성을 출력한다.
- `MIDINetworkSession.default()`의 enabled 상태, source/destination ID, connection 수, contact 수를 함께 표시한다.
- Bridge 가상 endpoint와 IDAM을 제외한 입력 후보에 임시로 연결하고, 실제 CC Lab 패킷을 발생시킨 source ID를 기록한다.
- 실제 패킷 source와 같은 MIDI entity/device에 속한 대응 destination을 찾는다.
- Audio MIDI 설정 연결 전/후의 endpoint 목록과 실제 패킷 source 차이를 실제 Mac에서 기록한다.

완료 조건: `Waiting`의 원인이 source 부재, destination 부재, 이름 불일치, connection 부재 중 무엇인지 확정되고, CC Lab 패킷이 들어온 실제 source ID가 기록된다.

실기 결과: 통과

- Bridge 프로세스의 `MIDINetworkSession.default()`는 `disabled`, source `#0`, destination `#0`, connections `0`, contacts `0`이었다.
- CC Lab의 `B0 0B 1D` 패킷은 `네트워크 RTP 세션 1` source `#350408815`에서 관찰됐다.
- 같은 표시명의 `네트워크 RTP 세션 1` destination `#350408816`이 존재했다.
- 기존 구현은 표시명이 정확히 `Network`인 endpoint를 찾았으므로 실제 시스템 RTP endpoint 쌍을 선택하지 못했다.
- endpoint ID와 Unique ID는 실행 환경에 따라 달라질 수 있으므로 고정값으로 사용하지 않는다.

결론: Audio MIDI 설정이 관리하는 시스템 RTP endpoint가 이미 양방향으로 존재한다. N1을 진행하며 N2 Bonjour 직접 연결은 보류한다.

### N1 — 기존 시스템 Network endpoint 사용

- 실제 endpoint가 존재하면 정확한 문자열 일치 대신 Core MIDI 속성과 식별된 endpoint ID로 source/destination 쌍을 선택한다.
- N0에서 확인한 것처럼 표시명이 같고 `RTP` 식별자를 포함한 source/destination 쌍을 우선 선택한다.
- Bridge가 해당 source를 구독하고 destination으로 handshake를 보낸다.
- 잘못된 가상 포트나 다른 MIDI 장치를 선택하지 않도록 진단에서 확인한 조건만 사용한다.
- iPad는 handshake를 받으면 공유 control frame으로 ACK를 회신한다.
- Bridge는 endpoint 존재만으로 `Connected`를 표시하지 않고 ACK 또는 유효한 framed packet 수신을 확인한다.

완료 조건: USB를 분리한 상태에서 Bridge가 `Network MIDI Connected`를 표시하고 최근 이벤트에 `Network MCU → Logic`이 나타난다.

실기 결과: 통과

- 같은 표시명과 `RTP` 식별자를 가진 시스템 source/destination 쌍을 Bridge가 선택했다.
- Bridge handshake를 받은 iPad가 공유 control frame으로 ACK를 회신했다.
- Bridge는 ACK 또는 유효한 framed packet 수신 후에만 `Network MIDI Connected`를 표시했다.
- USB를 분리하고 Logic Mackie Control 포트를 Bridge 가상 포트에 고정한 상태에서 MCU 제어가 정상 작동했다.
- 실제 M1 11형 iPad에서 사용자가 전체 동작이 정상임을 확인했다.
- N2 Bonjour 직접 연결은 필요하지 않으므로 보류한다.

상태 의미:

- `Unavailable`: 사용할 endpoint를 찾지 못함
- `Waiting`: endpoint는 찾았지만 peer 왕복을 확인하지 못함
- `Handshake`: handshake를 보냈고 iPad 응답을 기다림
- `Connected`: iPad ACK 또는 유효한 framed packet을 수신함

### N2 — Bridge가 RTP host에 직접 연결

N1로 사용할 endpoint가 없다면 다음 방식으로 진행한다.

- Bonjour `_apple-midi._udp` 서비스를 탐색한다.
- 발견한 iPad 서비스로 `MIDINetworkHost`와 `MIDINetworkConnection`을 만든다.
- Bridge의 `MIDINetworkSession`에 connection을 명시적으로 추가한다.
- Bridge 자신의 광고 서비스와 다른 MIDI 장치를 자동 연결 대상에서 제외한다.
- 사용자에게 선택되지 않은 네트워크 MIDI 서비스에는 임의로 연결하지 않는다.
- Audio MIDI 설정의 기존 connection과 Bridge 자체 connection을 동시에 유지해 패킷이 중복되지 않도록 연결 소유자를 하나로 정한다.

완료 조건: Audio MIDI 설정에서 iPad 세션을 연결한 경우 또는 Bridge가 명시적으로 선택한 iPad host에서 양방향 handshake가 성립한다.

### N3 — 전환 및 회귀 검증

- Logic Mackie Control 포트를 Bridge 가상 포트에 고정한다.
- Network 단독에서 MCU fader/PAN/Select/Bank/Touch/LCD 피드백을 검증한다.
- Network 단독에서 CC Lab Instrument 제어가 MCU 포트로 누출되지 않는지 검증한다.
- USB를 연결하면 USB가 우선되고, 분리하면 Network로 복귀하는지 검증한다.
- iPad의 선택 destination도 USB 분리 시 Network, USB 복구 시 IDAM으로 전환되는지 확인한다.
- Bridge가 없거나 handshake가 만료되면 iPad의 기존 raw Network MCU 호환 동작이 유지되는지 검증한다.

전환 설계:

- Bridge의 Logic 피드백은 USB/IDAM이 있으면 USB, 없으면 ACK가 유지되는 Network를 사용한다.
- iPad의 전송 destination도 IDAM이 나타나면 기존 Network에서 IDAM으로 전환한다.
- IDAM이 사라지면 Network session destination으로 복귀한다.
- 사용자가 선택한 Network/IDAM 이외의 일반 MIDI destination은 자동 전환 대상에서 제외한다.

실기 결과: 핵심 전환 통과

- Network 연결을 유지한 채 USB를 연결하고 Audio MIDI 설정에서 iPad를 활성화했다.
- iPad MIDI Output이 `IDAM MIDI Host`로 자동 변경됐다.
- USB 우선 상태에서 MCU Mixer와 CC Lab이 동시에 정상 작동했다.
- USB를 분리하자 iPad MIDI Output이 Network session destination으로 자동 복귀했다.
- Logic Mackie Control 입출력 포트를 변경하지 않고 Bridge가 `Network MIDI Connected`로 복귀했다.
- Network 복귀 후 MCU Mixer와 CC Lab이 모두 정상 작동했다.
- 실제 M1 11형 iPad에서 사용자가 두 방향 전환 모두 정상임을 확인했다.

남은 호환성 확인:

- Bridge handshake 만료 후 raw Network MCU 복귀 코드는 유지되어 있다.
- 이 항목의 실제 검증에는 Bridge 종료와 Logic Mackie Control 포트의 임시 Network 전환이 필요하므로 핵심 자동 fallback 검증과 분리한다.

## 다음 작업 범위

다음 순서로 작업한다.

1. 공유 프로토콜 상수와 프레임 시작 판정 API를 중앙화하고 테스트한다.
2. 포트 리네이밍 변경을 별도 커밋 이력으로 분리한다.
3. N0 진단 기능까지만 구현해 실제 패킷 source를 확정한다.
4. N0 결과에 따라 시스템 RTP endpoint를 사용하는 N1을 구현한다.
5. N1 실기 검증이 실패하고 프로세스가 직접 RTP connection을 소유해야 하는 것으로 확인될 때만 N2를 구현한다.

## 현재 결론

Audio MIDI 설정이 제공하는 시스템 RTP source/destination 쌍을 사용해 Bridge Network fallback이 양방향으로 작동한다. 프로세스별 `MIDINetworkSession.default()`나 Bonjour 직접 연결은 필요하지 않았다. USB 우선 전송과 USB 분리 후 Network 자동 복귀도 실제 기기에서 통과했다. 핵심 U5 목표는 완료됐으며, Bridge를 사용하지 않는 기존 raw Network MCU 호환성의 별도 실기 확인만 남아 있다.
