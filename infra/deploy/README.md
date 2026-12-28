# 배포 계정과 서버 스크립트

`deploy-backend.yml` 은 `deploy-teacher-bo` 계정으로 접속하고, 이 계정은 아래 명령 하나만 실행할 수 있다.

| 파일 | 서버 위치 | 하는 일 |
| --- | --- | --- |
| `ci-entry-teacher-bo` | `/usr/local/bin/ci-entry-teacher-bo` | SSH 강제 명령. 허용한 형식만 `sudo` 로 넘긴다 |
| `ci-deploy-teacher-bo` | `/usr/local/sbin/ci-deploy-teacher-bo` | root 로 실제 배포를 한다 |

**이 폴더의 스크립트를 고치면 서버에 다시 설치해야 한다.** 배포 워크플로는 스크립트를 설치하지 않는다.
포트·이미지·컨테이너 이름·네트워크·볼륨과 컨테이너에 넣는 env 목록이 모두 스크립트에 있다.

## 명령

`deploy <git sha 40자> <대상>`

대상은 `server`, `rag`, `vad` 를 이 순서로 쉼표로 이은 것이다(예: `server,vad`). whisper 재기동, Redis 확인, RAG·VAD 헬스체크는 대상과 관계없이 매번 한다.

stdin 은 `KEY=VALUE` 줄이다. 64KB 이하이고 줄바꿈으로 끝나야 한다. 아래 키가 정확히 한 번씩 있어야 하고 다른 키는 거부한다.

- whisper: `WHISPER_MODEL`, `WHISPER_THREADS`, `WHISPER_CPUS`, `WHISPER_MEMORY`
- server: `APP_AWS_ACCESS_KEY_ID`, `APP_AWS_SECRET_ACCESS_KEY`, `JWT_SECRET`, `JWT_EXPIRES_IN`, `CLIENT_URL`
- rag: `OPENAI_API_KEY`, `DEEPINFRA_API_KEY`, `DEEPINFRA_BASE_URL`, `RAG_EMBEDDING_MODEL`, `RAG_EMBEDDING_QUERY_INSTRUCTION`, `RAG_EMBEDDING_BATCH_SIZE`, `RAG_LLM_MODEL`, `RAG_REASONING_EFFORT`, `RAG_LLM_TEMPERATURE`, `RAG_RETRIEVE_K`, `RAG_HISTORY_TTL_SECONDS`, `REDIS_PASSWORD`, `LANGCHAIN_TRACING_V2`, `LANGCHAIN_ENDPOINT`, `LANGCHAIN_API_KEY`, `LANGCHAIN_PROJECT`

컨테이너 env 를 추가하려면 워크플로와 `ci-deploy-teacher-bo` 를 함께 고치고, 서버에 먼저 설치한 뒤 머지한다.

## 서버 설치 (수동 1회)

레포의 이 폴더를 서버로 옮긴 뒤 그 안에서 실행한다.

```bash
sudo install -m 0755 -o root -g root ci-entry-teacher-bo /usr/local/bin/ci-entry-teacher-bo
sudo install -m 0755 -o root -g root ci-deploy-teacher-bo /usr/local/sbin/ci-deploy-teacher-bo

sudo useradd --uid 20006 --user-group --no-create-home --home-dir / --shell /bin/sh deploy-teacher-bo

echo 'deploy-teacher-bo ALL=(root) NOPASSWD: /usr/local/sbin/ci-deploy-teacher-bo' \
  | sudo install -m 0440 -o root -g root /dev/stdin /etc/sudoers.d/96-deploy-teacher-bo
sudo visudo -cf /etc/sudoers.d/96-deploy-teacher-bo
```

계정을 만든 뒤 `id deploy-teacher-bo` 의 uid 가 컨테이너 데이터 디렉터리의 소유자(예: 999)와 겹치지 않는지 확인한다.
셸은 `/bin/sh` 여야 한다. sshd 가 강제 명령을 로그인 셸로 실행하므로 `nologin` 이면 배포도 막힌다.

`/etc/ssh/deploy-keys/deploy-teacher-bo` (root 소유 0644, 한 줄):

```
restrict,command="/usr/local/bin/ci-entry-teacher-bo" ssh-ed25519 AAAA... deploy-teacher-bo
```

sshd 는 `AllowUsers` 에 `deploy-teacher-bo` 가 있고 `Match User deploy-*` 가 `/etc/ssh/deploy-keys/%u` 를 읽어야 한다.

ECR 로그인은 서버의 `dongzoolee` 계정 자격증명(`~/.aws`)을 쓴다. 이 파일을 옮기면 `ci-deploy-teacher-bo` 의 `ECR_USER` 도 바꾼다.

## GitHub 시크릿

| 이름 | 값 |
| --- | --- |
| `DEPLOY_SSH_KEY` | `deploy-teacher-bo` 개인키 전문. passphrase 없음 |
| `DEPLOY_SSH_KNOWN_HOSTS` | `10.77.0.1 ssh-ed25519 AAAA...`. 키는 서버의 `/etc/ssh/ssh_host_ed25519_key.pub` 에서 가져온다 |

`deploy-backend.yml` 을 바꾼 커밋이 `main` 에 들어가면 전체 배포가 바로 돈다. 서버 설치와 시크릿 등록을 머지보다 먼저 한다.

## 롤백

이 변경을 넣은 PR 을 revert 하면 예전 방식(`SSH_PRIVATE_KEY`, `SERVER_USERNAME`, `SERVER_PASSWORD`)으로 돌아간다.
그래서 세 시크릿은 새 경로로 배포가 몇 번 성공한 뒤에 지운다.
키가 샜다면 서버의 `/etc/ssh/deploy-keys/deploy-teacher-bo` 를 지우면 바로 막힌다.
