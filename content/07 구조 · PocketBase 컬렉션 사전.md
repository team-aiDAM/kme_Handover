---
title: 07 구조 · PocketBase 컬렉션 사전
type: reference
audience: 개발자
status: 완료
---

> [!info] 이 문서는 — 개발자용
> 이 시스템의 유일한 연동 지점인 PocketBase의 주요 컬렉션과 관계를 정리함. 모든 필드 주장에는 `파일경로:줄번호` 근거를 붙임.
>
> - 두 클라이언트는 이 컬렉션들을 읽고 써서 상태를 주고받음.
> - 핵심 축은 `users`–`devices`–`mirrorId`의 로그인·기기연결 삼각형.
> - 콘텐츠는 `video_youtube`, `video_smartmirror`, `formation_projects_v2`, `video_kpop_onoz`에 나뉘어 저장됨.

## ER 다이어그램

```mermaid
erDiagram
    users ||--o| devices : "current_user"
    users ||--o{ mirrorId : "user"
    users ||--o{ video_youtube : "user"
    users ||--o{ formation_projects_v2 : "owner"
    users ||--o{ training_recordings : "user"
    users ||--o{ sessions : "users"
    users }o--o{ video_kpop_onoz : "purchased_contents"
    devices ||--o{ video_youtube : "device"
    mirrorId |o..o{ video_smartmirror : "mid (문자열 매칭)"
    mirrorId |o..o| devices : "mid (문자열 매칭)"

    users {
        string id
        number tickets
        relation purchased_contents
    }
    devices {
        string id
        string device_key
        string mid
        relation current_user
    }
    mirrorId {
        string id
        bool busy
        relation user
        string token
        string sid
    }
    video_youtube {
        string mid
        string video_link
        relation user
        relation device
    }
    video_smartmirror {
        string mid
        file video
        bool processed
    }
    video_kpop_onoz {
        string id
        string name
    }
    formation_projects_v2 {
        string project_key
        relation owner
        string snapshot
        file bgm_audio
        file ref_video
    }
    training_recordings {
        relation user
        string mirror_id
        file video
        string status
    }
    sessions {
        relation users
        datetime startedAt
        number spentMin
    }
```

핵심 축은 `users`–`devices`–`mirrorId` 삼각형. 기기↔유저 잠금은 **`devices.current_user` 한 곳**으로 판단(`deviceBinding.ts` `enforceUserDeviceLock`)하고, `mirrorId.user`/`token`은 미러가 로그인을 감지하는 일회성 신호(`ScanPage.tsx:271-278`).

> [!warning] `mid`는 PocketBase 관계가 아니라 문자열 필드
> `devices`·`video_youtube`·`video_smartmirror`가 `mirrorId`와 이어지는 `mid`는 **관계(relation)가 아닌 문자열 매칭**(점선으로 표시). 그래서 `mid` 값 정합성은 앱 코드가 직접 관리함. `video_smartmirror`는 `mid`당 1개만 upsert되고 `user` 관계가 없음(`VideoUploadPage.tsx:227-247`).

> [!tip] 과금 관련 필드가 두 갈래
> Class 이용권은 `users.tickets`와 `users.purchased_contents`(→ `video_kpop_onoz`)로 관리됨(`Mode.tsx:648-654`). 옛 시간제·게스트 과금 필드(`users.remainingMinutes`/`remainingContentTickets`)와 `sessions`·`videos` 컬렉션은 **PB에만 남아 있고 현재 코드는 참조하지 않음**(users 소단원 참고).

> 표기: **w** = 쓰는 쪽, **r** = 읽는 쪽. **폰** = 폰 웹앱, **미러** = 스마트미러 앱, **서버** = Express.

## users

**역할**: 사용자 계정. 로그인·이용권·프로필이 모여 있음(레거시 시간제 필드 포함).

| 필드 | 뜻 | 근거 |
|---|---|---|
| `tickets` | Class 이용권 수 | `HomePage.tsx:252`, `Mode.tsx:651` |
| `purchased_contents` | 구매한 강의(→video_kpop_onoz) | `Mode.tsx:382,651-653` |
| `remainingMinutes` | (레거시) 남은 이용 시간(분) · **코드 미참조** | — |
| `remainingContentTickets` | (레거시) 시간제/게스트 콘텐츠 카운트 · **코드 미참조** | — |
| `name`·`nickname`·`phoneNumber`·`age` | 프로필 | `pocketbaseOAuth.ts:540-543`, `HomePage.tsx:386-394` |

- **w**: 폰(이용권 충전 `HomePage.tsx:252`), 미러(구매 `Mode.tsx:651`)
- **r**: 폰·미러 모두

### 과금 필드: 현역 1개 + 레거시 1개 (중요)

users에는 **서로 다른 두 과금 체계의 필드**가 공존하는데, 현재 살아있는 것은 하나뿐.

- **Class 이용권 (현역)** — `tickets`(보유 수) + `purchased_contents`(산 강의 목록). 폰 결제로 충전, 미러 시청 시 차감(`Mode.tsx:648-654`).
- **시간제·게스트 (레거시)** — `remainingMinutes` + `remainingContentTickets`. **현재 코드는 이 필드를 읽거나 쓰지 않음**(필드는 PB에만 잔존). Training은 무제한 무료이며 시간제 과금은 쓰지 않음(운영 확인 2026-07-09).

> [!warning] 레거시 코드에 속지 말 것
> `SessionContext`의 시간 차감 로직을 보고 "미러에 이용 시간 한도가 있다"고 오해하기 쉬움. 실제 동작하는 것은 **8분 무활동 자동 로그아웃**(`GlobalUserAvatar.tsx:49,288-294` → `kme-force-logout` 이벤트)뿐.

## devices

**역할**: 미리 등록된 **물리 미러 기기**. 영구적인 기기 식별·잠금의 기준.

| 필드 | 뜻 | 근거 |
|---|---|---|
| `device_key` | 기기 고유 키(QR·주소에 실림) | `deviceBinding.ts:110-122` |
| `mid` | 현재 연결된 연결 신호 id(문자열) | `GlobalMirrorConnection.tsx:314,335` |
| `current_user` | 현재 잠긴 사용자(→users). **기기↔유저 잠금의 단일 원천** | `deviceBinding.ts` `enforceUserDeviceLock` |
| `name` | 기기 표시 이름 | `GlobalMirrorConnection.tsx:317` |

- **w**: 폰(잠금 시 `current_user` 설정, 해제 시 null — `deviceBinding.ts`), 미러(강제 해제 `GlobalMirrorConnection.tsx:366-367`)
- **r**: 미러(2초 폴링 `GlobalMirrorConnection.tsx:312-314`), 폰(현재 바인딩 조회 `deviceBinding.ts` `findDeviceByCurrentUser` — `HomePage`·`YouTubeUploadPage`)
- **주의**: `device_key`가 저장값과 다르면 연결 거부(`deviceBinding.ts:158-160`). devices 레코드는 앱이 만들지 않고 **미리 등록**돼 있어야 함(등록 안 되면 "등록이 안된 기기" `GlobalMirrorConnection.tsx:416`).

## mirrorId

**역할**: **일회성 연결 신호.** 미러가 만들고, 폰이 여기에 로그인 정보를 적으면 미러가 로그인을 감지함.

| 필드 | 뜻 | 근거 |
|---|---|---|
| `busy` | 연결 진행 중 표시 | `ScanPage.tsx:274`, `UploadListener.tsx:105` |
| `user` | 연결된 사용자 id | `ScanPage.tsx:272` |
| `token` | **폰의 PB 세션 토큰** | `ScanPage.tsx:273`, `pocketbaseOAuth.ts:124` |
| `sid` | 세션 구분자(QR 세션 매칭) | `ScanPage.tsx:276`, `Mode.tsx:499` |

- **w**: 미러(생성 `UploadListener.tsx:105`, 해제 시 비움 `GlobalMirrorConnection.tsx:370`), 폰(연결 시 user·token·sid 기록 `pocketbaseOAuth.ts:122-129`, `ScanPage.tsx:271-278`)
- **r**: 미러(realtime 구독 `GlobalMirrorConnection.tsx:458`)
- **주의**: `token`에 **폰의 로그인 토큰이 그대로** 실림. 미러는 필요할 때 이 토큰으로 임시 인증 클라이언트를 만듦([[08 구조 · kme_service 스마트미러 앱]]).

## 연결의 이중 구조: mirrorId vs devices

이 시스템의 핵심 설계. **두 가지가 역할이 다름.**

- **`devices`** = **영구 잠금.** "이 계정은 이 기기에 묶였다"를 오래 유지함. `current_user` **한 필드**가 잠금의 단일 원천(`deviceBinding.ts` `enforceUserDeviceLock`).
- **`mirrorId`** = **일회성 신호.** "지금 이 로그인 시도를 감지하라"는 순간적 신호.

미러의 `GlobalMirrorConnection`이 둘을 **서로 다른 주기로** 동기화함. `mirrorId`는 **realtime 구독**(즉시 `:458`), `devices`는 **2초 폴링**(백업 `:426-428`). 로그인 감지가 안정적인 이유가 이 이중화.

## video_youtube

**역할**: 폰이 올린 유튜브 링크. 미러가 감지해 자동 재생함.

| 필드 | 뜻 | 근거 |
|---|---|---|
| `video_link` | 유튜브 URL | `YouTubeUploadPage.tsx:157-161` |
| `mid` | 대상 미러(문자열) | `YouTubeUploadPage.tsx:159` |
| `user`·`device` | 올린 사용자·기기 | `YouTubeUploadPage.tsx:166-173` |

- **w**: 폰(`YouTubeUploadPage.tsx:161`) / **r**: 미러(realtime 구독 + 폴링, `mid` 필터 `UploadListener.tsx:176-188`)

## video_smartmirror

**역할**: 폰이 올린 내 영상. `mid`당 **1개만** 유지됨.

| 필드 | 뜻 | 근거 |
|---|---|---|
| `mid` | 대상 미러(문자열) | `VideoUploadPage.tsx:222` |
| `video` | 영상 파일 | `VideoUploadPage.tsx:225` |
| `processed` | 재생 준비 완료 플래그 | `VideoUploadPage.tsx:224,288` |

- **w**: 폰(PB REST로 직접 upsert, 있으면 PATCH `VideoUploadPage.tsx:227-247`), 서버(`/api/video_upload` ffmpeg 변환 경로도 존재 `server.js:1120`)
- **r**: 미러(realtime + 폴링 `UploadListener.tsx:194-216`)
- **주의**: `user` 관계가 **없음.** 미러는 `mid` 필터 + `processed` 플래그로만 반응함.

## formation_projects_v2

**역할**: 포메이션(대형) 프로젝트. 다른 업로드와 달리 **`mid`가 아니라 `owner`(사용자)** 기준.

| 필드 | 뜻 | 근거 |
|---|---|---|
| `project_key` | 프로젝트 식별자 | `storage.ts:1041` |
| `owner` | 소유 사용자(→users) | `storage.ts:388-390` |
| `snapshot` | 대형 전체 데이터(JSON 문자열) | `storage.ts:1046` |
| `member_count`·`formation_count`·`schema_version` | 요약 메타 | `storage.ts:1042-1045` |
| `youtubeLinks`·`bgm_audio`·`ref_video` | 참고 링크·음원·영상 파일 | `storage.ts:1047`, `:1447`, `:1593` |

- **w**: 폰(2.6초 디바운스 동기화 `storage.ts:12,1771-1793`) / **r**: 미러 포메이션 뷰어가 `owner`로 조회(`Test.tsx:855-889`)
- **주의**: **UploadListener 감지 대상이 아님.** 미러가 자동으로 띄우지 않고 뷰어에서 직접 불러옴([[03 여정 · Training - 유튜브·내 영상·포메이션]]).

## video_kpop_onoz

**역할**: Class(유료 강의) 콘텐츠 목록. `users.purchased_contents`가 이 컬렉션을 가리킴(`Mode.tsx:382`).

- 실제 강의 **재생은 미러 로컬 미디어 캐시**로 함. 미러는 로컬 인덱스에서 목록을 읽고(`Mode.tsx:421-462`), 로컬에 없으면 미디어 서버로 폴백함.
- 콘텐츠는 운영 스크립트로 업로드함(`scripts/upload_video_kpop_onoz.mjs`, [[13 운영 · 자주 하는 작업 레시피]]).
- **주의**: PB 컬렉션과 **미러 로컬 미디어가 병행**됨. 로컬 미디어 구조는 [[08 구조 · kme_service 스마트미러 앱]] 참고.

## training_recordings · photo_captures

**역할**: 미러에서 만든 **녹화 영상**(training_recordings)과 **캡처 사진**(photo_captures).

| training_recordings 필드 | 뜻 | 근거 |
|---|---|---|
| `user` | 촬영 사용자(→users) | `Mode_Record.tsx:583` |
| `mirror_id` | 촬영한 미러(문자열) | `Mode_Record.tsx:584` |
| `recorded_at`·`duration_sec`·`status` | 촬영 시각·길이·상태 | `Mode_Record.tsx:585-588` |
| `video` | 녹화 파일 | `Mode_Record.tsx:589` |

- **w**: 미러(업로드 시 `mirrorId.token`으로 임시 인증 `Mode_Record.tsx:546-559,582`)
- **r**: 서버(변환 `server.js:1366`, 메일 `server.js:1414`), 폰(메일 전송 요청)
- `photo_captures`는 사진 전송에 쓰임(`server.js:1458` `/api/pictures/:id/email`, [[05 여정 · 촬영 및 저장]]).

## sessions (레거시 — 시간제 이용 기록)

**역할**: 옛 시간제 체계의 이용 시간 로그. **현재 코드는 이 컬렉션을 읽거나 쓰지 않음**(PB에만 잔존). 현역 사용 로그는 `usage_sessions` 쪽.

| 필드 | 뜻 | 근거 |
|---|---|---|
| `users` | 사용자(→users) | `SessionContext.tsx:315` |
| `startedAt`·`endedAt` | 시작·종료 | `SessionContext.tsx:316-317` |
| `spentSec`·`spentMin` | 사용 시간 | `SessionContext.tsx:318-319` |

- **w/r**: 없음(현재 코드 미참조). 위 users의 시간제 필드와 짝을 이룸.
- 현역 사용 로그는 `usage_sessions` 컬렉션(`usageSessionLog.ts:199`).

> [!note] 다른 레거시 컬렉션
> `videos` 컬렉션도 PB에 존재하나 **현재 코드는 참조하지 않음**(옛 비디오 상세 페이지에서만 쓰던 레거시).

## 관련 문서

- 로그인·연결 흐름 → [[02 여정 · QR 로그인과 기기 연결]]
- 미러가 이 컬렉션들을 어떻게 쓰는지 → [[08 구조 · kme_service 스마트미러 앱]]
- 서버 API가 이 컬렉션들을 어떻게 쓰는지 → [[09 구조 · kme_server 서버와 웹앱]]
