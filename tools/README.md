# 시험 도구

실기기에 올리기 전에 돌리는 시뮬레이터와 시험 장치입니다. 예시 데이터는 모두 가상입니다(학생A 등).

필요: `luajit`, `python3` + Pillow, Noto Sans CJK 글꼴(`/usr/share/fonts/opentype/noto/NotoSansCJK-*.ttc`), `node`(할 일 시험).

## 릴리스 점검

`python3 tools/check_readme.py` — README 최신 버전 표시·release.txt·dc_store.lua·CHANGELOG의 버전이 서로 맞는지 확인(배포 전 실행).

## 화면 시뮬레이터 (`sim/`)

`render.lua`가 실제 `dc_widget.lua`를 KOReader 위젯 흉내 위에서 실행해 그리기 명령을 내보내고,
`render.py`가 PNG로 그립니다. KOReader의 레이아웃 규칙(그룹 크기 캐시, FrameContainer 크기)을 따라 합니다. `FrameContainer`의 `radius`(둥근 모서리)는 v4.3부터 그립니다(그 전에는 네모로 그려져 둥근 점·배지 모양을 못 봤음).

```
cd tools/sim
luajit render.lua . <폭> <높이> <clock|calendar|month|memo|sleep|pick> <UTC epoch> out.txt
python3 render.py out.txt out.png <폭> <높이>
```

환경 변수: `MEMO_DATA=1`(메모·보낼 일정 예시), `MANY_TODO=1`(할 일 12개), `POPUP=1`(할 일 팝업, `POPUP_TICK`/`POPUP_PAGE`/`POPUP_OUT`),
`TAP_TEST=1`, `CLOCK_TAP=1`, `HOLD_TEST=1`(터치 시험), `DAYPOP=1`(전체 달력 날짜 팝업, `DAYPOP_OFFSET=n`일 뒤, `DAYPOP_TICK`), `SLEEP_POPUP=1`/`SLEEP_POPUP_RESUME=1`(팝업을 띄운 채 잠들기·깨기), `WAKE_TEST=1`(잠든 동안 자동 동기화 흐름: 예약·깨어남·재예약·배터리 하한·사용자 깨움),
환경 변수 `STALE_DAYS=3`(마지막 동기화 N일 전 → 경고 배지), `MONTH_HIDE="아침 조회"`(전체 달력 숨김 단어)는 모든 화면 렌더링에 함께 쓸 수 있음.
`SYNC_FLOW=1`(동기화 버튼·'동기화 N일 전' 배지 탭 → Wi-Fi → store:sync → 마무리까지 한 바퀴; `SYNC_TAP=badge`, `SYNC_WIFI=off`),
`SYNC_FAIL=1`(SYNC_FLOW와 함께: 연속 실패 안내), `RESTART=1`(설치 후 재시작 안 함 → '재시작 필요' 배지; SYNC_FLOW와 함께면 배지 탭 시험),
`TITLE_SYNC=1`(전체 달력 제목 터치 → 동기화, 제목 옆은 화면 전환),
`ALARM_TEST=1`(일정 미리 알림: 할 일 시각 해석, 알림 시점 여러 개·늦게 한꺼번에 울릴 때 한 번만, 잠든 동안 알림·동기화 깨우기 순서, 깨어 있을 때 알림, 한 번만 울림, 배터리 하한; 알림 팝업이 뜬 잠든 화면을 출력 파일로 그림 — 2026-11-04 05:00 UTC 기준),
`TAP_DAY=2026-12-14`(달력 화면에서 그 날짜 탭 → 오른쪽이 그날 일정, v4.2), `TODO_TAP=check|open`(달력 화면 할 일 네모 칸/글 탭, v4.2),
`UNEXPECTED_TEST=1`(KOReader의 '예상치 못한 깨어남' 횟수 규칙 흉내: 전원 버튼 없이 30번 깨어나도 횟수가 쌓이지 않는지, 포기 신호 때 3번까지 다시 잠들기, v4.3.1), `PLUGIN_DIR`(다른 플러그인 폴더), `BATT_CAP=25`(배터리 25%·충전 아님 표시), `BATT_OFF_WAKE=1`(sleep: 15% 이하로 잠들 때 상태 줄), `URLS_HAD_FILE=1`(주소 파일이 없는 복사본에서 '주소 파일 없음').

경고 창 미리보기: `python3 dialog_overlay.py in.png out.png info|confirm "문구\\n…" ["취소|확인"]` — KOReader 기본 창을 흉내 낸 그림(실제 모양과 조금 다름).

회귀 시험: 날짜 여러 개 × 모든 화면 × 1080x1440/1440x1080을 그려 오류와 `overflow`(화면 밖 글자)가 없는지 봅니다.

**시뮬레이터가 못 보는 것**: 전자잉크 화면 갱신 범위, Wi-Fi·네트워크, 실제 글꼴 폭, 처리 속도. 이 부분은 실기기에서 확인합니다.

## 시험 장치 (`tests/`)

| 파일 | 내용 |
| --- | --- |
| `tasks_sync_test.lua` + `tasks_fake_appsscript.js` | 실제 `apps-script/Code.gs`를 가짜 구글 할 일 API에 붙여, 기기↔할 일 양방향 동기화(충돌 시 기기 우선) 시험 |
| `memo_send_test.lua` | 기기에서 만든 일정 보내기(302 리디렉션, 틀린 키, 재전송 중복 방지, 정리) |
| `network_test.lua` | 메뉴 동작의 Wi-Fi/인터넷 대기(연결됨, DNS 지연, Wi-Fi 켜기, 시간 초과) |
| `battery_test.lua` | 배터리 보호(v4.1): 30·20% 경고 한 번씩, 충전 시 초기화, 15% 카운트다운(충전기 취소·10분 미루기·동기화 대기·잠든 중 즉시), 백업 쓰기·되읽기·주소 없는 백업으로 덮지 않기·복원 |
| `store_settings_test.lua` | 설정 파일 분리(v4.1): 첫 실행 이전, KOReader 원본 보존, '주소 파일 없음' 안내 세 가지 |

```
W=$(mktemp -d); mkdir -p $W/data
luajit tools/tests/tasks_sync_test.lua $W
luajit tools/tests/memo_send_test.lua $W
luajit tools/tests/network_test.lua
luajit tools/tests/battery_test.lua $W
luajit tools/tests/store_settings_test.lua $W
```

## 메뉴 미리보기 (`sim/menu_dump.lua`, `sim/menu_draw.py`)

실제 `main.lua`의 메뉴 정의를 읽어(다른 KOReader 모듈은 빈 껍데기로 대신) 메뉴 트리를 내보내고, 그림으로 그립니다.

```
cd tools/sim
luajit menu_dump.lua <scratch> > menu.txt
python3 menu_draw.py menu.txt menu.png
```

