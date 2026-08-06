# Phase 5 Mac MIDI Bridge 및 USB 연결 계획

## 상태

- 상태: U0~U5 핵심 경로 구현 및 실제 M1 iPad 검증 완료 — raw Network 호환성 별도 확인 남음
- 시작일: 2026-08-06
- 선행 결과: LogicPad 직접 OSC 사용자 경로 검증 실패

## 목표

- Wi-Fi를 완전히 끈 상태에서도 USB 케이블 하나로 MCU Mixer와 CC Lab을 동시에 사용한다.
- Mac Bridge가 Logic에 `MCU 전용`과 `Instrument 전용` 가상 MIDI 포트를 제공한다.
- MCU의 양방향 페이더, PAN, Touch, Select, Bank 및 LCD 피드백을 유지한다.
- CC Lab의 MIDI 채널과 CC/Pitch Bend 설정을 악기 트랙에 원형 그대로 전달한다.
- USB 분리 또는 앱 복귀 후 연결 상태와 복구 방법을 명확히 표시한다.

## 전송 구조

```text
iPad 앱
  MCU Mixer / CC Lab
       │
       │ Core MIDI over USB (IDAM)
       ▼
Mac Bridge
  용도 프레임 해제 / 상태 진단
       ├── MCU 가상 MIDI In/Out ── Logic Mackie Control
       └── Instrument 가상 MIDI In ── Logic 악기 트랙
```

## 핵심 설계

### Mac 앱 형태

- Bridge는 Dock의 일반 창 앱이 아니라 메뉴 막대 전용 앱으로 만든다.
- 메뉴에는 USB iPad, MCU 포트, Instrument 포트, 최근 송수신 및 오류 상태만 표시한다.
- 정상 연결 중에는 별도 창을 띄우지 않고 백그라운드에서 라우팅한다.

### USB 연결

- M1 iPad를 USB로 Mac에 연결한다.
- macOS `오디오 MIDI 설정 > 오디오 기기`에서 iPad의 `활성화`를 누른다.
- iPad 앱은 IDAM Core MIDI destination/source를 찾아 USB 상태를 표시한다.
- Wi-Fi와 Network MIDI를 끈 상태에서 송신과 피드백 왕복을 검증한다.

### 포트 분리

- 한 USB MIDI 스트림에서 MIDI 메시지 종류만으로 MCU와 Instrument를 구분하지 않는다.
- MCU PAN CC와 일반 악기 CC, MCU fader Pitch Bend와 악기 Pitch Bend가 겹칠 수 있기 때문이다.
- iPad가 각 payload에 `MCU` 또는 `Instrument` 용도를 명시한 7-bit-safe 자체 프레임을 붙인다.
- Mac Bridge는 프레임을 검증하고 원래 MIDI bytes를 복원해 해당 가상 포트로만 전달한다.
- Logic의 MCU 피드백은 Bridge가 `MCU` 프레임으로 감싸 iPad에 돌려보낸다.

### Logic 가상 포트

- `iPad Controller MCU To Logic`: Mackie Control 입력
- `iPad Controller MCU From Logic`: Mackie Control 출력
- `iPad Controller Instrument To Logic`: 소프트웨어 악기 트랙 입력
- 가상 endpoint의 고유 ID를 보존해 Logic의 장치 설정이 재실행 후에도 유지되게 한다.

## 구현 단계와 게이트

### U0 — IDAM 실기 검증

- [x] USB 연결 후 Audio MIDI Setup에서 iPad를 활성화할 수 있다.
- [x] Mac과 iPad 앱에서 IDAM source/destination을 식별할 수 있다.
- [x] Wi-Fi와 Network MIDI를 끈 상태에서 Mac과 iPad가 raw MIDI를 양방향 교환한다.
- 실패하면 Bridge 전체 구현 전에 원인과 지원 범위를 다시 결정한다.

실기 기록: Mac Core MIDI에 `iPad` source/destination이 생성됐고, iPad의 `IDAM MIDI Host` destination을 선택한 뒤 Wi-Fi를 끈 상태에서 CC1/CC11 연속값이 Mac에 수신됐다. 반대 방향으로 Mac이 보낸 MCU CH1 fader `E0 00 40`도 iPad의 값과 막대를 이동시켰다.

### U1 — Mac Bridge 최소 골격

- [x] macOS 메뉴 막대 앱 타깃을 추가한다.
- [x] USB iPad 연결 상태와 최근 송수신을 표시한다.
- [x] MCU 양방향 및 Instrument 단방향 가상 MIDI endpoint를 생성한다.
- [x] 고정 endpoint 이름과 고유 ID를 지정한다. (재실행 후 Logic 설정 보존은 U4에서 실기 확인)

### U2 — 용도 프레임과 라우팅

- [x] MCU/Instrument 프레임 encode/decode round-trip 테스트를 통과한다.
- [x] 잘못된 길이, 불완전 프레임 및 checksum 오류를 안전하게 무시한다.
- [x] MCU SysEx LCD payload도 손실 없이 왕복한다.
- [x] 실제 USB에서 CC1/CC11이 Instrument 포트에만 복원되고 MCU 포트에는 누출되지 않는다.

### U3 — Logic 실제 검증

- [x] Mackie Control 입출력을 Bridge의 MCU 포트에만 지정한다.
- [x] 악기 메시지가 Bridge의 Instrument 포트로만 전달된다.
- [x] MCU 8채널 fader/PAN/Select/Bank/Touch/LCD가 양방향 작동한다.
- [x] MCU를 사용하는 동안 CC Lab이 Min/Max 점프 없이 악기를 연속 제어한다.
- [x] Wi-Fi를 끈 상태로 모든 항목이 작동한다.

### U4 — 복구와 회귀

- [x] USB 케이블 분리 시 Bridge가 연결 끊김 상태로 전환한다.
- [x] 케이블 재연결 후 Audio MIDI Setup에서 iPad를 다시 활성화하면 기존 endpoint와 Logic 설정으로 복구한다.
- [x] iPad 앱 background/foreground 복귀 후 `USB MIDI Bidirectional`과 MCU 피드백이 자동 복구된다.
- [x] 기존 Network MIDI MCU 실제 기기 회귀 검증과 전체 자동 테스트를 통과한다.

IDAM 정책: 케이블을 물리적으로 다시 연결한 뒤 macOS Audio MIDI Setup에서 iPad의 `활성화`를 다시 누르는 것은 정상 동작으로 간주한다. Bridge는 macOS가 소유한 IDAM 활성화를 임의로 대신하지 않는다.

### U5 — Logic 포트 고정 및 Network fallback

중간 조사 및 해결 순서: [phase-5-network-fallback-investigation.md](phase-5-network-fallback-investigation.md)

- [x] Logic Mackie Control 입출력을 Bridge의 MCU 가상 포트에 계속 고정한다.
- [x] Bridge가 USB/IDAM과 Network MIDI source/destination을 동시에 감시한다.
- [x] Bridge handshake를 받은 Network transport에서 iPad가 lane 프레임을 사용한다.
- [x] USB와 Network가 모두 있으면 USB를 피드백 우선 경로로 사용한다.
- [x] USB가 끊기면 Network MIDI로 전환하고 Logic Control Surface 설정을 바꾸지 않는다.
- [ ] Bridge handshake가 만료되면 기존 Network MIDI 직접 연결은 raw MCU 방식으로 복귀한다.

## 이번 변경 범위

1. U0 IDAM 실기 검증 도구와 상태 표시
2. U1 Mac Bridge 최소 골격과 가상 endpoint
3. U2 프레임 codec 및 포트 분리
4. U3 실제 Logic 연결 검증

자동 연결 고도화와 Wi-Fi Bridge fallback은 USB 경로가 통과한 뒤 진행한다.

## 완료 조건

- [x] Wi-Fi를 끄고 USB만 연결한 M1 11형 iPad에서 MCU Mixer와 CC Lab이 동시에 작동한다.
- [x] Logic의 Mackie Control이 일반 악기 CC를 가로채지 않는다.
- [x] 케이블 재연결 후 Logic 설정을 다시 만들지 않고 복구된다.
- [x] 전체 단위 테스트, macOS 빌드 및 실제 iPad 빌드·설치를 통과한다.

## 참고

- [Apple Audio MIDI Setup: 오디오 기기 설정](https://support.apple.com/guide/audio-midi-setup/set-up-audio-devices-ams59f301fda/mac)
- [Apple Core MIDI: MIDI Services](https://developer.apple.com/documentation/coremidi/midi-services)
- [Apple Core MIDI: MIDIDestinationCreateWithProtocol](https://developer.apple.com/documentation/coremidi/mididestinationcreatewithprotocol(_:_:_:_:_:))
