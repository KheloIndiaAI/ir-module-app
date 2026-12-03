# Deploy IR Module on AWS EC2 (terminal steps)

Everything runs on ONE EC2 instance: Docker + Caddy (static files, automatic HTTPS). No S3/CloudFront/ECS.

## Prerequisites (your Mac)
```
aws --version                 # AWS CLI v2
aws sts get-caller-identity   # must print your account (aws configure sso / aws configure)
ssh -V && tar --version | head -1
```
IAM permissions needed once: EC2 (instances, security groups, key pairs, addresses) and ssm:GetParameter.

## Step 1: create the server (once)
```
cd ~/Documents/Claude/Projects/ir-module-app
chmod +x deploy/*.sh
AWS_REGION=ap-south-1 ./deploy/01-create-ec2.sh
```
Creates key `~/.ssh/ir-module.pem`, security group (SSH only from your current IP), encrypted t3.micro Ubuntu 24.04, Elastic IP. Writes `deploy/.state` (git-ignored).

## Step 2: deploy
Without a domain (HTTP on the IP; the offline/"install app" PWA features need HTTPS):
```
./deploy/deploy.sh
```
With a domain (do this first: DNS A record `ir.yourdomain.com` -> the Elastic IP printed in step 1):
```
DOMAIN=ir.yourdomain.com ./deploy/deploy.sh
```
Re-run the same command for every update. It keeps 5 releases and rolls back automatically if the health check fails.

## Step 3: verify
```
source deploy/.state
curl -I http://$IP/            # or https://ir.yourdomain.com/
ssh -i $KEY ubuntu@$IP 'cd /opt/ir-module && docker compose ps && docker compose logs --tail=30 web'
```

## Operations
- SSH IP changed? `source deploy/.state; aws ec2 authorize-security-group-ingress --group-id $SG_ID --protocol tcp --port 22 --cidr <new-ip>/32 --region $REGION`
- Manual rollback: `ssh -i $KEY ubuntu@$IP 'cd /opt/ir-module && ls releases && ln -sfn /opt/ir-module/releases/<id> current && docker compose up -d --force-recreate'`
- Tear down (stops billing): `source deploy/.state; aws ec2 terminate-instances --instance-ids $INSTANCE_ID --region $REGION; aws ec2 release-address --allocation-id $ALLOC_ID --region $REGION` (wait for termination before deleting the SG).

## Notes
- Do not commit `deploy/` or `aws-deploy-kit/` to the public GitHub Pages repo; they would be published. Keep them local or in the private repo.
- No sign-in: anyone with the URL can open the demo. Restrict 80/443 to office IPs in the security group if needed.
- Cost: ~US$8-10/month (t3.micro + 16 GB gp3); the Elastic IP is free while attached to a running instance.
