#!/usr/bin/env bash
# Run ONCE from your terminal (admin AWS credentials). Lets the instance be managed through SSM (no SSH needed for CI/CD).
# Usage: INSTANCE_ID=i-xxxx AWS_REGION=ap-south-1 bash aws/01-ssm-instance-profile.sh
set -euo pipefail
STATE="${STATE_FILE:-$(cd "$(dirname "$0")/.." && pwd)/.state}"
[ -f "$STATE" ] && . "$STATE" || true
: "${INSTANCE_ID:?set INSTANCE_ID}"; export AWS_DEFAULT_REGION="${AWS_REGION:-${REGION:-ap-south-1}}"
ROLE=ir-module-ec2-ssm

aws iam get-role --role-name "$ROLE" >/dev/null 2>&1 || aws iam create-role --role-name "$ROLE" \
  --assume-role-policy-document '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}' >/dev/null
aws iam attach-role-policy --role-name "$ROLE" --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
aws iam get-instance-profile --instance-profile-name "$ROLE" >/dev/null 2>&1 || {
  aws iam create-instance-profile --instance-profile-name "$ROLE" >/dev/null
  aws iam add-role-to-instance-profile --instance-profile-name "$ROLE" --role-name "$ROLE"
  echo ">> waiting for IAM to propagate"; sleep 15; }

ASSOC="$(aws ec2 describe-iam-instance-profile-associations --filters Name=instance-id,Values="$INSTANCE_ID" Name=state,Values=associated,associating --query 'IamInstanceProfileAssociations[0].AssociationId' --output text)"
if [ "$ASSOC" = None ]; then
  aws ec2 associate-iam-instance-profile --instance-id "$INSTANCE_ID" --iam-instance-profile Name="$ROLE" >/dev/null
  echo ">> profile attached"
else
  echo "!! The instance already has an instance profile ($ASSOC). Attach AmazonSSMManagedInstanceCore to that profile's role instead."; exit 1
fi

echo ">> waiting for the instance to appear in SSM (up to ~6 min)"
for i in $(seq 1 36); do
  P="$(aws ssm describe-instance-information --filters Key=InstanceIds,Values="$INSTANCE_ID" --query 'InstanceInformationList[0].PingStatus' --output text 2>/dev/null || echo None)"
  [ "$P" = Online ] && { echo "SSM: Online. Done."; exit 0; }; sleep 10
done
echo "!! Not Online yet. Restart the agent once and re-check:"
echo "   ssh -i ~/.ssh/ir-module.pem ubuntu@<ip> 'sudo snap restart amazon-ssm-agent'"
exit 1
