#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILE="${AWS_PROFILE:-default}"
ROLE_NAME="teacher-bo-github-actions"
USER_NAME="teacher-bo-server"

iam() {
  aws --profile "$PROFILE" iam "$@"
}

if iam get-role --role-name "$ROLE_NAME" >/dev/null 2>&1; then
  iam update-assume-role-policy --role-name "$ROLE_NAME" --policy-document "file://$DIR/github-actions-trust.json"
else
  iam create-role --role-name "$ROLE_NAME" \
    --description "teacher-bo GitHub Actions main deploy via OIDC" \
    --max-session-duration 3600 \
    --assume-role-policy-document "file://$DIR/github-actions-trust.json" >/dev/null
fi
iam put-role-policy --role-name "$ROLE_NAME" --policy-name deploy --policy-document "file://$DIR/github-actions-deploy.json"

if ! iam get-user --user-name "$USER_NAME" >/dev/null 2>&1; then
  iam create-user --user-name "$USER_NAME" >/dev/null
fi
iam put-user-policy --user-name "$USER_NAME" --policy-name runtime --policy-document "file://$DIR/server-runtime.json"

echo "적용: 역할 $ROLE_NAME(정책 deploy), 사용자 $USER_NAME(정책 runtime). 액세스 키는 rotate-server-runtime-key.sh 로 만든다."
