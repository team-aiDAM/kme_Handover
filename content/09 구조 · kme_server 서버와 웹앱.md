---
title: 09 구조 · kme_server 서버와 웹앱
type: architecture
audience: 개발자
status: 완료
---

> [!info] 이 문서는 — 개발자용
> 서버 레포(`~/kme_server`)의 구조를 설명함. Express API, 폰 웹앱(Vite), 결제 정적 페이지가 중심. 모든 기술 주장에는 `파일경로:줄번호` 근거를 붙임.
>
> - 한 레포 안에 Express 서버, 폰 웹앱 소스, 결제 정적 페이지가 함께 있음.
> - 폰 웹앱은 `pb_public/kme/app`에서 빌드해 `pb_public/kme`로 서빙됨.
> - 결제 성공 페이지는 React 밖의 별도 정적 HTML.

## 저장소 구조

한 레포 안에 서버·폰 웹앱·결제 페이지·운영 스크립트가 함께 있음(`HANDOVER.md` §3).

| 경로 | 역할 |
|---|---|
| `server.js` | 루트 Express. 커스텀 API·프록시·정적 서빙 |
| `Dockerfile` · `fly.toml` | 컨테이너 정의 · Fly 배포 설정 |
| `pb_public/kme/app` | 폰 웹앱 **소스**(Vite+React) |
| `pb_public/kme` | 실제 **서빙 정적 파일** |
| `pb_public/kme/pay` | 결제 성공/실패 정적 페이지 |
| `pb_data` | PocketBase 데이터(볼륨) |
| `pb_migrations` | 마이그레이션(현재 비어 있음) |
| `scripts` | K-pop 업로드·백필 등 운영 스크립트 |

## Express API 목록

`server.js`가 직접 처리하는 커스텀 엔드포인트(프록시 `/_`·`/api` 이전에 매칭, [[06 구조 · 전체 아키텍처]]).

| 경로 | 용도 | 사용처 | 근거 |
|---|---|---|---|
| `POST /api/confirm` | Toss 결제 최종 승인 | 홈 인앱 결제 | `server.js:1611` |
| `POST /api/video_upload` | 내 영상 업로드→`video_smartmirror`(ffmpeg) | 폰 내 영상 | `server.js:1120` |
| `POST /api/video_transcode` | 영상 변환(범용) | 서버 내부 | `server.js:1504` |
| `POST /api/recordings/:id/transcode` | 녹화물 변환 트리거 | 미러 촬영 | `server.js:1366` |
| `GET /api/recordings/:id/transcode` | 변환 상태 조회 | 미러 촬영 | `server.js:1384` |
| `POST /api/recordings/:id/email` | 녹화물 메일 전송 | `record_send.html` | `server.js:1414` |
| `POST /api/pictures/:id/email` | 사진 메일 전송 | `picture_send.html` | `server.js:1458` |
| `POST /api/bgm_extract` | 포메이션 BGM 추출 | formation 앱 | `server.js:722` |
| `POST /api/bgm_prepare_audio` | 포메이션 BGM 오디오 준비 | formation 앱 | `server.js:800` |
| `POST /api/ref_video_prepare` | 포메이션 참고 영상 준비 | formation 앱 | `server.js:941` |
| `POST /api/sms/send-verification` | 문자 인증 발송 | 회원가입 | `server.js:1535` |
| `POST /api/sms/verify-verification` | 문자 인증 확인 | 회원가입 | `server.js:1567` |
| `GET /api/health` | 헬스체크 | Fly | `server.js:1606` |

> `POST /api/confirm`은 `TOSS_SECRET_KEY`로 Toss confirm API를 호출함(`server.js:1621-1626`).

## 폰 웹앱 (Vite) 페이지

소스는 `pb_public/kme/app`이고, **멀티 HTML 엔트리**로 빌드됨(`vite.config.ts:52-67`).

| 엔트리 | 역할 |
|---|---|
| `index` | 진입 |
| `login.html` | OAuth 로그인 + 미러 연결 |
| `home.html` | 홈(카드·이용권 구매·기기 연결) |
| `scan.html` | 카메라 QR 스캔('기기 연결하기') |
| `join.html` | 회원가입·프로필·OTP |
| `youtube_link.html` · `video_upload.html` | 유튜브 링크 · 내 영상 업로드 |
| `record_send.html` · `picture_send.html` | 녹화물·사진 메일 전송 요청 |
| `more.html` · `faq.html` · `faq_list.html` | 더보기 · FAQ |
| `terms.html` · `privacy.html` | 약관 · 개인정보 |
| `formation/` (+ `formation/design/*`) | 포메이션 앱 |

## 결제 완료 처리

Toss 결제 성공 시 홈이 `successUrl`을 **자기 URL + `pay_ticket=1`**로 지정하고(`HomePage.tsx:641-654`), 앱 복귀 시 `/api/confirm`을 호출해 최종 승인한 뒤 `users.tickets`를 갱신함(`HomePage.tsx`의 `pay_ticket` 핸들러). 결제 완료 처리는 이 **인앱 단일 경로**뿐.

## formation 앱 구조

포메이션은 `pb_public/kme/app/src/formation` 아래의 신규 기능군(에디터·저장·BGM·좌표 등). 상세 기획은 `formation-app-prd.md`가 동봉돼 있음.

- 저장은 `formation_projects_v2`에 **owner 기준**으로 하며, `snapshot`(JSON) + `bgm_audio`·`ref_video` 파일을 담음. 원격 동기화는 **2.6초 디바운스**(`storage.ts:10,12,1771-1793`). 로컬 캐시 키는 `kme-formation-*`(`storage.ts:7-9`).
- 미디어 준비는 서버 API(`/api/bgm_extract`·`/api/bgm_prepare_audio`·`/api/ref_video_prepare`)를 씀.
- 미러 쪽 재생·불러오기는 [[08 구조 · kme_service 스마트미러 앱]]의 포메이션 뷰어 참고.

## 환경변수 인벤토리

`HANDOVER.md` 7장을 승계한 요약(값은 적지 않음). **소유·rotation 담당은 [[11 운영 · 외부 서비스·계정 인벤토리]]에서** 다룸.

| 키 | 용도 | 근거 |
|---|---|---|
| `PORT` | Express 바인딩 포트 | `server.js` |
| `MAIL_SMTP_*` / `SMTP_*` | 메일 발송(SMTP) | `server.js` |
| `SMS_PROVIDER` · `NCP_SENS_*` · `SMS_AWS_REGION` · `SMS_SENDER_ID` | 문자 발송(NCP SENS / AWS SNS) | `server.js`, `fly.toml:15-17` |
| `TOSS_SECRET_KEY` | 결제 confirm 서버 키 | `server.js:1626` |
| `PB_PUBLIC_URL` · `CORS_ALLOW_ORIGIN` | PB 공개 URL · CORS | `fly.toml:13-14` |
| `VITE_PB_URL` | 폰 PB base override | `HANDOVER.md` 7장 |
| `TOSS_CLIENT_KEY` | 프론트 결제 키 (**현재 코드 상수**) | `HomePage.tsx:29` |

## 빌드 산출물 경로

- 폰 웹앱 일반 빌드는 `dist/`를 만듦. `build:formation`(=`build` + `sync:kme`)은 `sync-kme.mjs`가 **라이브 서빙 디렉터리 `pb_public/kme`를 직접 덮어씀**(`sync-kme.mjs:50-79`).
- 안전하게 내보내려면 `build:export`(→ `_app_dist/`)를 씀. 자세한 파이프라인·경고는 [[10 운영 · 빌드와 배포]].

## 관련 문서

- 배포·프록시 구조 → [[06 구조 · 전체 아키텍처]]
- 컬렉션 필드 → [[07 구조 · PocketBase 컬렉션 사전]]
- 빌드·배포 절차 → [[10 운영 · 빌드와 배포]]
- 시크릿 소유·이전 → [[11 운영 · 외부 서비스·계정 인벤토리]]
