# Phase 4 OSC Mixer 검증 계획

## 상태

- 상태: 직접 OSC 검증 실패 — Mac MIDI Bridge로 복귀 결정
- 시작일: 2026-08-06
- 브랜치: `feature/osc-mixer-validation`

## 목표

- Mixer 제어를 Logic의 공식 OSC Controller Assignment로 분리해 Network MIDI를 CC Lab 악기 입력에 남긴다.
- 기존 MCU를 교체하기 전에 선택 트랙 1채널의 상대 볼륨, Touch/Release, 값 및 트랙명 피드백을 실제 Logic에서 검증한다.
- 1채널 검증이 통과한 경우에만 Fader Bank 8채널, PAN, 선택 및 Bank Left/Right로 확장한다.
- 필수 피드백이나 뱅크 기능을 MCU 수준으로 구현할 수 없으면 MCU를 유지하고 Mac MIDI Bridge 방식으로 복귀한다.

## 1차 구현 범위

- UDP/IPv4 OSC float, int 및 string 메시지와 bundle 파싱
- 피드백 UDP listener를 `LogicPad._osc._udp.local` Bonjour 서비스로 광고
- Mac 호스트, Logic 수신 포트 및 iPad 피드백 포트 저장
- 선택 트랙 볼륨용 OSC Lab 상대 스와이프
- Value, Touch/Release, Label 및 Value String 경로 송수신
- 기존 MCU Mixer와 CC Lab 보존

## 기본 경로와 포트

- Logic 수신: UDP `9000`
- iPad 피드백 수신: UDP `9001`
- Value: `/lpic/mixer/1/volume`
- Touch/Release: `/lpic/mixer/1/volume/touch`
- Label: `/lpic/mixer/1/volume/label`
- Value String: `/lpic/mixer/1/volume/valueString`

## 완료 조건

1. 첫 터치에는 값 메시지를 보내지 않고 이동 증분만 signed normalized float로 보낸다.
2. Logic의 OSC Relative 할당으로 선택 트랙 볼륨이 현재 값에서 상대 이동한다.
3. Logic에서 직접 바꾼 볼륨 값과 Label/Value String이 iPad에 반영된다.
4. Mackie Control의 Network 입력을 해제한 상태에서 CC Lab 악기 MIDI와 OSC Lab이 동시에 작동한다.
5. 전체 단위 테스트와 실제 M1 11형 iPad 빌드·설치를 통과한다.

## 실제 Logic 검증 대기 항목

- [x] O00: Logic이 Bonjour 광고를 감지해 LogicPad 장치를 연결한다.
- [x] O01 실패 확인: LogicPad 연결 후에도 `/lpic/mixer/1/volume` float 메시지에 Logic이 반응하지 않는다.
- [ ] O02: Relative 모드에서 위/아래 스와이프가 현재 볼륨을 연속적으로 증감한다.
- [ ] O03: Touch `1.0`과 Release `0.0`이 같은 할당에 적용된다.
- [ ] O04: Logic 직접 변경값이 iPad 값 표시와 마커에 반영된다.
- [ ] O05: Label과 Value String 피드백이 iPad에 표시된다.
- [ ] O06: CC Lab의 Instrument CC가 같은 세션에서 동시에 작동한다.
- [ ] O07: 재연결 후 OSC 할당과 UDP 송수신이 복구된다.

## 자동 검증 기록 (2026-08-06)

- OSC float/int/string round-trip, bundle 및 잘못된 패킷 무시 테스트 통과
- 큰 signed 증분의 normalized float 분할과 합계 보존 테스트 통과
- 기존 MCU 및 CC Lab 회귀 테스트를 포함한 M1 11형 iPad 시뮬레이터 전체 테스트 통과
- 실제 M1 11형 iPad용 서명 빌드 및 설치 성공
- `LogicPad._osc._udp.local` 광고 변경 후 전체 테스트와 실제 M1 11형 iPad 재설치 통과
- Mac의 `dns-sd`에서 `LogicPad._osc._udp.local`이 `SungJunui-iPad.local:9001`로 정상 해석됨
- LogicPad 연결 상태에서 OSC Lab 볼륨 조작에 Logic이 반응하지 않음을 실제 기기에서 확인

## 2차 확장 게이트

O01 실패로 직접 OSC 8채널 확장은 진행하지 않는다. 기존 MCU Mixer를 유지하고, 다음 단계에서 Mac MIDI Bridge로 MCU 포트와 일반 악기 MIDI 포트를 분리한다.

## Bonjour 검증 메모

- LogicPad는 일반 MIDI 입출력 포트를 수동 선택하는 장치가 아니다. iPad의 OSC 수신 포트를 `_osc._udp`로 광고하면 Logic이 주소와 포트를 자동 구성해야 한다.
- 수동으로 추가한 오프라인 LogicPad와 자동 발견 장치가 중복될 수 있으므로 실제 검증 전에 수동 장치를 제거한다.
- 자동 발견 후에도 내장 LogicPad 플러그인이 `/lpic/...` 사용자 경로를 받지 못하면 OSC 확장을 중단하고 Mac MIDI Bridge 계획으로 복귀한다.
