# Logic Pro iPad Controller

Logic Pro의 현재 값을 덮어쓰지 않고 손가락 이동량만 전송하는 iPad용 상대식 MIDI 컨트롤러다.

## 현재 구현 범위

- iPadOS 17 이상
- 단일 수직 상대식 페이더
- 터치 시작 시 MIDI 무전송
- 이동 속도 기반 감도 프로필 3종
- Core MIDI 출력 대상 선택
- CC20 상대값 송신 및 진단값 표시

## Logic Pro 연결

1. Mac과 iPad가 사용할 MIDI 연결을 구성한다.
2. 앱의 `MIDI Output`에서 Mac으로 연결된 대상을 선택한다.
3. Logic Pro에서 조절할 채널 Volume의 Controller Assignment 학습을 시작한다.
4. 앱 페이더를 움직여 CC20을 학습시킨다.
5. Expert View에서 입력값 모드를 `Relative`로 설정한다.
6. 위로 움직일 때 증가하고 아래로 움직일 때 감소하는지 확인한다.

현재 상대값 인코딩은 2의 보수 방식이다. 양수 `1...63`, 음수 `127...65`를 사용한다.

## 개발 환경

전체 앱 빌드와 테스트에는 Xcode가 필요하다. 프로젝트의 최소 배포 대상은 iPadOS 17.0이다.
