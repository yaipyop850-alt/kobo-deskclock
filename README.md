# kobo-deskclock

Desk clock & Google Calendar plugin for [KOReader](https://github.com/koreader/koreader), made for an old Kobo Aura HD.

KOReader용 책상 시계·달력 플러그인입니다.

- 시계 / 달력+일정 목록 / 전체 달력 / 메모(할 일) 네 화면 (빈 곳 탭으로 전환)
- 구글 캘린더 iCal 비공개 주소 연동(반복 일정, 공휴일, D-day `[D]`), 기기에서 만든 일정을 구글 캘린더로 전송
- 메모를 할 일로 관리, 구글 '내 할 일'과 양방향 동기화 (`apps-script/Code.gs`)
- 잠들 때 달력·오늘 일정·할 일을 화면에 남김, 잠든 동안 정해진 간격으로 깨어나 동기화
- 일정 미리 알림(화면 반전 + 팝업, 잠든 중에도), '동기화 N일 전' 경고
- 기기 메뉴에서 업데이트 확인·이전 버전으로 되돌리기
- 배터리 보호(30%·20% 경고, 15%에서 자동 전원 끄기)와 설정 백업·복원

<!-- latest:start -->
## 최신 버전: v4.3.2 (2026-12-18)

기기에서 메뉴 › 업데이트 확인으로 받습니다(기기 버전은 같은 메뉴에서 ‘기기 vX · 서버 vY’로 확인).
버전·배포 파일 목록은 [`release.txt`](release.txt), 전체 기록은 [`docs/CHANGELOG.md`](docs/CHANGELOG.md)입니다.

### 최근 변경

| 버전 | 날짜 | 변경 내용 |
| --- | --- | --- |
| v4.3.2 | 12/18 | 버전 표기 정리: 진단 정보에 "v4.3.2 · 날짜" 표시, 저장소에 `version.json` 추가(업무 허브가 읽음). 기능 변화 없음 |
| v4.3.1 | 12/11 | 기기가 가끔 안 잠들던 문제 수정: 잠든 동안 자동 동기화·알림으로 깨어난 횟수가 쌓이면 KOReader가 잠들기를 포기하던 것을 막고, 포기해도 다시 잠들기를 시도. 진단 정보에 ‘절전 상태’ 줄 추가 |
| v4.3 | 12/11 | 달력 칸의 시간 일정 점을 작은 글자 점(약 0.5mm)에서 지름 약 1.3mm의 둥근 점으로 키움 |
| v4.2 | 12/3 | 달력 화면 개편: 달력 칸에 종일·여러 날 일정 제목, 오른쪽은 D-day → 오늘 일정 → 할 일(체크 가능), 가로 화면 상태 줄을 달력 아래로 |
| v4.1 | 11/24 | 배터리 보호(30%·20% 경고, 15%에서 자동 전원 끄기), 설정 백업·복원, 플러그인 설정 파일 분리 |
| v4.0 | 11/11 | 메뉴 재구성(‘도구’ 바로 아래), ‘재시작 필요’ 배지, 연속 동기화 실패 안내 |
<!-- latest:end -->

## 설치·사용

처음부터 설치하는 방법(Apps Script, PC 없이 쓰기 주소 넣기 포함)은 설치·사용 가이드에 있습니다:
https://claude.ai/artifact/CsLeEXGm5WFJZSr5xeLCbM

요약: `deskclock.koplugin` 폴더를 기기의 `.adds/koreader/plugins/`에 복사 → 캘린더 주소를
`.adds/koreader/deskclock_urls.txt`에 입력(예시: `deskclock_urls.example.txt`) → KOReader 재시작 →
메뉴 › 도구 › 더 보기 › 책상 시계·달력. **비공개 주소·Apps Script 주소·비밀값은 이 저장소에 올리지 마세요.**

## 개발

- 작업 규칙: `CLAUDE.md` · 인수인계(다시 시작할 때): `docs/HANDOFF.md` · 변경 기록 요약: `docs/CHANGELOG.md`
- 시험 도구(화면 시뮬레이터, 시험 장치): `tools/README.md`

## 업데이트 배포 방식

`release.txt`의 `version`과 `files`를 기기가 읽고, `deskclock.koplugin/` 안의 파일을 내려받아
문법 검사 후 교체합니다. 새 버전을 배포할 때는 코드와 `release.txt`를 함께 올립니다.
