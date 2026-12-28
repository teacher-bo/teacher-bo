# 배포 계정 분리 (2026-12-28)

## 이유

`deploy-backend.yml` 은 서버의 `dongzoolee` 계정(비밀번호 없는 sudo, docker 그룹)으로 접속해 셸 스크립트를 그대로 실행했다.
`SSH_PRIVATE_KEY` 가 새면 여러 프로젝트가 함께 쓰는 서버의 root 권한이 넘어간다.

## 변경

- 배포 단계가 `deploy-teacher-bo` 계정으로 `deploy <sha> <대상>` 명령만 보낸다. 호스트 키는 고정한다.
- 원격 스크립트는 `infra/deploy/ci-deploy-teacher-bo` 로 옮겼다. 서버에는 사람이 설치한다.
- 레지스트리·이미지·컨테이너 이름·포트·네트워크·볼륨은 스크립트에 고정했다. CI 는 git sha, 대상, 정해진 키의 값만 보낸다.
- 비밀은 stdin 으로 받아 0600 임시 env 파일로 컨테이너에 넘기고 지운다.

설치 절차와 명령 형식은 `infra/deploy/README.md` 에 있다.

## 옛 동작과 다른 점

- 필수 시크릿과 입력 형식을 컨테이너를 건드리기 전에 검사한다. 예전에는 `OPENAI_API_KEY`·`DEEPINFRA_API_KEY` 가 비면 whisper 를 다시 띄운 뒤에 멈췄다.
- `WHISPER_CPUS`·`WHISPER_MEMORY` 의 0(무제한)은 거부한다. 메모리 단위는 `m`·`g` 만 받는다.
- 여러 줄 값과 제어 문자가 든 값은 거부한다.
- ECR 로그인 정보는 임시 폴더에만 두고 지운다. `/home/dongzoolee/.docker/config.json` 을 갱신하지 않는다.
- Redis ping 실패와 TTL 조회 실패에 오류 메시지가 나온다.
- 10분 제한은 appleboy 의 기본값 대신 단계의 `timeout-minutes: 10` 이 맡는다.

## 공유 Redis

- 운영 `redis` 컨테이너는 이 프로젝트 전용이 아니고, 이미지·데이터 위치도 배포 스크립트가 만드는 것(`redis:latest`, `/opt/redis/data`)과 다르다.
- 배포 때 `redis` 컨테이너가 없으면 스크립트가 빈 설정의 Redis 를 같은 이름으로 새로 띄운다. 예전 동작을 그대로 옮겼다. 이 분기는 없애고 배포를 실패시키는 편이 안전하다. 아직 바꾸지 않았다.

## 확인

- 가짜 `docker`·`aws`·`curl` 로 옛 스크립트와 새 경로(워크플로 단계 → 진입 → 배포)의 호출 순서·인자·컨테이너 env 를 비교했다. 대상 조합 7가지와 단계별 실패에서 같았고, 다른 것은 위에 적은 사전 검사와, ECR 토큰 발급이 실패하면 바로 멈추는 것이다.
- 허용하지 않은 명령과 잘못된 stdin 은 모두 docker 호출 전에 거부됐다.
- 실제 SSH 접속과 배포는 서버 설치 뒤에 확인해야 한다.

## 남은 일

- 서버 설치와 시크릿 2개 등록을 머지보다 먼저 한다. 머지하면 전체 배포가 바로 돈다.
- 새 경로가 안정되면 `SSH_PRIVATE_KEY`, `SERVER_USERNAME`, `SERVER_PASSWORD` 와 서버의 옛 공개키를 지운다.
