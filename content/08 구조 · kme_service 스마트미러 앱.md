---
title: 08 구조 · kme_service 스마트미러 앱
type: architecture
audience: 개발자
status: 완료
---

> [!info] 이 문서는 — 개발자용
> 미러에서 도는 앱(`~/kme_service`)의 구조를 설명함. 라우팅, 세션의 실체, 전역 컴포넌트가 중심. 모든 기술 주장에는 `파일경로:줄번호` 근거를 붙임.
>
> - 미러 앱은 Electron으로 감싼 CRA(React) 앱이며 HashRouter로 라우팅함.
> - 미러의 "로그인"은 PB 세션이 아니라 localStorage `mirror_user` 스냅샷.
> - 전역 컴포넌트들이 QR·기기동기화·업로드감지를 백그라운드에서 처리함.

## 앱 성격 (Electron + CRA)

미러 앱은 **Create React App(react-scripts) 기반 React 앱**(`kme_service/package.json`). 빌드는 `react-scripts build`이고, 실행은 **`.deb` 패키징 없이 빌드 결과를 로컬 HTTP 서버(`./running` = `npx serve -s build`)로 띄워** 접속하는 방식. `electron-builder` `.deb`·`electron .` 스크립트가 저장소에 있지만 **유튜브 API가 `file://`에서 막혀 실제로는 쓰지 않음** — 이유·절차는 [[10 운영 · 빌드와 배포]].

라우팅은 **HashRouter**를 씀(`App.tsx:76`). 그래서 경로가 `#/...` 형태이며, dev 서버는 `http://localhost:3001`에서 뜸([[13 운영 · 자주 하는 작업 레시피]]).

## 라우팅 구조

모든 라우트가 **공개**이며, 일부만 `RequireMirrorUser`로 로그인을 요구함(`App.tsx:90-166`).

| 경로 | 컴포넌트 | 비고 |
|---|---|---|
| `/` · `/waiting` · `/main` | Home · Waiting · Main | 홈·대기·메인 |
| `/convenience` | Training | **홈의 'Training' 허브** (이름≠경로) |
| `/contents_vending` | ContentsVending | Class 허브 |
| `/contents_vending/mode` | ContentsVendingMode | 🔒 RequireMirrorUser |
| `/contents_vending/free` | ContentsVendingModeFree | 🔒 RequireMirrorUser |
| `/mode_youtube` · `/player/mode_youtube/:id` | ModeYoutube · PlayerYoutube | 유튜브 |
| `/mode_videopractice` · `/player/mode_videopractice/:id` | ModeVideopractice · PlayerVideopractice | 내 영상 |
| `/mode_record` · `/player/mode_record` | ModeRecord · PlayerRecord | 촬영 |
| `/test` · `/test/view/:recordId` | Test · TestViewer | 포메이션 뷰어·재생 |
| `/player/contents_vending/:id` | ContentsVendingPlayer | 🔒 강의 재생 |
| `/player/mode_kpop_onoz/:id` | ContentsVendingPlayer | 🔒 **레거시** 재생 경로 (같은 컴포넌트) |
| `/video/info/:id` · `/loading/:id` | Info · Loading | 기타 |

**레거시 리다이렉트** (`App.tsx:133,138`): `/mode_formationview` → `/mode_record`, `/mode_kpop_onoz` → `/contents_vending/mode`. 매칭 실패는 `/`로 보냄(`App.tsx:166`).

## 세션과 "로그인"의 실체

미러의 "로그인"은 PocketBase 세션이 아니라 **localStorage `mirror_user` 스냅샷**. 인증이 필요할 때만 `mirrorId.token`으로 임시 클라이언트를 만듦(아래).

### `mirror_user` 스냅샷 생명주기

**생성되는 2경로**

1. **devices 폴링 하이드레이션** — `GlobalMirrorConnection`이 `devices.current_user`를 읽어 해당 users를 조회하고 `mirror_user`에 저장(`GlobalMirrorConnection.tsx:379-400`).
2. **mirrorId realtime** — 화면 컴포넌트가 `mirrorId`를 구독하다 `user`가 채워지면 users를 조회해 저장(`Mode.tsx:517-541`; Main·Training도 유사 `persistMirrorUser`).

**소멸되는 경로**

- 폰이 연결 해제해 `devices.current_user`가 비면 제거(`GlobalMirrorConnection.tsx:405-413`).
- `mirrorId`가 `busy·user·token` 모두 빈 값으로 오면(disconnect) 제거(`GlobalMirrorConnection.tsx:466-476`).
- 미러 `s` 키 로그아웃 시 제거(`GlobalLogoutKey.tsx:21`).
- 로그아웃 진행 중에는 `shouldBlockMirrorUserHydration()`으로 재수화를 막음(`GlobalMirrorConnection.tsx:354`).

## mirrorId.token으로 임시 인증하는 지점들

`mirror_user`는 인증 토큰이 아니므로, **쓰기 작업이 필요한 곳**에서는 `mirrorId.token`(폰 세션 토큰)을 읽어 임시 인증 클라이언트를 만듦.

- **포메이션 뷰어(Test)** — `mirrorId.token`으로 owner를 확정해 `formation_projects_v2`를 조회(`Test.tsx:643-668`).
- **녹화 업로드(Mode_Record)** — `mirrorId.getOne`의 token으로 `uploadPb.authStore.save` 후 `training_recordings` 생성(`Mode_Record.tsx:546-563,582`).
- **사용 로그 기록(usageSessionLog)** — 사용 세션 기록도 미러 유저 기준으로 남김(`usageSessionLog.ts`; 인증 경로 세부는 확인 여지).

## 전역 컴포넌트 (App.tsx 상단)

`SessionProvider`가 전체를 감싸고, 그 안에 상주 컴포넌트가 나란히 있음(`App.tsx:77-87`).

- **SessionProvider (SessionContext)** — 로그인/로그아웃 상태 처리와 조이스틱 s키(`ㄴ`) 즉시 로그아웃을 담당. **8분 무활동 자동 로그아웃은 GlobalUserAvatar 담당**(아래).
- **GlobalUserAvatar** — 로그인 사용자 아바타 표시 + **현역 8분 무활동 자동 로그아웃**. `mirror_user` 기준으로 8분 타이머를 돌리고(`GlobalUserAvatar.tsx:49`), 어떤 입력이든 감지되면 리셋(`:306-317`), 3분/1분/30초 전 경고 표시 후 0초에 `kme-force-logout` 이벤트를 쏨(`:268-294`). 남은 시간은 화면 우하단에 **아주 작은 분:초 디버그 표시**로 노출됨(`:335-336` `inactivityDebugLabel`, 개발자·운영 확인용으로 의도적으로 작게).
- **GlobalMirrorConnection** — QR 표시와 기기 동기화. `mirrorId` realtime + `devices` 2초 폴링(`GlobalMirrorConnection.tsx:426-428,458`).
- **UploadListener** — 업로드 감지 후 재생 화면으로 자동 이동(아래).
- **GlobalLogoutKey** — `s` 로그아웃 / `h` 로그인 QR 호출 / `kme-force-logout` 처리(`GlobalLogoutKey.tsx:216-244`).
- **GlobalButtonSfx** — 버튼 효과음, 로그인·FAQ QR 키의 클릭음 억제(`GlobalButtonSfx.tsx:106-110`).
- **MediaBaseBootstrap** — 로컬 미디어 base URL 초기화(`localMedia.ts:9,36`).
- **AutoHideCursor / Mode2IdleReturnToWaiting** — 커서 자동 숨김 / 대기 모드 2번일 때 16분 유휴 시 대기화면 복귀(`Mode2IdleReturnToWaiting.tsx:5`, 아래 "대기 모드" 참고).
- **UsageSessionTracker** — 사용 세션 로깅(`usageSessionLog.ts`).

## 업로드 감지 (UploadListener)

부팅 시 `mirrorId`가 없으면 **선제 생성**함(`UploadListener.tsx:99-119`) — 그래야 Home이 즉시 QR을 그림.

`mirror_user`가 있을 때만 반응함(`UploadListener.tsx:137-141`) — 공개 쓰기가 화면을 하이재킹하는 것을 막음. 감지 대상은 둘.

- `video_youtube` create → `/player/mode_youtube/:id`(`UploadListener.tsx:176-188`)
- `video_smartmirror` create/update + `processed` → `/player/mode_videopractice/:id`(`UploadListener.tsx:194-216`)

realtime 구독에 더해 **2.5초 폴링 catchup**이 돌고, `localStorage`의 handled/cursor 값으로 같은 항목으로 두 번 이동하는 것을 막음(`UploadListener.tsx:221-319`). 포메이션(`formation_projects_v2`)은 **감지 대상이 아님**([[07 구조 · PocketBase 컬렉션 사전]]).

## 로컬 미디어 캐시

Class 강의(`video_kpop_onoz`)는 네트워크 대신 **미러 로컬 미디어**로 재생함.

- base URL은 `MediaBaseBootstrap`이 설정하고, `localIndexUrl`·`localThumbUrl`·`localVideoUrl`로 접근함(`localMedia.ts:36,67-88`).
- `Mode`가 로컬 인덱스에서 목록을 읽고, 없으면 미디어 서버로 폴백함(`Mode.tsx:421-462`).
- 로컬 미디어 준비는 스크립트로 함: `init_local_media_dirs.sh` → `sync_video_kpop_onoz_local.mjs` → `setup_local_media_links.sh`, 개발 확인용 `local_media_server.mjs`(`kme_service/README.md`, [[13 운영 · 자주 하는 작업 레시피]]).

## 대기 모드 (Waiting)

대기 화면(`/waiting`)에는 **두 가지 모드**가 있고, 대기 화면에서 키보드 `1`/`2` 키로 전환함(`Waiting.tsx:74-81`; 조이스틱에는 숫자 버튼이 없어 셋톱 PC에 키보드를 연결해 조작). 선택값은 `localStorage("kme_standby_mode")`에 저장되어 재부팅 후에도 유지됨(`standbyMode.ts:3,28-35`).

- **모드 1 (기본값)** — 대기 진입 후 **30분**(`STANDBY_AUTO_EXIT_SEC`, `Waiting.tsx:30`)이 지나면 자동으로 `/main`으로 복귀(`Waiting.tsx:101-104`).
- **모드 2** — 자동 복귀 없이 **영구 대기**. 대신 `Mode2IdleReturnToWaiting`이 메인 등 대상 화면에서 **16분** 무활동 시 다시 대기 화면으로 되돌림(`Mode2IdleReturnToWaiting.tsx:5-7`).

모드 2는 "화면이 너무 밝다"는 설치처 항의에 대응해 만든 것. **설치처별 운영 기준은 [[13 운영 · 자주 하는 작업 레시피]]의 "대기 모드 운영 기준"** 참고.

## 8bitdo 미니조이스틱 키 매핑

미러는 8bitdo 미니조이스틱(키보드 입력으로 인식)으로 조작함. 표기는 **실제 버튼 (전송 키)** 형식. 로그인·QR 관련 주요 버튼만 정리하면:

| 버튼 (전송 키) | 동작 | 근거 |
|---|---|---|
| 하트 ♥ (`s`/`ㄴ`) | 홈으로 이동 (내부적으로는 로그아웃) | `GlobalLogoutKey.tsx:216,226` |
| X (`h`/`ㅗ`) | (비로그인 시) 로그인 QR 호출 / (플레이어) 좌우 반전 | `GlobalLogoutKey.tsx:217,230-234`, `Player_Youtube.tsx:811-814` |
| Y (`i`/`ㅑ`) | FAQ QR 표시 | `GlobalMirrorConnection.tsx:536`, `GlobalButtonSfx.tsx:106` |

방향·선택·뒤로가기 등 전체 키 매핑과 커스텀 USB 리시버 이력은 [[15 부록 · 8bitdo 미니조이스틱 조작키]]에서 다룸.

## 주요 페이지

- **Home / Waiting / Main** — 진입·대기·메인 화면. Waiting은 대기 모드 1/2를 가짐(위 "대기 모드").
- **Training(`/convenience`)** — 연습 허브. 카드 4개, 비로그인 시 팝업 QR(`Training.tsx:234-237,385`).
- **ContentsVending(`/contents_vending`)** — Class 허브. 클래스 시작하기·무료 체험(`ContentsVending.tsx:299-310`).
- **Mode(`/contents_vending/mode`)** — 강의 목록·이용권 차감(`Mode.tsx:585-674`).
- **Test / TestViewer(`/test`)** — 포메이션 뷰어·재생.
- **Mode_Record(`/mode_record`)** — 촬영·녹화([[05 여정 · 촬영 및 저장]]).

## 관련 문서

- 컬렉션 필드 상세 → [[07 구조 · PocketBase 컬렉션 사전]]
- 로그인·연결 사용자 흐름 → [[02 여정 · QR 로그인과 기기 연결]]
- 서버·웹앱 쪽 → [[09 구조 · kme_server 서버와 웹앱]]
- 조이스틱 전체 키·하드웨어 → [[15 부록 · 8bitdo 미니조이스틱 조작키]]
- 대기 모드 운영 기준 → [[13 운영 · 자주 하는 작업 레시피]]
