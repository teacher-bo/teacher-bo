# ops 작업 로그 (2026-12)

## server 런타임 이미지 trivy CRITICAL 정리 (2026-12-11)

trivy 가 운영 이미지에서 잡은 CRITICAL 세 건과 node 이미지 내장 npm 의 cross-spawn 을 정리했다.

| 패키지 | 경로 | before | after |
| --- | --- | --- | --- |
| cross-spawn | `/app/node_modules` | 7.0.6 | prod 설치에서 빠짐 (dev 는 7.1.2) |
| cross-spawn | `/usr/local/lib/node_modules/npm` | 7.0.6 | 런타임 stage 에서 npm 자체 제거 |
| fast-xml-parser | `/app/node_modules` | 5.2.5 | 5.12.1 |
| proxy-addr | `/app/node_modules` | 2.0.7 | 2.0.8 |

- cross-spawn 이 prod 에 있던 이유: `rimraf`(dependencies) → `glob` → `foreground-child` → `cross-spawn`.
  `rimraf` 는 `prebuild`·`clean` 스크립트에서만 쓰여 devDependencies 로 옮겼다. build stage 는 전체 설치라 `yarn build` 영향 없음.
- `resolutions` 로 `cross-spawn ^7.1.0`, `fast-xml-parser ^5.3.5`, `proxy-addr ^2.0.8` 을 고정했다. 모두 같은 메이저.
  fast-xml-parser 는 `@aws-sdk/xml-builder` 가 `5.2.5` 로 정확히 고정한 것을 덮어쓴다. 5.12.1 은 `strnum`·`fast-xml-builder` 등 새 하위 의존성을 끌어온다.
- runner stage 는 `yarn install --production` 직후 같은 RUN 에서 npm·npx·corepack·yarn 바이너리와 캐시를 지운다.
  CMD 가 `node dist/src/main.js` 라 런타임에 패키지 매니저가 필요 없다. 컨테이너 안에서 `npx prisma ...` 같은 수동 작업은 더 이상 못 한다.
- Node 22: Dockerfile·CI(`build-server`·`deploy-client`) 는 2026-10 에 이미 22 로 올라가 있었다. 이번에 `server/package.json` engines 를 `>=22.0.0` 으로 맞췄다. 레포에 `.nvmrc` 는 없다.
- 검증(로컬 node 24, docker 없음): `yarn install --frozen-lockfile`, `type-check`·`lint:check`·`build` 모두 exit 0.
  `package.json`·`yarn.lock` 만 복사해 `--production=true` 설치하면 `node_modules` 에 cross-spawn·rimraf 가 없고 fast-xml-parser 5.12.1, proxy-addr 2.0.8.
- 남은 확인: 실제 이미지 trivy 재스캔과 `docker build` 는 CI/배포에서. node:22-alpine 베이스 OS 패키지 취약점은 이번 범위 밖.

## AWS 루트 키 제거 (2026-12-28)

CI 를 OIDC 역할 `teacher-bo-github-actions` 로, 서버 런타임을 IAM 사용자 `teacher-bo-server` 로 옮기는 변경을 준비했다. 조사·권한·전환 순서·남은 일은 `.agent/docs/aws-root-key-removal.md`.

## 배포 계정 분리 (2026-12-28)

백엔드 배포를 `dongzoolee` 계정의 임의 셸에서 `deploy-teacher-bo` 계정의 고정 명령으로 옮기는 변경을 준비했다. 내용과 남은 일은 `.agent/docs/2026-12-28-deploy-account-separation.md`.
