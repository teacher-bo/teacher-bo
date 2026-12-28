# AWS 루트 키 제거 (2026-12-28)

계정 889566267001 의 루트 액세스 키(끝자리 `CIEI`)를 지우기 위해 teacher-bo 가 쓰던 곳을 옮긴 기록.

## 조사 결과

| 쓰는 곳 | 자격증명 | 하는 일 |
| --- | --- | --- |
| `build-server.yml`, `build-rag.yml` | 시크릿 `AWS_ACCESS_KEY_ID`(루트) | ECR `teacher-bo-server`·`teacher-bo-rag` push |
| `deploy-client.yml` | 같은 시크릿 | `s3://teacher-bo-production/client-build/` sync, CloudFront `E2QWFNXPUVRKJE` 무효화·조회 |
| `sync-transcribe-vocabulary.yml` | 같은 시크릿 | `vocabulary-filter.txt` 업로드, Transcribe 어휘 필터 조회·갱신 |
| `deploy-backend.yml` deploy 잡 | 같은 시크릿을 컨테이너 env 로 전달 | 러너에서는 AWS 를 부르지 않는다 |
| 운영 컨테이너 `teacher-bo-server` | env `AWS_ACCESS_KEY_ID` 끝자리 `CIEI` = 루트 키 | Transcribe Streaming `StartStreamTranscription`, Polly `SynthesizeSpeech` |
| 운영 컨테이너 `teacher-bo-rag` | AWS 키 없음 | AWS 를 쓰지 않는다 |
| 미니PC 호스트의 `aws ecr get-login-password` | IAM 사용자 `home-server-ecr`(ECR 읽기 전용) | 루트 아님. 그대로 둔다 |

- 서버 코드의 AWS 호출은 `server/src/transcribe/transcribe.service.ts`(`StartStreamTranscriptionCommand`, `VocabularyName: TeacherBoVocab`)와 `server/src/polly/polly.service.ts`(`SynthesizeSpeechCommand`) 둘뿐이다. `@aws-sdk/client-s3`·`lib-storage`·`client-transcribe` 는 의존성에만 있고 import 하는 코드가 없다. S3·CloudWatch Logs 는 런타임에 쓰지 않는다.
- CloudTrail(최근 30일) 에서 이 프로젝트의 루트 키 호출은 2026-12-11 12:45·15:11(UTC) 의 ECR push 뿐이다. Transcribe Streaming·Polly 합성·S3 객체 요청은 데이터 이벤트라 CloudTrail 기본 기록에 남지 않는다.
- 2026-12-28 06:57(UTC) 의 루트 `logs:DescribeLogGroups`·`DescribeLogStreams` 8건은 요청 파라미터가 로그 그룹 `flit` 이다. flit 서버 것이고 teacher-bo 와 무관하다. 12-27 17:51 의 같은 호출 8건도 flit 이다.
- 시크릿 `TRANSCRIBE_S3_BUCKET` 값은 볼 수 없다. 계정에 `teacher-bo-amazon-transcribe-voca-filter` 버킷은 없고 `teacher-bo-production/vocabulary-filter.txt` 가 있어 `teacher-bo-production` 으로 판단했다. `TRANSCRIBE_VOCABULARY_FILTER_NAME` 은 계정의 유일한 필터 `TeacherBoVocab`(마지막 수정 2026-06-04, 워크플로 마지막 실행과 같은 시각)로 판단했다. 값이 다르면 `sync-transcribe-vocabulary.yml` 이 AccessDenied 로 실패하니 `infra/aws/github-actions-deploy.json` 의 자원을 고친다.
- 저장소는 공개이고 조직 `teacher-bo` 의 관리자 4명(americano212, dong-gas, dongzoolee, 1bin01)이 `main` 에 직접 push 할 수 있다. `main` 은 보호 규칙이 없다.

## 만든 IAM 자원

정의는 `infra/aws/` 에 있고 `infra/aws/apply-iam.sh` 로 적용한다(다시 실행해도 된다).

- 역할 `teacher-bo-github-actions`: 신뢰 조건 `sub = repo:teacher-bo/teacher-bo:ref:refs/heads/main`, `aud = sts.amazonaws.com`. 인라인 정책 `deploy`.
  - ECR 로그인, `teacher-bo-server`·`teacher-bo-rag` 저장소 push
  - `teacher-bo-production` 의 `client-build/` 접두사 목록·쓰기·삭제, `vocabulary-filter.txt` 쓰기·읽기
  - CloudFront `E2QWFNXPUVRKJE` 무효화·조회
  - Transcribe 어휘 필터 `TeacherBoVocab` 조회·갱신·생성
- 사용자 `teacher-bo-server`: 인라인 정책 `runtime`. `ap-northeast-2` 의 `transcribe:StartStreamTranscription`, `polly:SynthesizeSpeech` 만.

신뢰 조건이 `main` ref 라서 다른 브랜치, 포크의 PR, 다른 저장소는 역할을 맡을 수 없다. `main` 에 push 할 수 있는 관리자 4명은 맡을 수 있다. 더 좁히려면 `main` 에 브랜치 보호(PR 필수)를 건다.

## 워크플로 변경

- 네 워크플로의 장기 키를 `role-to-assume` 으로 바꿨다. `id-token: write` 는 `deploy-client.yml`·`sync-transcribe-vocabulary.yml` 의 잡과, 재사용 워크플로를 부르는 `deploy-backend.yml` 의 `build_server`·`build_rag` 잡에만 선언했다.
- ECR 저장소가 없으면 만들던 "Ensure ECR repository" 단계를 지웠다. 저장소는 이미 있고 역할에 `ecr:CreateRepository` 를 주지 않는다.
- `sync-transcribe-vocabulary.yml` 은 모든 브랜치의 push 에서 돌았는데 `main` 으로 제한했다. 역할을 `main` 에서만 맡을 수 있기 때문이다.
- 시크릿 `AWS_ACCESS_KEY_ID`·`AWS_SECRET_ACCESS_KEY` 는 이제 `deploy-backend.yml` 이 `teacher-bo-server` 컨테이너 env 로 넘기는 데만 쓴다. 이름은 그대로 두고 값만 `teacher-bo-server` 사용자 키로 바꾼다.

## 검증

- `iam:SimulatePrincipalPolicy`: 허용 18건, 거부 34건 모두 기대와 일치(2026-12-28).
  - 역할 거부 확인: 다른 프로젝트 ECR 저장소 push, 저장소 생성·삭제, 이미지 삭제, 버킷 루트 쓰기·목록, 다른 버킷, 버킷 정책, 다른 CloudFront 배포, 배포 설정 변경, 다른 어휘 필터, 필터 삭제, Transcribe 스트리밍, Polly, IAM 키 생성, 다른 역할 맡기, Logs.
  - 사용자 거부 확인: 다른 리전의 Transcribe·Polly, 배치 전사, 어휘 목록·수정, Polly 음성 목록·비동기 합성, S3, ECR, Logs, IAM, 역할 맡기.
- OIDC 실배포(2026-12-28 07:49 UTC, PR #16 병합 커밋 `9c3ef44`): 백엔드 배포(run 52251089286), 클라이언트 배포(run 52251089272), 어휘 필터 동기화(run 52251089260) 모두 success. CloudTrail 에 역할 `teacher-bo-github-actions` 의 `PutImage`(`teacher-bo-server`·`teacher-bo-rag`), `CreateInvalidation`·`GetDistribution`, `UpdateVocabularyFilter` 가 찍혔고 07:45~07:56 사이 루트 키 호출은 0건이다. 어휘 필터 이름과 버킷 추정이 맞았다.
- 런타임 키 교체(2026-12-28 07:57 UTC): `rotate-server-runtime-key.sh` 가 `teacher-bo-server` 의 키(끝자리 `F5BT`)를 만들고 Polly 실호출 1건, 거부 확인 9건, 시뮬레이션 2건을 통과한 뒤 시크릿 두 개를 바꿨다.
- 반영 배포(run 52252510320, 수동 실행) success. 운영 컨테이너 `teacher-bo-server` 의 `AWS_ACCESS_KEY_ID` 끝자리가 `F5BT` 이고 `/health` 200, 기동 뒤 로그에 자격증명 오류가 없다. 미니PC 의 실행 중인 컨테이너 가운데 루트 키(`CIEI`)를 든 것은 없다.
- CloudTrail: 07:45~08:03 UTC 사이 계정 전체 루트 키 호출 0건(기록은 몇 분 늦게 들어온다).
- 아직 확인하지 못한 것: 새 키로 하는 Transcribe 스트리밍의 실제 호출. 앱에서 음성 인식을 한 번 써 봐야 한다.

이 저장소의 워크플로와 운영 컨테이너에는 루트 키가 남아 있지 않다.

## 전환 순서

시크릿을 먼저 바꾸면 `main` 의 옛 워크플로가 ECR push 에 실패한다. 반드시 이 순서를 지킨다.

1. 이 변경을 `main` 에 병합한다. 워크플로 파일이 바뀌어 백엔드·클라이언트·어휘 필터 워크플로가 모두 돈다. 셋 다 성공하고 CloudTrail 에 `teacher-bo-github-actions` 의 `PutImage`·`CreateInvalidation` 이 찍히는지 본다. 이때 컨테이너는 아직 루트 키를 받는다.
2. `infra/aws/rotate-server-runtime-key.sh` 를 직접 실행한다. `teacher-bo-server` 의 키를 만들고, 그 키로 Polly 합성 한 번(2글자)과 막혀야 하는 호출 9가지를 실제로 부르고, Transcribe 스트리밍은 시뮬레이션으로 확인한 뒤 GitHub 시크릿 두 개를 바꾼다. 키 값은 화면에 찍지 않는다. 시험이 실패하면 새 키를 지우고 시크릿은 건드리지 않는다.
3. `gh workflow run deploy-backend.yml --repo teacher-bo/teacher-bo --ref main` 으로 배포한다. 수동 실행은 서버·RAG 컨테이너를 모두 다시 띄우므로 새 키가 반영된다.
4. 미니PC 에서 `teacher-bo-server` 의 `AWS_ACCESS_KEY_ID` 끝자리가 새 키와 같은지 보고, 앱에서 음성 인식과 TTS 를 한 번씩 써 본다. Transcribe 스트리밍의 실제 호출은 이 단계에서만 확인된다.
5. CloudTrail 에서 이 프로젝트의 루트 키 호출이 없는지 본다.

런타임 키가 운영에서 막히면 시크릿을 되돌리지 말고 `infra/aws/server-runtime.json` 을 고쳐 `apply-iam.sh` 를 다시 실행한다. 정책은 즉시 반영되고 재배포가 필요 없다.

## vad 의존

`teacher-bo-server` 는 `VAD_SERVER_URL=http://biblabely-vad:8094` 로 biblabely 의 vad 컨테이너를 쓴다. 이 컨테이너의 이미지는 비공개 저장소 `dongzoolee/NLP-Biblabely` 의 `build-vad.yml` 이 만들고, 그 워크플로는 시크릿 `AWS_ACCESS_KEY_ID` 로 ECR 에 push 한다. CloudTrail 에 2026-12-11 15:19(UTC) 루트의 `biblabely-vad` `PutImage` 가 있어 루트 키임을 확인했다. 같은 저장소의 `build-server.yml`·`deploy.yml` 도 같은 시크릿을 쓴다.

이 저장소의 `silero-vad/` 는 NLP-Biblabely 의 `silero-vad/` 와 `app/vad_service.py`·`Pipfile`·`requirements.txt` 가 같고, `Dockerfile` 의 포트(8000 대 8094)와 `main.py`·`app/main.py` 몇 줄만 다르다. 이 저장소에는 vad 빌드 워크플로가 없다.

결정(2026-12-28): `silero-vad/` 를 `teacher-bo-vad` 로 빌드·배포한다.

- `silero-vad/Dockerfile` 의 포트를 운영 중인 이미지와 같은 8094 로 맞췄다. 그 밖의 소스는 NLP-Biblabely 와 같다.
- `.github/workflows/build-vad.yml` 이 OIDC 역할로 ECR `teacher-bo-vad` 에 push 한다. 저장소는 다른 저장소와 같은 수명 주기 정책(태그된 이미지 3개 유지)으로 만들었고 역할 정책 `EcrPush` 에 넣었다.
- `deploy-backend.yml` 이 `teacher-bo-vad` 컨테이너를 `biblabely_network` 에 띄운다. 호스트 포트는 열지 않는다(서버는 도커 네트워크 안에서만 부른다). 배포마다 `http://teacher-bo-vad:8094/health` 를 확인하고, 서버의 `VAD_SERVER_URL` 은 `http://teacher-bo-vad:8094` 다.
- `silero-vad/**`·`build-vad.yml` 이 바뀌거나 수동 실행하면 vad 를 다시 빌드·배포한다.
- 배포 확인(2026-12-28 08:17 UTC, PR #18 병합 커밋 `8bb2583`, run 52254570253 success): `teacher-bo-vad` 컨테이너가 떠 있고 `/health` 가 healthy, `teacher-bo-server` 의 `VAD_SERVER_URL` 이 `http://teacher-bo-vad:8094`, 서버 `/health` 200. 실행 중인 컨테이너 가운데 env 로 `biblabely-vad` 를 가리키는 것은 없다. 음성 구간 검출의 실제 요청은 앱에서 음성 인식을 써 봐야 확인된다.
- 정리(2026-12-28 08:2x UTC): 미니PC 의 `biblabely-vad` 컨테이너와 이미지, ECR 저장소 `biblabely-vad`(태그된 이미지 2개)를 지웠다. 지운 뒤에도 `teacher-bo-vad`·서버 `/health` 는 정상이다. NLP-Biblabely 의 `build-vad.yml` 은 저장소가 없으면 다시 만드는 단계가 있어, 그 워크플로가 루트 키로 돌면 `biblabely-vad` 저장소가 다시 생긴다. 도커 네트워크 `biblabely_network` 의 이름은 whisper·rag·server 가 같이 붙어 있어 그대로 둔다.
- 루트 키를 지우기 전에 NLP-Biblabely 의 `AWS_ACCESS_KEY_ID`·`AWS_SECRET_ACCESS_KEY` 시크릿은 지우거나 그대로 실패하게 둔다(서비스는 내려가 있다).
