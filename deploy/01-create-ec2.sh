#!/usr/bin/env bash
# Run FROM YOUR TERMINAL (needs AWS CLI v2 logged in: `aws sts get-caller-identity` must work).
# Creates: key pair, security group (SSH only from your current IP; 80/443 open), encrypted t3.micro Ubuntu 24.04, Elastic IP.
# Usage:  AWS_REGION=ap-south-1 ./deploy/01-create-ec2.sh
set -euo pipefail
cd "$(dirname "$0")"
REGION="${AWS_REGION:-ap-south-1}"; NAME="${NAME:-ir-module}"; TYPE="${TYPE:-t3.micro}"
KEY="$HOME/.ssh/${NAME}.pem"
export AWS_DEFAULT_REGION="$REGION"

[ -f .state ] && { echo "!! .state exists: an instance was already created. Delete .state only if you removed it in AWS."; cat .state; exit 1; }
aws sts get-caller-identity --query Arn --output text
MY_IP="$(curl -fsS https://checkip.amazonaws.com | tr -d '[:space:]')/32"
echo ">> SSH will be allowed only from $MY_IP"

VPC="$(aws ec2 describe-vpcs --filters Name=isDefault,Values=true --query 'Vpcs[0].VpcId' --output text)"
[ "$VPC" != "None" ] || { echo "!! No default VPC in $REGION. Set up a VPC/subnet and edit this script."; exit 1; }

SG="$(aws ec2 describe-security-groups --filters Name=group-name,Values="${NAME}-sg" Name=vpc-id,Values="$VPC" --query 'SecurityGroups[0].GroupId' --output text)"
if [ "$SG" = "None" ]; then
  SG="$(aws ec2 create-security-group --group-name "${NAME}-sg" --description "IR module web" --vpc-id "$VPC" --query GroupId --output text)"
  aws ec2 authorize-security-group-ingress --group-id "$SG" --ip-permissions \
    "IpProtocol=tcp,FromPort=22,ToPort=22,IpRanges=[{CidrIp=$MY_IP,Description=admin-ssh}]" \
    "IpProtocol=tcp,FromPort=80,ToPort=80,IpRanges=[{CidrIp=0.0.0.0/0}]" \
    "IpProtocol=tcp,FromPort=443,ToPort=443,IpRanges=[{CidrIp=0.0.0.0/0}]" >/dev/null
fi

if ! aws ec2 describe-key-pairs --key-names "$NAME" >/dev/null 2>&1; then
  mkdir -p "$HOME/.ssh"
  aws ec2 create-key-pair --key-name "$NAME" --query KeyMaterial --output text > "$KEY"
  chmod 400 "$KEY"; echo ">> Key saved to $KEY (back it up; it cannot be downloaded again)"
fi
[ -f "$KEY" ] || { echo "!! Key pair '$NAME' exists in AWS but $KEY is missing locally. Use another NAME."; exit 1; }

AMI="$(aws ssm get-parameter --name /aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id --query Parameter.Value --output text)"
IID="$(aws ec2 run-instances --image-id "$AMI" --instance-type "$TYPE" --key-name "$NAME" --security-group-ids "$SG" \
  --user-data "file://setup-ec2.sh" \
  --metadata-options HttpTokens=required,HttpEndpoint=enabled \
  --block-device-mappings 'DeviceName=/dev/sda1,Ebs={VolumeSize=16,VolumeType=gp3,Encrypted=true,DeleteOnTermination=true}' \
  --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$NAME}]" \
  --query 'Instances[0].InstanceId' --output text)"
echo ">> Instance $IID launching"
aws ec2 wait instance-running --instance-ids "$IID"

ALLOC="$(aws ec2 allocate-address --domain vpc --query AllocationId --output text)"
aws ec2 associate-address --instance-id "$IID" --allocation-id "$ALLOC" >/dev/null
IP="$(aws ec2 describe-addresses --allocation-ids "$ALLOC" --query 'Addresses[0].PublicIp' --output text)"

printf 'REGION=%s\nINSTANCE_ID=%s\nALLOC_ID=%s\nSG_ID=%s\nIP=%s\nKEY=%s\n' "$REGION" "$IID" "$ALLOC" "$SG" "$IP" "$KEY" > .state
echo
echo "Done. Elastic IP: $IP   (saved in deploy/.state)"
echo "If you have a domain: create an A record  ir.yourdomain.com -> $IP, then deploy with DOMAIN=ir.yourdomain.com"
echo "Next: ./deploy/deploy.sh"
