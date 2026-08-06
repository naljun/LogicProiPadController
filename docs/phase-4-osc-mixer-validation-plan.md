# Phase 4 OSC Mixer 검증 계획

## 상태

- 상태: 1채널 프로토타입 구현 중
- 시작일: 2026-08-06
- 브랜치: `feature/osc-mixer-validation`

## 목표

- Mixer 제어를 Logic의 공식 OSC Controller Assignment로 분리해 Network MIDI를 CC Lab 악기 입력에 남긴다.
- 기존 MCU를 교체하기 전에 선택 트랙 1채널의 상대 볼륨, Touch/Release, 값 및 트랙명 피드백을 실제 Logic에서 검증한다.
- 1채널 검증이 통과한 경우에만 Fader Bank 8채널, PAN, 선택 및 Bank Left/Right로 확장한다.
- 필수 피드백이나 뱅크 기능을 MCU 수준으로 구현할 수 없으면 MCU를 유지하고 Mac MIDI Bridge 방식으로 복귀한다.

## 1차 구현 범위

- UDP/IPv4 OSC float, int 및 string 메시지와 bundle 파싱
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

- [ ] O01: Logic이 iPad의 `/lpic/mixer/1/volume` float 메시지를 학습한다.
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

## 2차 확장 게이트

O01~O07이 모두 통과하면 8채널 Fader Bank, PAN, 선택, 그룹 및 Bank Left/Right를 구현한다. 트랙명 또는 Fader Bank 피드백이 지원되지 않으면 MCU를 제거하지 않는다.
