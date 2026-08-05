# Phase 0 실제 Logic Pro 검증 계획

## 1. 작업 상태

- 상태: 진행 중
- 시작일: 2026-08-05
- 대상 앱: `LogicProiPadController`
- 대상 기기: 11형 iPad Pro 3세대(M1)
- 대상 Mac 앱: Logic Pro 12.3 (빌드 6674)
- 연결 방식: Wi-Fi Network MIDI

## 2. 목표

실제 iPad의 터치 위치가 Logic Pro의 기존 채널 볼륨을 덮어쓰지 않고, 터치 이후의 이동 방향·거리·속도만 상대 MIDI 변화량으로 전달되는지 검증한다.

이번 작업은 다음 세 가지 질문에 답해야 한다.

1. 어느 위치를 처음 터치해도 Logic의 현재 값이 유지되는가?
2. 느린 이동은 미세하고 빠른 이동은 큰 변화로 해석되는가?
3. 손가락을 떼거나 앱이 백그라운드로 이동하면 전송이 즉시 멈추는가?

## 3. 구현 범위

- 앱 실행 중 Core MIDI Network Session 활성화
- 동일 로컬 네트워크의 Mac 연결 허용
- 백그라운드 진입 시 Network Session 비활성화
- 연결된 Network MIDI 호스트 수 표시
- Network Session destination 자동 선택
- 로컬 네트워크 권한 설명 및 Apple MIDI Bonjour 서비스 선언
- 상대 MIDI 2의 보수 인코딩을 순수 타입으로 분리하고 단위 테스트

다음 항목은 이번 작업의 범위에서 제외한다.

- 8채널 페이더
- MIDI 입력 및 Logic 값 피드백
- MCU
- USB 연결
- touch-on/touch-off 메시지 구현
- 자동화 동작을 완료 조건으로 사용하는 것

## 4. 구현 원칙

- Network Session은 앱이 활성 상태일 때만 켠다.
- Phase 0 동안 연결 정책은 `Anyone`으로 사용한다.
- 앱이 백그라운드로 이동하면 세션을 끄고 선택된 Network destination으로 더 이상 전송하지 않는다.
- 기존 MIDI destination 선택 기능은 유지한다.
- Network Session endpoint가 있으면 최초 기본 출력으로 선택하고, 이후 사용자의 선택은 보존한다.
- 상대값은 양수 `1...63`, 음수 `127...65`의 2의 보수 방식으로 전송한다.
- 절댓값이 63을 넘는 delta는 방향을 유지한 여러 CC 메시지로 나눈다.

## 5. 자동 검증

### 5.1 빌드 및 설정

- [x] Xcode 프로젝트 파일 형식 검사 통과
- [x] 11형 iPad Pro 3세대(M1) 시뮬레이터 앱 빌드 성공
- [x] 생성된 Info.plist에 `NSLocalNetworkUsageDescription` 포함
- [x] 생성된 Info.plist에 `_apple-midi._udp` Bonjour 서비스 포함

### 5.2 단위 테스트

- [x] 기존 상대식 페이더 테스트 전체 통과
- [x] delta 0은 MIDI 값을 만들지 않음
- [x] `+1`, `+63`, `-1`, `-63` 경계값 인코딩 확인
- [x] `+64`, `-64`가 두 메시지로 분할되는지 확인
- [x] 생성되는 모든 값이 `1...63` 또는 `65...127` 범위인지 확인

## 6. 실제 기기 준비

1. Xcode에 등록된 Personal Team을 선택하고 자동 서명을 사용한다.
2. 실제 iPad를 Mac에 연결하고 신뢰 및 개발자 모드 설정을 완료한다.
3. 앱을 실제 iPad에 설치하고 로컬 네트워크 권한을 허용한다.
4. Mac과 iPad를 동일한 Wi-Fi 네트워크에 연결한다.
5. Audio MIDI Setup에서 MIDI Studio와 MIDI Network Setup을 연다.
6. Mac Network Session을 활성화하고 Directory에 나타난 iPad 세션에 연결한다.
7. 앱에서 Network Session destination과 연결 호스트 수를 확인한다.

Personal Team ID는 저장소에 커밋하지 않는다.

## 7. Logic Pro 설정

1. 빈 테스트 프로젝트와 오디오 채널 하나를 만든다.
2. 채널 Volume의 Controller Assignment 학습을 시작한다.
3. 앱 페이더를 움직여 MIDI 채널 1의 CC20을 학습한다.
4. Expert View에서 값 모드를 Relative로 설정한다.
5. 입력 형식은 앱과 일치하는 2의 보수 방식으로 설정한다.
6. 위로 이동할 때 증가하고 아래로 이동할 때 감소하는지 먼저 확인한다.

## 8. 실제 Logic 검증 체크리스트

| ID | 검증 항목 | 통과 기준 | 결과 | 관찰값/메모 |
|---|---|---|---|---|
| L01 | 터치 시작 값 워프 | 서로 다른 위치 20회 터치에서 값 변화 0회 | 대기 | |
| L02 | 증가 방향 | 위쪽 이동 10회 모두 값 증가 | 대기 | |
| L03 | 감소 방향 | 아래쪽 이동 10회 모두 값 감소 | 대기 | |
| L04 | 미세 조절 | 0.5dB 이하 변화 5회 연속 가능 | 대기 | |
| L05 | 속도 감도 | 같은 거리에서 빠른 이동이 더 큰 변화, 5회 모두 확인 | 대기 | |
| L06 | 큰 범위 이동 | 전체 높이 이동 3회 이내에 최소 30dB 이동 | 대기 | |
| L07 | 터치 종료 | 손을 뗀 뒤 1초 동안 추가 변화 없음, 10회 모두 확인 | 대기 | |
| L08 | 백그라운드 안전 | 백그라운드 진입 후 값 변화 및 전송 없음 | 대기 | |
| L09 | 연결 안정성 | 10분 동안 연결 해제·값 점프·멈추지 않는 전송 없음 | 대기 | |

## 9. 자동화 관찰

자동화는 이번 작업의 통과 조건이 아니다. Logic의 Touch 자동화에서 10초 동안 페이더를 조작하고 다음 내용을 기록한다.

- 최초 터치 시 값 점프 여부
- 움직이는 동안 오토메이션 기록 여부
- 손을 뗀 뒤 기록이 계속되는지 여부
- touch-on/touch-off 메시지가 필요한지 여부

## 10. 증거와 결과 기록

- 대용량 화면 녹화는 Git에 커밋하지 않는다.
- 검증 일시, iPadOS 버전, Wi-Fi 환경, Logic 프로젝트 설정, 앱 감도 프로필을 이 문서에 기록한다.
- 화면 녹화가 있으면 파일명만 기록한다.
- 실패 항목은 재현 단계와 실제 관찰값을 남긴다.

## 11. 완료 조건

- 자동 빌드와 단위 테스트가 모두 통과한다.
- 실제 Logic 검증 L01~L09가 모두 통과한다.
- 자동화 관찰 결과와 후속 결정이 기록된다.
- 기존 개발 계획 문서의 현재 작업 상태를 완료로 변경한다.
- 완료 결과를 Git에 커밋하고 `main` 브랜치로 푸시한다.

## 12. 검증 결과

### 2026-08-05 자동 검증

- Xcode 26.6 (`17F113`)
- iOS 26.5 Simulator (`23F77`)
- 장치: `iPad Pro (11-inch) (3rd generation)`
- 프로젝트 및 Info.plist 형식 검사 통과
- 앱 빌드 성공
- 단위 테스트 10개 통과, 실패 0개
- 생성된 Info.plist의 `NSBonjourServices[0]` 값이 `_apple-midi._udp`임을 확인
- 생성된 Info.plist의 `NSLocalNetworkUsageDescription` 값을 확인

### 2026-08-05 실제 기기 준비 상태

- 실제 기기 식별: 11형 iPad Pro 3세대(M1), `iPad13,4`
- iPadOS 26.6 (`23G71`)
- Mac과 pairing 완료
- Developer Mode: 활성
- 연결 tunnel: 정상
- Personal Team 자동 서명 빌드 성공
- 실제 기기 앱 설치 성공
- iPad 가로 전용 설정 검증 완료
- 개발자 앱 인증서 신뢰 전이라 최초 실행 대기

다음 단계는 iPad에서 개발자 앱 인증서를 신뢰한 뒤 앱을 실행하고 로컬 네트워크 권한을 허용하는 것이다. 이후 Mac의 MIDI Network Session과 연결하고 실제 Logic Pro 검증 L01~L09를 진행한다.
