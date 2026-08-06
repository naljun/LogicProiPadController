# Logic Pro용 iPad 상대식 터치 컨트롤러 개발 문서

## 0. 만들고자 하는 것과 구현 방향

### 0.1 사용자가 요구한 것

이 프로젝트의 목표는 **Mac의 Logic Pro를 조작하는 전용 iPad 앱**을 만드는 것이다. 기존 Logic Remote를 그대로 재현하는 것이 아니라, 터치 화면의 특성에 맞는 새로운 상대식 조작 방식을 제공한다.

사용자가 요구한 핵심 기능은 크게 두 가지다.

#### A. EQ 및 플러그인 파라미터 조작

1. 먼저 움직일 파라미터 또는 EQ 밴드를 선택한다.
2. 선택 후 화면을 좌우로 움직이면 Frequency(Hz)를 조절한다.
3. 화면을 상하로 움직이면 Gain 등 해당 파라미터 값을 조절한다.
4. 두 손가락 pinch 제스처로 Q 값을 조절한다.
5. 화면을 처음 터치한 위치가 Logic의 현재 값을 덮어쓰지 않아야 한다.
6. 사용자가 움직인 거리와 속도만 기존 값에 더하거나 빼야 한다.

즉, EQ 화면의 핵심 동작은 다음과 같다.

```text
밴드 또는 파라미터 선택
    ↓
한 손가락 좌우 = Frequency
한 손가락 상하 = Gain
두 손가락 pinch = Q
```

#### B. 8채널 페이더 조작

1. 한 화면에서 약 8개의 Logic 채널을 조작한다.
2. 각 페이더는 화면의 절대 터치 위치로 값을 정하지 않는다.
3. Logic의 기존 페이더 값에서 손가락의 상하 이동량만큼 증감한다.
4. 천천히 움직이면 작은 값, 빠르게 움직이면 큰 값이 변하도록 속도 기반 감도를 적용한다.
5. 볼륨 제어에는 CC7 또는 Logic의 믹서 페이더에 매핑된 MIDI 메시지를 사용한다.
6. 가능하면 Logic의 현재 페이더 값을 받아 iPad 화면에도 표시한다.

#### C. 이 방식이 필요한 이유

기존 터치 페이더는 화면에 손가락을 대는 순간 터치 위치에 해당하는 값으로 점프할 수 있다.

예를 들어 Logic의 현재 페이더 값이 90인데 사용자가 iPad 페이더의 30 위치를 터치하면, 일반적인 절대식 페이더는 값이 즉시 30으로 워프할 수 있다. 믹싱 중에는 이 변화가 음량 급변으로 이어지므로 위험하고 비효율적이다.

본 앱에서는 터치 시작 좌표를 값으로 사용하지 않는다.

```text
기존 Logic 값: 90
터치 시작: 값 변화 없음
손가락을 조금 위로 이동: 90 + 작은 변화량
손가락을 빠르게 아래로 이동: 현재 값 - 큰 변화량
손가락을 뗌: 즉시 정지
```

따라서 앱의 핵심 제품 가치는 다음 한 문장으로 정리할 수 있다.

> Logic Pro의 현재 값을 보존한 채, iPad에서 손가락이 움직인 방향·거리·속도만큼 페이더와 플러그인 파라미터를 상대적으로 조절한다.

### 0.2 구현하려는 방식

첫 구현은 **Swift로 만든 iPad 앱이 Core MIDI 메시지를 보내고, Logic Pro의 Controller Assignments가 이를 Relative 모드로 받아 현재 파라미터 값에 더하는 구조**로 진행한다.

```text
iPad 터치 및 pinch
    ↓
이동 방향·거리·속도 계산
    ↓
상대 변화량 생성
    ↓
Core MIDI 전송
    ↓
Logic Pro Controller Assignment
    ↓
Relative 모드로 현재 값에 증감
```

구현 단계는 다음과 같다.

#### 1단계: 상대식 페이더 검증

- iPad에 하나의 넓은 수직 터치 영역을 만든다.
- 터치 시작 시에는 MIDI 값을 보내지 않는다.
- 터치 후 발생하는 `delta Y`만 계산한다.
- 손가락 속도에 따라 delta의 감도 배율을 바꾼다.
- 결과를 Logic에 상대 MIDI 값으로 전송한다.
- Logic에서는 해당 메시지를 채널 Volume에 학습하고 Relative 모드로 설정한다.

#### 2단계: 8채널 믹서

- 검증된 상대식 페이더를 8개 채널로 확장한다.
- 각 채널에는 서로 다른 MIDI CC 번호를 사용한다.
- 기본안은 CC20–CC27을 Logic의 8개 믹서 페이더에 매핑하는 것이다.
- 사용자가 반드시 CC7을 원할 경우 MIDI 채널 1–8에 각각 CC7을 보내는 모드를 옵션으로 제공한다.
- Logic에서 현재 값을 돌려받을 수 있으면 iPad의 위치와 dB 표시를 갱신한다.

#### 3단계: EQ 제스처

- Logic Channel EQ의 각 밴드를 선택할 수 있는 버튼을 만든다.
- 선택한 밴드마다 Frequency, Gain, Q에 서로 다른 MIDI 메시지를 할당한다.
- 좌우 이동량은 Frequency의 상대 변화량으로 보낸다.
- 상하 이동량은 Gain의 상대 변화량으로 보낸다.
- pinch 거리 변화는 Q의 상대 변화량으로 보낸다.
- 최초 버전에서는 Logic Channel EQ에 고정된 매핑을 사용한다.

예시 매핑:

```text
CC40 = 선택 EQ 밴드 Frequency
CC41 = 선택 EQ 밴드 Gain
CC42 = 선택 EQ 밴드 Q
```

실제 구현에서는 밴드마다 별도 CC를 배정하거나, 선택 버튼과 파라미터 CC를 함께 사용해 현재 선택 밴드를 결정한다.

#### 4단계: 양방향 동기화

Logic Pro가 보내는 MIDI 피드백을 iPad 앱이 수신한다.

이를 통해 다음을 표시한다.

- 현재 페이더 위치
- 현재 볼륨 값
- 현재 EQ Frequency
- 현재 EQ Gain
- 현재 Q
- 외부에서 바뀐 값
- 자동화 재생 중 변화하는 값

상대식 조작 자체는 피드백 없이도 가능하지만, 정확한 숫자와 현재 위치를 표시하려면 피드백이 필요하다.

#### 5단계: 필요하면 MCU 또는 Mac 브리지 추가

일반 MIDI만으로 트랙 이름, 채널 뱅크, 고해상도 페이더 및 안정적인 양방향 상태를 얻기 어렵다면 Mackie Control Universal(MCU)을 구현한다.

더 복잡한 Logic 연동이 필요하면 작은 macOS 브리지 앱을 추가한다.

```text
iPad 앱
  상대식 제스처 처리
       │
       │ 자체 OSC/UDP
       ▼
macOS 브리지
  현재 값과 연결 상태 관리
  OSC ↔ MIDI/MCU 변환
       │
       ▼
Logic Pro
```

이 구조에서 OSC는 iPad와 Logic을 직접 연결하기 위한 필수 수단이 아니라, iPad 앱과 Mac 브리지 사이에서 고해상도 값과 문자열을 전달하기 위한 내부 통신 방식으로 사용한다.

### 0.3 현재 선택한 개발 전략

조사 결과에 따른 현재 결정은 다음과 같다.

| 항목 | 현재 선택 |
|---|---|
| 첫 개발 대상 | Mac용 Logic Pro를 조작하는 iPad 앱 |
| iPad 개발 기술 | Swift, SwiftUI, 필요 시 UIKit 멀티터치 |
| 최초 연결 방식 | Core MIDI |
| Logic 파라미터 연결 | Controller Assignments의 Relative 모드 |
| 8채널 기본 메시지 | 채널별 고유 CC 번호 |
| CC7 | 선택 가능한 호환 모드로 검토 |
| EQ 첫 지원 대상 | Logic Channel EQ |
| Frequency 조작 | 한 손가락 좌우 상대 이동 |
| Gain 조작 | 한 손가락 상하 상대 이동 |
| Q 조작 | 두 손가락 pinch 변화량 |
| 값 워프 방지 | 터치 시작 시 무전송, 이후 delta만 전송 |
| 속도 처리 | 손가락 속도에 따른 연속 감도 배율 |
| 페이더 고도화 | MCU 에뮬레이션 검토 |
| OSC의 우선 용도 | 향후 iPad–Mac 브리지 내부 통신 |
| 범용 플러그인 지원 | Channel EQ 검증 후 후속 개발 |

### 0.4 첫 번째 완성 기준

첫 번째 프로토타입은 다음 조건을 만족하면 성공으로 본다.

1. Logic의 현재 볼륨 값과 무관하게 iPad를 터치하는 순간 값이 점프하지 않는다.
2. 손가락을 천천히 움직이면 0.5 dB 안팎의 미세 조절이 가능하다.
3. 빠르게 움직이면 여러 번 쓸지 않고도 큰 범위를 이동할 수 있다.
4. 손가락을 떼면 값 변화가 즉시 멈춘다.
5. 8개 채널을 동시에 표시하고 각각 독립적으로 조절할 수 있다.
6. 멀티터치로 두 개 이상의 채널을 동시에 조절해도 입력이 섞이지 않는다.
7. Logic의 자동화 기록 중에도 예상하지 않은 값 점프가 생기지 않는다.

---

## 1. 문서 목적

이 문서는 iPad의 멀티터치 제스처를 사용해 Mac용 Logic Pro의 믹서 페이더와 EQ·플러그인 파라미터를 조작하는 앱의 제품 방향, 기술 구조, MVP 범위 및 검증 계획을 정의한다.

앱의 핵심은 손가락이 닿은 화면 좌표를 파라미터의 절대값으로 해석하지 않는 것이다. 터치가 시작됐을 때 Logic Pro의 현재 값은 그대로 유지하고, 이후 손가락이 움직인 변화량과 속도만 기존 값에 더하거나 빼는 상대식 컨트롤을 제공한다.

---

## 2. 해결하려는 문제

일반적인 터치 페이더는 화면의 터치 위치를 파라미터 값에 직접 대응시킨다.

예를 들어 Logic Pro의 현재 볼륨이 높은 상태인데 사용자가 화면 아래쪽을 터치하면, 페이더가 터치 지점에 해당하는 낮은 값으로 즉시 이동할 수 있다. 이 문서에서는 이러한 현상을 `값 워프(value warp)`라고 부른다.

본 앱은 다음 원칙으로 값 워프를 방지한다.

1. 터치 시작 시에는 값을 변경하지 않는다.
2. 터치 이후의 이동 거리만 파라미터 변화량으로 변환한다.
3. 천천히 움직이면 미세하게, 빠르게 움직이면 크게 변경한다.
4. 손가락을 떼면 즉시 변경을 멈춘다.
5. Logic Pro의 현재 값이 바뀌더라도 다음 터치가 시작되는 순간 워프하지 않는다.

---

## 3. 주요 사용 시나리오

### 3.1 8채널 믹서

- 한 화면에 약 8개의 채널을 표시한다.
- 각 채널은 넓은 수직 터치 영역을 가진다.
- 터치 위치가 아니라 상하 이동량으로 볼륨을 변경한다.
- 느린 드래그는 정밀 조절, 빠른 드래그는 큰 폭의 조절로 해석한다.
- Logic Pro에서 변경된 현재 값을 앱에 표시한다.
- 이후 단계에서 트랙 이름, 색상, Mute, Solo, Record Arm, Pan을 지원한다.
- 8채널 단위로 이전·다음 뱅크를 이동할 수 있다.

### 3.2 EQ 제어

1. 조절할 EQ 밴드를 선택한다.
2. 한 손가락 좌우 이동으로 Frequency를 조절한다.
3. 한 손가락 상하 이동으로 Gain을 조절한다.
4. 두 손가락 pinch로 Q를 조절한다.
5. 더블 탭 또는 별도 버튼으로 밴드를 켜거나 끈다.
6. 필요하면 길게 누르기로 Gain을 0 dB로 초기화한다.

### 3.3 일반 플러그인 제어

- 사용자가 조절할 파라미터를 선택한다.
- 하나의 상대식 XY/pinch 패드에 최대 3개의 파라미터를 연결한다.
- 플러그인별 매핑 프리셋을 저장한다.
- 초기 버전은 Logic Channel EQ를 우선 지원한다.
- 임의의 서드파티 플러그인 자동 인식은 후속 범위로 둔다.

---

## 4. 제스처 처리 원칙

### 4.1 터치 생명주기

```text
touch began
  - 기준 좌표와 시각을 저장한다.
  - Logic Pro에는 파라미터 변경값을 보내지 않는다.
  - 필요하면 touch-on 메시지만 보낸다.

touch moved
  - 이전 프레임과 현재 프레임의 이동량을 구한다.
  - 이동 속도를 계산한다.
  - 이동량에 감도와 속도 배율을 적용한다.
  - 결과를 상대 변화량으로 전송한다.

touch ended / cancelled
  - touch-off 메시지를 보낸다.
  - 즉시 전송을 중지한다.
  - 기본 설정에서는 관성을 적용하지 않는다.
```

### 4.2 속도 기반 감도

여기서 가속도는 물리적인 관성보다는 손가락 속도에 따라 감도를 바꾸는 기능을 의미한다.

초기 예시:

| 손가락 속도 | 감도 배율 | 목적 |
|---|---:|---|
| 매우 느림 | 0.15–0.30 | 정밀 조절 |
| 느림 | 0.30–0.80 | 작은 수정 |
| 보통 | 0.80–1.50 | 일반 조절 |
| 빠름 | 1.50–4.00 | 큰 폭 이동 |

단계가 갑자기 바뀌지 않도록 연속적인 곡선을 사용한다.

```text
normalizedSpeed = clamp((speed - slowThreshold) /
                        (fastThreshold - slowThreshold), 0, 1)

speedGain = minimumGain +
            smoothstep(normalizedSpeed) *
            (maximumGain - minimumGain)

parameterDelta = fingerDelta * baseSensitivity * speedGain
```

추가로 작은 손떨림을 무시하기 위한 dead zone과 출력값을 부드럽게 만드는 저역 통과 필터를 적용할 수 있다. 다만 필터가 지나치면 조작이 늦게 느껴지므로 실제 믹싱 테스트를 통해 조정해야 한다.

### 4.3 EQ Frequency 스케일

주파수는 선형 Hz가 아니라 로그 감각으로 움직여야 한다. 100→200 Hz와 1→2 kHz가 비슷한 손가락 이동량으로 느껴져야 자연스럽다.

앱이 실제 절대 주파수를 계산하는 경우 다음 개념을 사용한다.

```text
logFrequency += horizontalDelta * sensitivity
frequency = exp(logFrequency)
```

Logic Pro가 상대 파라미터 변화를 직접 처리하도록 할 경우, 앱은 정규화된 변화량만 보내고 실제 Hz 변환은 Logic의 파라미터 스케일에 맡길 수 있다.

### 4.4 안전 규칙

- 터치 시작만으로 값을 변경하지 않는다.
- 손가락을 뗀 뒤에는 값이 계속 움직이지 않는다.
- 앱이 백그라운드로 이동하면 모든 touch 상태를 해제한다.
- 네트워크가 끊기면 전송을 중지하고 연결 상태를 명확히 표시한다.
- 연결 복구 후 앱의 캐시 값을 Logic에 일방적으로 덮어쓰지 않는다.
- 여러 손가락이 충돌하면 마지막 좌표를 임의로 절대값 처리하지 않는다.

---

## 5. Logic Pro 연결 방식 조사

### 5.1 MIDI Controller Assignment

Logic Pro는 MIDI 메시지를 채널 스트립 및 플러그인 파라미터에 학습시킬 수 있다. Controller Assignments의 Expert View에서는 입력값 처리 모드를 `Relative`로 지정할 수 있다.

Relative 모드는 입력값을 현재 파라미터 값에 더하므로 본 앱의 핵심 개념과 직접 맞는다.

장점:

- 구현과 테스트가 가장 단순하다.
- Logic Pro의 채널 스트립 및 플러그인 파라미터를 학습할 수 있다.
- 기존 값에 변화량을 더하는 Relative 모드를 지원한다.
- Core MIDI를 통해 iPad와 Mac을 연결할 수 있다.

제약:

- 일반 CC는 기본적으로 0–127의 7비트 해상도다.
- 장치 및 연결 구성에 따라 양방향 피드백 동작을 검증해야 한다.
- 트랙 이름, 플러그인 이름 및 동적 파라미터 목록을 얻기 어렵다.
- 프로젝트마다 또는 사용자 환경마다 초기 매핑 과정이 필요할 수 있다.

참고:

- [Controller Assignments 개요](https://support.apple.com/guide/logicpro/controller-assignments-overview-ctls71c31487/mac)
- [Expert View 값 처리와 Relative 모드](https://support.apple.com/guide/logicpro/expert-view-value-parameters-ctls71c308ee/mac)
- [Controller 학습 방법](https://support.apple.com/guide/logicpro/assign-and-delete-controllers-in-easy-view-ctls71c31855/mac)

### 5.2 CC7 사용 여부

CC7은 MIDI 표준상 채널 볼륨이라는 의미가 강하다. 다음 두 구성이 가능하다.

```text
방식 A
MIDI 채널 1–8에서 각각 CC7 전송

방식 B
한 MIDI 채널에서 CC20–CC27을 8개 Logic 믹서 페이더에 학습
```

Logic의 오디오 믹서 페이더를 직접 조작하는 목적이라면 방식 B가 매핑과 확장에 더 유연하다. CC7이 트랙의 소프트웨어 악기나 외부 MIDI 장비로 전달되면 의도하지 않은 악기 볼륨 변경이 생길 수 있기 때문이다.

따라서 MVP의 기본값은 고유 CC 번호를 사용하고, 설정에서 `채널별 CC7 모드`를 선택할 수 있게 하는 편이 좋다.

### 5.3 OSC

OSC는 Open Sound Control의 약자이며, 네트워크에서 실시간 제어 메시지를 교환하는 프로토콜이다.

Logic Pro의 OSC 구현은 다음 특징을 가진다.

- UDP 및 IPv4 네트워크 연결
- 일반 파라미터에 0.0–1.0 정규화 실수 사용
- Touch/Release 상태 지원
- 파라미터 Label 지원
- 현재 값을 나타내는 Value String 지원
- 컨트롤 서피스 상태에 대한 양방향 피드백

장점:

- MIDI CC보다 높은 해상도를 사용할 수 있다.
- 문자열과 여러 값을 전달할 수 있다.
- 터치 상태와 파라미터 이름 같은 풍부한 메시지를 표현할 수 있다.
- iPad 앱과 Mac 브리지 사이의 자체 통신 규격으로 적합하다.

제약:

- Logic의 OSC는 범용 OSC Learn 인터페이스로 보기 어렵다.
- 임의로 만든 OSC 주소를 Logic 파라미터에 자유롭게 학습시키는 흐름이 제한적이다.
- Logic에 포함된 TouchOSC 컨트롤 서피스 드라이버와 정해진 구조에 의존할 수 있다.
- 공개되고 안정적인 전체 Logic OSC 주소 명세를 확보하기 어렵다.

참고:

- [Logic Pro OSC 메시지 경로](https://support.apple.com/en-au/guide/logicpro/ctlsf67f4bdc/mac)
- [TouchOSC의 Logic Pro 설정](https://hexler.net/touchosc/manual/setup-logic)

### 5.4 TouchOSC

TouchOSC는 iPad에서 커스텀 컨트롤 화면과 MIDI/OSC 메시지를 구성할 수 있는 도구다. 본격적인 앱 개발 전에 상대식 터치의 조작감을 검증하는 프로토타이핑 도구로 사용할 수 있다.

추천 검증 구성:

```text
TouchOSC 커스텀 화면
  → 상대 이동량 및 속도 계산
  → MIDI 출력
  → Logic Controller Assignment
  → Relative 모드
```

TouchOSC에서 직접 Logic OSC를 사용할 경우 `LogicPad` 또는 `LogicTouch` Zeroconf 장치로 Logic에 연결할 수 있다. 다만 TouchOSC 문서상 커스텀 OSC 레이아웃을 Logic에서 자유롭게 Learn하는 방식에는 제약이 있다.

따라서 TouchOSC는 다음 용도로 사용하는 것이 좋다.

- 페이더 폭과 채널 간격 실험
- 상대 이동량 계산 실험
- 속도별 감도 곡선 비교
- pinch 제스처가 Q 조절에 적합한지 확인
- 실제 믹싱 중 오조작 및 피로도 확인

### 5.5 Mackie Control Universal

Mackie Control Universal, 이하 MCU는 Logic Pro가 기본 지원하는 대표적인 컨트롤 서피스 프로토콜이다.

특징:

- 기본적으로 8채널 구조
- 트랙 뱅크 이동
- 양방향 페이더 값
- 트랙 이름과 상태 표시
- Mute, Solo, Record Arm, Pan, Send
- Touch 시작 및 종료
- 플러그인 파라미터 페이지
- 자동화 모드 연동

MCU 페이더는 일반 CC7 대신 채널별 Pitch Bend 형식을 이용해 비교적 높은 해상도의 값을 전달하는 구성이 일반적이다.

본 앱에서는 다음처럼 활용할 수 있다.

```text
Logic의 현재 페이더 값 수신
  → 앱 내부 현재 값 갱신

사용자가 터치 시작
  → 값은 변경하지 않음

손가락 이동
  → 변화량을 앱 내부 현재 값에 가산
  → MCU 절대 페이더 메시지로 Logic에 전송
```

이는 실제 모터 페이더에서 현재 위치를 유지한 채 움직임을 시작하는 경험과 유사하다.

제약:

- 프로토콜 구현량이 MIDI Learn보다 많다.
- 플러그인 파라미터는 페이지와 슬롯 단위로 노출될 수 있다.
- Channel EQ의 Frequency/Gain/Q를 앱의 의미 구조와 연결하는 추가 계층이 필요하다.

참고:

- [Logic Pro가 지원하는 컨트롤 서피스](https://support.apple.com/en-gb/guide/logicpro/ctls718dd5b2/mac)

### 5.6 MIDI Device Script

Logic Pro는 MIDI Device Plug-in(MDP)과 MIDI Device Script(MDS) 방식의 컨트롤 서피스를 지원한다. MDS는 Lua 기반 장치 스크립트이며 Apple Silicon Mac에서도 사용할 수 있다.

일반적인 설치 위치:

```text
~/Music/Audio Music Apps/MIDI Device Scripts/
/Library/Audio/MIDI Device Scripts/
```

활용 가능성:

- 앱 또는 Mac 브리지를 Logic의 하나의 장치로 표현
- 정해진 MIDI 입력과 Logic 파라미터 매핑
- 장치별 피드백 처리
- Logic 설치 창에 장치 항목 제공

주의:

- 모든 Logic 내부 상태를 자유롭게 다루는 범용 SDK로 가정하면 안 된다.
- 공개 문서와 실제 스크립트 예제를 추가 조사해야 한다.
- MVP에 필수적이지 않으며 연결 방식이 검증된 뒤 평가한다.

---

## 6. 권장 기술 구조

### 6.1 1단계: 브리지 없는 MVP

```text
iPad 앱
  SwiftUI
  멀티터치 처리
  속도 기반 상대값 계산
  Core MIDI
       │
       ▼
Logic Pro
  Controller Assignment
  Relative 모드
```

목적:

- 핵심 제스처의 효용 검증
- Logic Relative 입력의 안정성 확인
- Wi-Fi 및 USB 연결 지연 측정
- 양방향 MIDI 피드백 가능 여부 확인

### 6.2 2단계: MCU 기반 믹서

```text
iPad 앱
  상대식 터치 페이더
  MCU 메시지 송수신
       │
       ▼
Logic Pro
  Mackie Control 장치
```

목적:

- 8채널 믹서의 현재 값 동기화
- 트랙 뱅크, 이름, 상태 지원
- 고해상도 페이더 제어

### 6.3 3단계: macOS 브리지 포함

```text
┌────────────────────────────┐
│ iPad 앱                     │
│ 상대식 8채널 페이더         │
│ EQ XY + Pinch              │
│ 제스처와 가속도 계산        │
└─────────────┬──────────────┘
              │ 자체 OSC/UDP
              │ 또는 Network.framework
┌─────────────▼──────────────┐
│ macOS 브리지                │
│ 장치 검색 및 연결           │
│ 현재 값 캐시                │
│ OSC ↔ MCU/MIDI 변환         │
│ Logic 피드백 전달           │
└─────────────┬──────────────┘
              │ 가상 MIDI In/Out
┌─────────────▼──────────────┐
│ Logic Pro                  │
│ MCU + Controller Assignment│
└────────────────────────────┘
```

브리지의 역할:

- iPad 자동 발견
- 연결 및 재연결
- 가상 MIDI 입력·출력
- Logic 피드백 수신
- OSC와 MCU/MIDI 간 변환
- 트랙·파라미터 상태 캐시
- 매핑 프리셋 저장
- 진단 로그 제공

자체 iPad↔Mac 통신에는 OSC가 적합하다.

```text
/app/fader/3/touch         1
/app/fader/3/delta        -0.014
/app/eq/band/4/freqDelta   0.008
/app/eq/band/4/gainDelta  -0.003
/app/eq/band/4/qDelta      0.021
```

이 구조에서는 앱이 Logic의 제한된 OSC 명령 구조에 직접 맞출 필요가 없다. Mac 브리지가 Logic에 적합한 프로토콜로 변환한다.

---

## 7. MVP 범위

### 7.1 반드시 포함

- iPad 가로 방향 화면
- 8개의 상대식 수직 페이더
- 터치 시작 시 값 워프 방지
- 손가락 속도 기반 감도
- 채널별 MIDI 메시지
- 연결 대상 MIDI 포트 선택
- 연결 상태 표시
- 감도 설정
- 가속도 강도 설정
- 미세 조절 모드
- MIDI 전송 모니터 또는 간단한 진단 화면
- Logic 설정 안내 화면

### 7.2 가능하면 포함

- Logic의 값 피드백 수신 및 페이더 표시
- Mute/Solo
- 이전·다음 8채널 뱅크
- 햅틱 피드백
- 페이더별 색상
- 설정 프리셋

### 7.3 MVP 이후

- Channel EQ 밴드 선택
- Frequency/Gain/Q 멀티터치
- 실제 EQ 커브
- MCU 전체 또는 일부 구현
- 트랙 이름과 색상 동기화
- 서드파티 플러그인 매핑
- macOS 브리지
- MIDI Device Script
- 사용자 정의 레이아웃

---

## 8. 화면 초안

### 8.1 Mixer 화면

```text
┌──────────────────────────────────────────────────────────────┐
│ Connected: Logic Pro     Bank 1–8       Settings            │
├──────┬──────┬──────┬──────┬──────┬──────┬──────┬──────┤
│ TR 1 │ TR 2 │ TR 3 │ TR 4 │ TR 5 │ TR 6 │ TR 7 │ TR 8 │
│      │      │      │      │      │      │      │      │
│  ↕   │  ↕   │  ↕   │  ↕   │  ↕   │  ↕   │  ↕   │  ↕   │
│      │      │      │      │      │      │      │      │
│-8.0  │-3.2  │ 0.0  │-12.1 │-6.0  │-9.4  │-1.0  │-∞    │
│ M  S │ M  S │ M  S │ M  S │ M  S │ M  S │ M  S │ M  S │
└──────┴──────┴──────┴──────┴──────┴──────┴──────┴──────┘
```

시각적인 페이더 손잡이는 현재 값을 보여주지만 사용자가 손잡이를 직접 잡아야 할 필요는 없다. 채널 전체를 터치 영역으로 사용한다.

### 8.2 EQ 화면

```text
┌──────────────────────────────────────────────────────────────┐
│ Band: [HP] [LS] [1] [2] [3] [4] [HS] [LP]                  │
├──────────────────────────────────────────────────────────────┤
│                                                              │
│              좌우: Frequency                                 │
│              상하: Gain                                      │
│              Pinch: Q                                        │
│                                                              │
│                       ●                                      │
│                                                              │
├──────────────────────────────────────────────────────────────┤
│ 1.25 kHz                 -2.4 dB                  Q 1.10      │
└──────────────────────────────────────────────────────────────┘
```

실제 그래프가 아직 없더라도 현재 조작 방향과 선택된 밴드를 명확히 표시한다.

---

## 9. 기술 선택

### iPad 앱

- 언어: Swift
- UI: SwiftUI
- 저수준 멀티터치가 필요하면 UIKit의 `UIView` 또는 `UIGestureRecognizer`를 SwiftUI에 연결
- MIDI: Core MIDI
- 네트워크 확장: Network.framework 또는 UDP 기반 OSC 라이브러리
- 장치 탐색: Bonjour
- 상태 관리: Observation 또는 단순한 단방향 상태 구조
- 저장: UserDefaults, 필요 시 Codable 파일

### macOS 브리지

- 언어: Swift
- UI: SwiftUI 메뉴 막대 앱
- MIDI: Core MIDI 가상 Endpoint
- 네트워크: Network.framework, Bonjour
- 프로토콜 변환: OSC ↔ MIDI/MCU
- 사용자 설정: 앱 컨테이너 내 Codable 구성 파일

### 외부 라이브러리 정책

- Core MIDI와 Network.framework로 가능한 부분은 우선 Apple 프레임워크를 사용한다.
- OSC 패킷 인코딩·디코딩은 검증된 경량 라이브러리를 검토하되 직접 구현 범위도 작다.
- MCU는 프로토콜 메시지 정의와 상태 머신을 별도 모듈로 분리한다.

---

## 10. 상태 및 데이터 모델 예시

```text
ControllerState
  connectionState
  selectedBank
  selectedEQBand
  sensitivityProfile
  channels[8]

ChannelState
  id
  bankIndex
  name
  color
  normalizedVolume
  displayVolume
  isTouched
  isMuted
  isSolo
  isRecordEnabled

EQBandState
  bandID
  isEnabled
  normalizedFrequency
  normalizedGain
  normalizedQ
  frequencyText
  gainText
  qText

GestureState
  touchIDs
  previousCentroid
  previousTimestamp
  filteredVelocity
  previousPinchDistance
```

Logic에서 받은 값과 사용자가 만든 임시 변화량을 구분한다. 연결 복구 또는 외부 자동화 변화가 발생했을 때 어느 값이 권위 있는 값인지 명확히 해야 한다.

기본 원칙은 Logic Pro의 피드백 값을 최종 권위 값으로 취급하는 것이다.

---

## 11. 주요 기술 실험

### 실험 A: Logic Relative MIDI

목표:

- Logic의 현재 값에서 상대적으로 안정적으로 증감하는지 확인

방법:

1. 테스트 앱 또는 TouchOSC에서 하나의 CC를 전송한다.
2. Logic의 채널 Volume에 학습한다.
3. Expert View에서 Relative 모드를 설정한다.
4. 작은 양수·음수 변화값을 보낸다.
5. 현재 값과 무관하게 동일한 방향과 유사한 감도로 변하는지 확인한다.

성공 기준:

- 터치 시작 워프 없음
- 증가·감소 방향 오류 없음
- 충분한 미세 조절 가능
- 자동화 기록 중에도 예상대로 동작

### 실험 B: 양방향 MIDI 피드백

목표:

- Logic에서 변경한 값을 iPad 앱이 받을 수 있는지 확인

검증 항목:

- Logic 화면에서 페이더를 움직였을 때 앱이 값을 받는가
- 자동화 재생 중 값이 지속적으로 들어오는가
- 트랙 전환 시 값이 갱신되는가
- 입력과 출력이 루프를 만들지 않는가
- Network MIDI, USB, 가상 포트별 차이가 있는가

### 실험 C: MCU 페이더

목표:

- Logic이 앱 또는 브리지를 Mackie Control로 인식하는지 확인
- 8채널 페이더 값을 양방향으로 교환하는지 확인

성공 기준:

- 페이더 8개 동작
- Logic 변경값 수신
- 터치 시작·종료 처리
- 트랙 뱅크 이동
- 트랙 이름 또는 최소한의 상태 수신

### 실험 D: TouchOSC 직접 OSC

목표:

- LogicPad 연결과 피드백의 실제 범위를 확인

검증 항목:

- Bonjour/Zeroconf 자동 발견
- Logic이 보내는 OSC 주소 수집
- 페이더, 이름, 라벨, 값 문자열 확인
- Channel EQ 파라미터 접근 가능 범위
- 커스텀 레이아웃 및 주소 사용 가능성

이 실험은 제품의 필수 경로가 아니라 Logic OSC의 실용성을 판단하기 위한 조사다.

### 실험 E: 제스처 감각

비교할 항목:

- 선형 감도
- 속도 기반 연속 감도
- 두 단계 감도
- dead zone 크기
- 필터 강도
- 페이더 터치 영역 폭
- pinch가 Q 조절에 적합한지 여부

평가 과제:

- 보컬을 약 0.5 dB 올리기
- 드럼을 빠르게 크게 줄이기
- 1 kHz 부근 EQ 밴드를 천천히 탐색하기
- Q를 넓은 값에서 좁은 값으로 바꾸기
- 눈을 Logic 화면에 둔 채 iPad를 조작하기

---

## 12. 핵심 리스크

### 12.1 Logic 피드백 부족

영향:

- 현재 dB, Hz, Q 및 트랙 이름을 정확히 표시하지 못할 수 있다.

대응:

- 상대식 입력만으로 동작하는 MVP를 먼저 만든다.
- MCU의 양방향 피드백을 평가한다.
- 필요하면 macOS 브리지를 추가한다.

### 12.2 네트워크 지연과 패킷 손실

영향:

- 페이더가 계단식으로 움직이거나 터치 해제 상태를 놓칠 수 있다.

대응:

- 중요한 touch-off 메시지를 반복하거나 상태 동기화를 사용한다.
- UDP 메시지에 sequence number를 넣는다.
- 재연결 시 앱 값을 Logic에 자동 덮어쓰지 않는다.
- 유선 USB 또는 Network MIDI 경로도 평가한다.

### 12.3 MIDI 해상도

영향:

- CC 0–127만 사용하면 미세 볼륨 조절이 거칠 수 있다.

대응:

- Logic의 Relative resolution 설정을 평가한다.
- 14비트 MIDI 또는 MCU Pitch Bend 페이더를 검토한다.
- 내부 계산은 Float로 유지하고 전송 시 누적 오차를 관리한다.

### 12.4 임의 플러그인 지원

영향:

- 플러그인마다 파라미터 순서와 스케일이 다르다.

대응:

- Logic Channel EQ를 기준 구현으로 삼는다.
- 사용자 매핑 프리셋을 제공한다.
- 플러그인 자동 인식은 후속 연구로 둔다.

### 12.5 비공개 OSC 동작 의존

영향:

- Logic 또는 TouchOSC 업데이트 후 연결이 깨질 수 있다.

대응:

- LogicPad 에뮬레이션을 제품의 유일한 연결 방식으로 사용하지 않는다.
- Core MIDI, MCU 또는 브리지 기반의 문서화된 경로를 기본으로 둔다.

---

## 13. 단계별 개발 계획

### Phase 0 — 조작감 검증

- TouchOSC 또는 최소 테스트 앱 제작
- 한 개의 상대식 페이더
- Logic Relative MIDI 연결
- 속도 곡선 3종 비교
- 실제 믹싱에서 조작감 평가

완료 조건:

- 값 워프가 발생하지 않는다.
- 느린 움직임으로 충분한 미세 조절이 가능하다.
- 빠른 움직임으로 전체 범위를 무리 없이 이동할 수 있다.

### Phase 1 — iPad Mixer MVP

- SwiftUI 프로젝트 구성
- 8개 페이더
- Core MIDI 송신
- 연결과 설정 화면
- 감도·가속도 조절
- 기본 진단 기능

완료 조건:

- Logic의 8개 채널 볼륨을 안정적으로 제어한다.
- 터치가 겹치거나 취소되어도 값이 튀지 않는다.
- 30분 이상 사용해도 연결과 터치 상태가 안정적이다.

### Phase 2 — 피드백과 MCU

- MIDI 입력
- 현재 값 동기화
- MCU 페이더 실험
- 뱅크 이동
- Mute/Solo
- 트랙 라벨 가능성 평가

완료 조건:

- Logic의 변경이 앱 화면에 반영된다.
- 자동화 재생 중 표시가 동기화된다.
- 메시지 피드백 루프가 발생하지 않는다.

### Phase 3 — EQ

- 밴드 선택 UI
- XY + pinch 제스처
- Frequency/Gain/Q 매핑
- Channel EQ 프리셋
- 파라미터 값 피드백

완료 조건:

- 한 손가락과 pinch가 충돌하지 않는다.
- 선택 밴드가 명확하다.
- Frequency, Gain, Q를 정밀하게 조작할 수 있다.

### Phase 4 — Mac 브리지 및 제품화

- Bonjour 자동 발견
- 자체 OSC/UDP 프로토콜
- 가상 MIDI 포트
- MCU/MIDI 변환
- 연결 복구
- 온보딩 및 Logic 설정 검사

완료 조건:

- 사용자가 복잡한 MIDI 설정을 반복하지 않아도 된다.
- 앱이 Logic 연결 상태와 오류 원인을 설명할 수 있다.
- 지원하는 Logic 버전에서 반복 가능한 설정 절차가 확립된다.

---

## 14. 첫 개발 스프린트 작업 목록

1. Xcode iPad 프로젝트 생성
2. Core MIDI destination 목록 표시
3. 하나의 테스트 CC 송신
4. 수직 상대식 터치 뷰 구현
5. 터치 시작 시 무전송 규칙 적용
6. 이동량과 속도 측정
7. 속도 기반 감도 곡선 3개 구현
8. 전송되는 raw delta와 MIDI 값을 화면에 표시
9. Logic Controller Assignment Relative 모드 연결
10. Logic에서 실제 동작을 화면 녹화하고 결과 기록
11. 8채널로 확장
12. 연결 해제·백그라운드·멀티터치 예외 처리

---

## 15. 초기 의사결정

현재 조사 기준 권장 결론:

1. 앱의 핵심 개념은 Logic의 Relative 입력 방식과 호환된다.
2. 첫 프로토타입은 OSC보다 Core MIDI와 Controller Assignment로 시작한다.
3. CC7에 고정하지 않고, 8개 고유 CC 매핑을 기본으로 제공한다.
4. 페이더 제품화를 위해 MCU 에뮬레이션을 별도 실험한다.
5. OSC는 iPad 앱과 Mac 브리지 사이의 자체 프로토콜로 사용하는 것이 가장 안전하다.
6. Logic 직접 OSC는 TouchOSC/LogicPad 호환성 조사용 경로로 둔다.
7. EQ는 Channel EQ 고정 매핑으로 시작하고 범용 플러그인 지원은 나중에 추가한다.
8. Logic 값을 알 수 없는 상태에서도 상대식 입력 자체는 정상 작동해야 한다.

---

## 16. 미결정 질문

- 최종 대상은 Mac용 Logic Pro만인가, Logic Pro for iPad도 포함하는가?
- 앱은 개인용인가, App Store 배포를 목표로 하는가?
- 최초 설정에서 Logic의 Controller Assignment를 사용자가 직접 만들어도 되는가?
- 8채널은 고정 채널인가, 현재 선택 위치를 기준으로 움직이는 뱅크인가?
- 페이더 자동화의 Touch/Latch/Write 상태를 앱에서 제어해야 하는가?
- 실제 dB/Hz/Q 숫자 표시가 첫 버전에 필수인가?
- Wi-Fi뿐 아니라 USB 유선 연결도 필수인가?
- Channel EQ 외에 우선 지원할 플러그인은 무엇인가?
- Apple Pencil 입력을 별도 정밀 모드로 지원할 것인가?
- 한 손으로 여러 페이더를 동시에 움직이는 동작이 필수인가?

---

## 17. 참고 자료

- [Apple Core MIDI](https://developer.apple.com/documentation/coremidi)
- [Logic Pro Controller Assignments 개요](https://support.apple.com/guide/logicpro/controller-assignments-overview-ctls71c31487/mac)
- [Logic Pro Controller Assignments Expert View 값 처리](https://support.apple.com/guide/logicpro/expert-view-value-parameters-ctls71c308ee/mac)
- [Logic Pro Controller 학습](https://support.apple.com/guide/logicpro/assign-and-delete-controllers-in-easy-view-ctls71c31855/mac)
- [Logic Pro OSC 메시지 경로](https://support.apple.com/en-au/guide/logicpro/ctlsf67f4bdc/mac)
- [Logic Pro 지원 컨트롤 서피스](https://support.apple.com/en-gb/guide/logicpro/ctls718dd5b2/mac)
- [TouchOSC Logic Pro 설정](https://hexler.net/touchosc/manual/setup-logic)

---

## 18. 다음 행동

가장 먼저 만들어야 할 것은 완성된 8채널 UI가 아니라 한 개의 상대식 페이더 테스트다.

이 테스트에서 다음 세 가지가 확인되면 전체 앱 개발을 진행할 근거가 생긴다.

1. 터치 시작 시 값 워프가 완전히 방지되는가?
2. 느린 움직임과 빠른 움직임이 모두 자연스러운가?
3. Logic Pro에서 상대값 처리와 자동화 기록이 안정적인가?

이후 8채널 확장, 양방향 피드백, MCU, EQ 순서로 진행한다.

---

## 19. 구현 진행 기록

### 2026-07-31 — Phase 0 프로젝트 시작

- 프로젝트명: `LogicProiPadController`
- Bundle Identifier: `com.sungjunkim.LogicProiPadController`
- 최소 지원 버전: iPadOS 17.0
- 단일 상대식 수직 페이더 구현
- 터치 시작 시 MIDI를 보내지 않는 규칙 적용
- 이동 거리와 속도를 사용하는 연속 감도 곡선 구현
- Precise, Balanced, Fast 감도 프로필 구현
- Core MIDI destination 선택 및 CC20 상대값 송신 구현
- delta, velocity, gain, MIDI 변화량 진단 표시 구현
- 상대식 계산 단위 테스트 추가

Logic Pro 실기 검증과 감도 튜닝은 아직 진행 전이다. 이후 Xcode가 설치되어 빌드 검증을 시작했다.

---

## 20. 현재 작업 목표

### Phase 0 빌드 및 자동 테스트 검증

상태: 완료

목표:

- 기존 단일 상대식 페이더 프로토타입을 Xcode에서 빌드 가능한 상태로 만든다.
- 상대값 계산 단위 테스트를 iPad 시뮬레이터에서 실행한다.
- 발견된 컴파일 또는 프로젝트 구성 오류를 최소 범위로 수정한다.

기준 기기:

- 사용자 실제 기기: 11형 iPad Pro (M1)
- UI 및 시뮬레이터 검증은 가능한 한 동일한 11형 iPad Pro 가로 화면을 기준으로 한다.

완료 조건:

1. `LogicProiPadController` 앱의 iPad 시뮬레이터 빌드가 성공한다.
2. `LogicProiPadControllerTests`의 모든 단위 테스트가 통과한다.
3. 검증에 사용한 Xcode 버전과 결과를 이 문서에 기록한다.

범위 제외:

- Logic Pro와 실제 MIDI 연결 검증
- 감도 수치 튜닝
- 8채널 페이더 확장

검증 기록 (2026-08-05):

- Xcode 26.6 (`17F113`) 사용
- iPad Simulator SDK 26.5 대상 앱 빌드 성공
- Debug 구성에 `ENABLE_TESTABILITY = YES`, `SWIFT_OPTIMIZATION_LEVEL = -Onone` 추가
- 앱과 단위 테스트 번들의 `build-for-testing` 성공
- iOS 26.5 Simulator 런타임 설치 완료
- `iPad Pro (11-inch) (3rd generation)` 시뮬레이터 생성
- 사용자 기기와 같은 11형 iPad Pro(M1) 프로필에서 단위 테스트 실행
- 단위 테스트 4개 통과, 실패 0개, 건너뜀 0개
- 앱 빌드 및 테스트 완료 조건 충족

환경 참고:

- Xcode와 명령행 다운로드가 동일한 Simulator 런타임 UUID를 동시에 등록하면서 `SimDiskImageErrorDomain Code 5 (Duplicate)`가 한 번 발생했다.
- 명령행 다운로드가 정상 완료된 뒤 런타임 등록 상태를 확인했으며, 중복 삭제 없이 정상적으로 시뮬레이터 생성과 테스트가 가능했다.

---

## 21. 다음 작업 목표

### Phase 0 실제 Logic Pro 검증

상태: 완료

목표:

- 실제 11형 iPad Pro(M1)와 Logic Pro 12.3을 Wi-Fi Network MIDI로 연결한다.
- 단일 상대식 페이더의 값 워프 방지, 방향, 정밀도, 속도 감도 및 종료 안전성을 검증한다.
- 자동화 동작은 관찰 항목으로 기록하고 후속 touch-on/touch-off 구현 필요성을 판단한다.

상세 계획과 검증 기록:

- [Phase 0 실제 Logic Pro 검증 계획](docs/phase-0-logic-validation-plan.md)

완료 조건:

1. Network MIDI 지원 코드의 빌드와 단위 테스트가 통과한다.
2. 별도 검증 문서의 실제 Logic 검증 L01~L09가 모두 통과한다.
3. 자동화 관찰 결과와 다음 단계 결정이 문서에 기록된다.

검증 결과 (2026-08-05):

- 실제 11형 iPad Pro 3세대(M1), iPadOS 26.6에서 앱 설치 및 실행 성공
- Wi-Fi Network MIDI를 통해 Logic Pro 12.3에 MIDI 채널 1, CC20 연결 성공
- Controller Assignment를 상대 모드와 2의 보수 포맷으로 구성
- 값 워프 방지, 증가·감소 방향, 미세 조절, 속도 감도, 큰 범위 이동, 터치 종료, 백그라운드 안전, 10분 연결 안정성 검증 통과
- Touch 자동화에서 최초 값 점프 없이 기록되고 손을 뗀 뒤 기록이 멈추는 것을 확인
- Phase 0에는 별도 touch-on/touch-off 메시지가 필요하지 않은 것으로 판단
- 상세 결과는 [Phase 0 실제 Logic Pro 검증 계획](docs/phase-0-logic-validation-plan.md)에 기록

---

## 22. 현재 작업 목표

### Phase 1 MCU 페이더 선택·상대 스와이프

상태: 완료

목표:

- Logic Pro에 Mackie Control로 등록되는 8채널 페이더 프로토타입을 만든다.
- 채널을 선택한 뒤 공용 하단 패드의 좌우 상대 스와이프로 기존 Logic 값에서 증감한다.
- Logic의 14비트 페이더 값과 LCD 트랙 이름을 앱에 반영한다.
- Bank Left/Right와 MCU fader touch를 검증한다.
- iPad 채널 카드 선택을 Logic의 동일 트랙 선택과 동기화한다.

상세 계획과 검증 기록:

- [Phase 1 MCU 페이더 선택·상대 스와이프 계획](docs/phase-1-mcu-fader-swipe-plan.md)

이번 단계에서는 Mute/Solo, Pan, Send, EQ 및 플러그인 제어를 구현하지 않는다. 이 기능들은 검증된 공용 상대 스와이프 구조 위에서 순차적으로 확장한다.

검증 결과 (2026-08-05):

- 8채널 MCU 페이더, LCD 트랙 이름, Bank Left/Right, fader touch 및 채널 Select 구현
- 기존 세로 상대 제스처를 축 독립 구조로 일반화하고 공용 하단 가로 스와이프에 재사용
- 실제 M1 iPad와 Logic Pro 12.3에서 M01~M12 검증 통과
- 실제 기기에서 발견한 Core MIDI 다중 패킷 수신 크래시 수정
- 단위 테스트 22개 및 실제 활성 상태 30분 안정성 검증 통과
- 상세 결과는 [Phase 1 MCU 페이더 선택·상대 스와이프 계획](docs/phase-1-mcu-fader-swipe-plan.md)에 기록

---

## 23. 현재 작업 목표

### Phase 2 PAN·그룹 상대 컨트롤

상태: 구현 중

목표:

- 각 채널에 PAN 카드와 볼륨 카드를 배치하고 MCU LCD 0번 행 문자열을 카드 아래에 표시한다.
- PAN을 기존 공용 하단 패드의 좌우 상대 스와이프로 조작한다.
- 일반 탭은 단일 선택, 한 카드를 누른 상태의 같은 종류 카드 탭은 그룹 추가·해제로 동작한다.
- PAN 그룹과 볼륨 그룹은 서로 섞지 않고 선택된 모든 채널을 같은 상대량으로 조작한다.

상세 계획과 검증 기록:

- [Phase 2 PAN·그룹 상대 컨트롤 계획](docs/phase-2-pan-group-control-plan.md)

이번 단계에서는 Logic의 트랙 그룹을 생성하지 않으며, 앱에서 선택한 여러 채널에 동일한 상대 조작을 전송하는 그룹 컨트롤만 구현한다.

---

## 24. 현재 작업 목표

### Phase 3 CC Lab 멀티패드·XY·프리셋

상태: 구현 중

목표:

- CC Lab을 4개 세로 상대 패드와 하나의 상대 XY 패드로 확장한다.
- 6개 축에 MIDI 채널과 CC/Pitch Bend를 Assign하고 Logic 절대 피드백을 표시한다.
- Assign별 감도·가속·Return 설정과 이름을 가진 여러 프리셋을 저장한다.

상세 계획과 검증 기록:

- [Phase 3 CC Lab 멀티패드·XY·프리셋 계획](docs/phase-3-cc-lab-multipad-plan.md)

---

## 25. 현재 작업 목표

### Phase 4 OSC Mixer 연결 분리 검증

상태: 1채널 프로토타입 구현 중

목표:

- Mixer 제어를 OSC/UDP로 분리하고 Network MIDI를 CC Lab 악기 입력으로 사용한다.
- 선택 트랙 1채널의 상대 볼륨, Touch/Release, 값 및 트랙명 피드백을 먼저 검증한다.
- MCU 수준의 8채널 Fader Bank와 피드백이 가능한 경우에만 OSC Mixer로 확장한다.

상세 계획과 검증 기록:

- [Phase 4 OSC Mixer 검증 계획](docs/phase-4-osc-mixer-validation-plan.md)

검증 결과 Bonjour를 통한 LogicPad 연결은 성공했지만, 내장 LogicPad 플러그인은 앱의 사용자 `/lpic/...` OSC 경로에 반응하지 않았다. 직접 OSC Mixer 확장은 중단하고 기존 MCU를 유지하며 Mac MIDI Bridge의 포트 분리 단계로 전환한다.

### Phase 5 — Mac MIDI Bridge 및 USB 연결

- Wi-Fi 없이 USB/IDAM만으로 iPad와 Mac Bridge가 MIDI를 양방향 교환한다.
- Bridge가 MCU와 Instrument 가상 MIDI 포트를 분리해 Logic의 Mackie Control이 악기 CC를 가로채지 않게 한다.
- 구현 전에 실제 M1 iPad에서 IDAM raw MIDI 왕복을 검증한다.
- [Phase 5 Mac MIDI Bridge 및 USB 연결 계획](docs/phase-5-mac-bridge-usb-plan.md)

구현 결과 Wi-Fi를 끈 M1 iPad에서 USB/IDAM만으로 MCU Mixer와 CC Lab을 동시에 사용할 수 있었다. 메뉴 막대 Bridge의 MCU/Instrument 포트 분리, MCU 양방향 피드백, 앱 복귀, 케이블 재연결 후 IDAM 수동 활성화 복구 및 기존 Network MIDI 회귀 검증을 완료했다.

---

## 26. 현재 작업 목표

### Phase 6 — Mixer 제스처·Keyswitch Grid·화면 공간 개선

상태: 완료

목표:

- 실패한 OSC Lab을 제거하고 MCU Mixer와 CC Lab 중심으로 화면 공간을 재구성한다.
- PAN의 L–R 범위와 현재 위치를 시각화하고, 볼륨 카드 그룹에 Solo/Mute 방향 제스처를 추가한다.
- CC Lab 프리셋의 오른쪽 패널을 XY 또는 Kontakt용 Keyswitch Grid로 선택할 수 있게 한다.

상세 계획과 검증 기록:

- [Phase 6 Mixer 제스처·Keyswitch Grid·화면 공간 개선 계획](docs/phase-6-mixer-keyswitch-ux-plan.md)

검증 결과 (2026-08-06~07):

- 실제 11형 M1 iPad에서 PAN 표시, 단일·그룹 Solo/Mute와 Logic LED 피드백을 확인했다.
- XY/Keyswitch 전환, Kontakt Note 제어, Toggle/Key 및 preset 동작을 확인했다.
- USB 우선 및 Network fallback에서 MCU Mixer와 CC Lab의 기존 기능이 유지됨을 확인했다.
- 임의 외부 키보드 MIDI Learn은 전용 입력 lane이 필요한 후속 저우선도 항목으로 남겼다.

---

## 27. 현재 작업 목표

### Phase 7 — MCU 플러그인 파라미터 Controller

상태: 완료

목표:

- 세 번째 `Controller` 화면에서 선택 트랙의 Insert 1~8을 탐색한다.
- Logic이 제공하는 8개 MCU V-Pot 파라미터를 이름·값·ring 피드백과 함께 표시한다.
- 노브를 상하 상대 드래그로 조작하고 Push, Page, Insert 및 Track 이동을 제공한다.
- Controller를 떠날 때 PAN 모드로 복귀해 기존 MCU Mixer와 충돌하지 않게 한다.

상세 계획과 검증 기록:

- [Phase 7 MCU 플러그인 파라미터 Controller 계획](docs/phase-7-mcu-plugin-controller-plan.md)

검증 결과 (2026-08-06~07):

- M1 11형 iPad 시뮬레이터 전체 테스트와 실제 기기 서명 빌드·설치를 완료했다.
- 실제 Logic에서 Insert 이름, 서드파티 EQ/Compressor 파라미터와 상대 노브 조작을 확인했다.
- Controller 이탈 후 MCU PAN·볼륨 복귀와 USB·Network 양쪽 연결 동작을 확인했다.
