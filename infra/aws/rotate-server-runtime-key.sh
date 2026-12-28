#!/usr/bin/env bash
set -euo pipefail

USER_NAME="teacher-bo-server"
REPO="teacher-bo/teacher-bo"
REGION="ap-northeast-2"
ADMIN_PROFILE="${AWS_PROFILE:-default}"
ID_SECRET="AWS_ACCESS_KEY_ID"
KEY_SECRET="AWS_SECRET_ACCESS_KEY"
USER_ARN="arn:aws:iam::889566267001:user/$USER_NAME"

admin() {
  env -u AWS_ACCESS_KEY_ID -u AWS_SECRET_ACCESS_KEY -u AWS_SESSION_TOKEN aws --profile "$ADMIN_PROFILE" "$@"
}

WORK="$(mktemp -d)"
NEW_ID=""
NEW_SECRET=""
STAGE="init"

cleanup() {
  rm -rf "$WORK"
  if [ "$STAGE" = "testing" ] && [ -n "$NEW_ID" ]; then
    admin iam delete-access-key --user-name "$USER_NAME" --access-key-id "$NEW_ID" || true
    echo "시험 실패: 새 키를 지웠고 GitHub 시크릿은 바꾸지 않았다."
  fi
  if [ "$STAGE" = "writing" ]; then
    echo "주의: 시크릿을 쓰는 도중 멈췄다. 두 시크릿이 서로 다른 키를 가리킬 수 있다."
    echo "백엔드를 배포하기 전에 이 스크립트를 다시 실행한다. 새 키 끝자리: ${NEW_ID: -4}"
  fi
}
trap cleanup EXIT

as_new() {
  env -u AWS_PROFILE -u AWS_SESSION_TOKEN \
    AWS_ACCESS_KEY_ID="$NEW_ID" AWS_SECRET_ACCESS_KEY="$NEW_SECRET" AWS_DEFAULT_REGION="$REGION" \
    aws "$@"
}

must_pass() {
  local label="$1"
  shift
  if "$@" >"$WORK/out" 2>"$WORK/err"; then
    echo "  통과  $label"
  else
    echo "  실패  $label"
    sed -e 's/^/        /' "$WORK/err" | head -3
    exit 1
  fi
}

must_fail() {
  local label="$1"
  shift
  if "$@" >"$WORK/out" 2>"$WORK/err"; then
    echo "  실패  $label (막혀야 하는데 허용됐다)"
    exit 1
  else
    echo "  통과  $label"
  fi
}

simulated() {
  admin iam simulate-principal-policy --policy-source-arn "$USER_ARN" \
    --action-names "$1" \
    --context-entries "ContextKeyName=aws:RequestedRegion,ContextKeyValues=$2,ContextKeyType=string" \
    --query 'EvaluationResults[0].EvalDecision' --output text
}

must_simulate() {
  local label="$1" expected="$2" action="$3" region="$4" decision
  decision="$(simulated "$action" "$region")"
  if [ "$expected" = "allowed" ] && [ "$decision" = "allowed" ]; then
    echo "  통과  $label"
  elif [ "$expected" = "denied" ] && [ "$decision" != "allowed" ]; then
    echo "  통과  $label"
  else
    echo "  실패  $label (시뮬레이션 결과: $decision)"
    exit 1
  fi
}

gh auth status >/dev/null
key_count="$(admin iam list-access-keys --user-name "$USER_NAME" --query 'length(AccessKeyMetadata)' --output text)"
if [ "$key_count" -ge 2 ]; then
  echo "$USER_NAME 에 키가 이미 2개다. 안 쓰는 키를 지운 뒤 다시 실행한다."
  exit 1
fi

created="$(admin iam create-access-key --user-name "$USER_NAME" --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text)"
NEW_ID="$(printf '%s' "$created" | cut -f1)"
NEW_SECRET="$(printf '%s' "$created" | cut -f2)"
unset created
STAGE="testing"
echo "새 키를 만들었다(끝자리 ${NEW_ID: -4}). 실제 동작을 시험한다."

caller=""
for _ in $(seq 1 20); do
  if caller="$(as_new sts get-caller-identity --query Arn --output text 2>/dev/null)"; then
    break
  fi
  sleep 3
done
if [ "$caller" != "$USER_ARN" ]; then
  echo "새 키의 주체가 기대와 다르다: ${caller:-응답 없음}"
  exit 1
fi
sleep 10

echo "허용돼야 하는 동작"
must_pass "Polly 음성 합성(Seoyeon, neural, 2글자)" as_new polly synthesize-speech --engine neural --voice-id Seoyeon --output-format mp3 --text "시험" "$WORK/speech.mp3"
must_simulate "Transcribe 스트리밍 시작(시뮬레이션)" allowed transcribe:StartStreamTranscription "$REGION"

echo "막혀야 하는 동작"
must_fail "Polly 다른 리전" as_new polly synthesize-speech --region us-east-1 --engine neural --voice-id Seoyeon --output-format mp3 --text "시험" "$WORK/other.mp3"
must_fail "Polly 음성 목록" as_new polly describe-voices
must_fail "Transcribe 어휘 목록" as_new transcribe list-vocabularies
must_fail "Transcribe 배치 작업 목록" as_new transcribe list-transcription-jobs
must_fail "버킷 전체 나열" as_new s3api list-buckets
must_fail "운영 버킷 목록" as_new s3api list-objects-v2 --bucket teacher-bo-production --max-keys 1
must_fail "IAM 사용자 나열" as_new iam list-users
must_fail "ECR 로그인 토큰" as_new ecr get-authorization-token
must_fail "로그 그룹 나열" as_new logs describe-log-groups
must_simulate "Transcribe 스트리밍 다른 리전(시뮬레이션)" denied transcribe:StartStreamTranscription us-east-1

STAGE="writing"
printf '%s' "$NEW_ID" | gh secret set "$ID_SECRET" --repo "$REPO"
printf '%s' "$NEW_SECRET" | gh secret set "$KEY_SECRET" --repo "$REPO"
STAGE="done"

echo
echo "끝: GitHub 시크릿 $ID_SECRET / $KEY_SECRET 을 $USER_NAME 의 새 키(끝자리 ${NEW_ID: -4})로 바꿨다."
echo "운영 반영: gh workflow run deploy-backend.yml --repo $REPO --ref main"
echo "배포 뒤 확인: 컨테이너 teacher-bo-server 의 AWS_ACCESS_KEY_ID 끝자리가 ${NEW_ID: -4} 인지 본다."
