#!/usr/bin/env bash
# Run ONCE from your terminal (admin AWS credentials). Creates the keyless GitHub -> AWS role used by the workflow.
# Usage: INSTANCE_ID=i-xxxx bash aws/02-github-oidc-role.sh
# If your GitHub org uses a custom OIDC subject, first run the workflow with OIDC_DEBUG=1, then pass the real value, e.g.
#   OIDC_SUBJECT='repo:KheloIndiaAI@123/ir-module-app@456:ref:refs/heads/main' bash aws/02-github-oidc-role.sh
set -euo pipefail
STATE="${STATE_FILE:-$(cd "$(dirname "$0")/.." && pwd)/.state}"
[ -f "$STATE" ] && . "$STATE" || true
: "${INSTANCE_ID:?set INSTANCE_ID}"
REGION="${AWS_REGION:-${REGION:-ap-south-1}}"; export AWS_DEFAULT_REGION="$REGION"
ORG="${GITHUB_ORG:-KheloIndiaAI}"; REPO="${DEPLOY_REPO:-ir-module-app}"; BRANCH="${DEPLOY_BRANCH:-main}"
SUB="${OIDC_SUBJECT:-repo:${ORG}/${REPO}:ref:refs/heads/${BRANCH}}"
ACCT="$(aws sts get-caller-identity --query Account --output text)"
ROLE=ir-module-github-deploy
PROV="arn:aws:iam::${ACCT}:oidc-provider/token.actions.githubusercontent.com"

aws iam get-open-id-connect-provider --open-id-connect-provider-arn "$PROV" >/dev/null 2>&1 || \
  aws iam create-open-id-connect-provider --url https://token.actions.githubusercontent.com --client-id-list sts.amazonaws.com >/dev/null

TRUST="$(jq -n --arg p "$PROV" --arg s "$SUB" '{Version:"2012-10-17",Statement:[{Effect:"Allow",Principal:{Federated:$p},Action:"sts:AssumeRoleWithWebIdentity",Condition:{StringEquals:{"token.actions.githubusercontent.com:aud":"sts.amazonaws.com"},StringLike:{"token.actions.githubusercontent.com:sub":$s}}}]}')"
if aws iam get-role --role-name "$ROLE" >/dev/null 2>&1; then
  aws iam update-assume-role-policy --role-name "$ROLE" --policy-document "$TRUST"
else
  aws iam create-role --role-name "$ROLE" --assume-role-policy-document "$TRUST" --max-session-duration 3600 >/dev/null
fi

POLICY="$(jq -n --arg r "$REGION" --arg a "$ACCT" --arg i "$INSTANCE_ID" '{Version:"2012-10-17",Statement:[
 {Effect:"Allow",Action:"ssm:SendCommand",Resource:["arn:aws:ec2:\($r):\($a):instance/\($i)","arn:aws:ssm:\($r)::document/AWS-RunShellScript"]},
 {Effect:"Allow",Action:["ssm:GetCommandInvocation","ssm:ListCommandInvocations","ssm:DescribeInstanceInformation"],Resource:"*"}]}')"
aws iam put-role-policy --role-name "$ROLE" --policy-name ssm-deploy-one-instance --policy-document "$POLICY"

ARN="arn:aws:iam::${ACCT}:role/${ROLE}"
echo; echo "Role: $ARN"; echo "Trusted subject: $SUB"
echo; echo "Set these in GitHub (repo ${ORG}/${REPO} > Settings > Secrets and variables > Actions > Variables), or run:"
echo "  gh variable set AWS_REGION   -R ${ORG}/${REPO} -b '$REGION'"
echo "  gh variable set AWS_ROLE_ARN -R ${ORG}/${REPO} -b '$ARN'"
echo "  gh variable set INSTANCE_ID  -R ${ORG}/${REPO} -b '$INSTANCE_ID'"
echo "  gh variable set DOMAIN       -R ${ORG}/${REPO} -b 'irm.ccki.in'"
