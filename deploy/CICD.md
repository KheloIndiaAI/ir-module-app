# CI/CD for the IR Module (inside this repo)

Push to `main` -> GitHub Actions -> AWS (OIDC, no keys) -> SSM Run Command -> EC2. `deploy/release.sh` fetches the pushed commit,
switches the live release, health-checks the container and rolls back automatically on failure. `deploy/`, `.github/` and
`aws-deploy-kit/` are stripped from the release, so they are never served on the website.

## One-time setup (terminal, admin AWS credentials; NOT the root user)
```bash
cd ~/Documents/Claude/Projects/ir-module-app
bash deploy/aws/01-ssm-instance-profile.sh   # already done for this instance; safe to skip
bash deploy/aws/02-github-oidc-role.sh       # re-run: repoints the role's trust at KheloIndiaAI/ir-module-app (main)
mkdir -p .github/workflows && cp deploy/github-workflow.yml .github/workflows/deploy.yml
gh variable set AWS_REGION   -R KheloIndiaAI/ir-module-app -b 'ap-south-1'
gh variable set AWS_ROLE_ARN -R KheloIndiaAI/ir-module-app -b 'arn:aws:iam::<ACCOUNT_ID>:role/ir-module-github-deploy'
gh variable set INSTANCE_ID  -R KheloIndiaAI/ir-module-app -b '<INSTANCE_ID>'
gh variable set DOMAIN       -R KheloIndiaAI/ir-module-app -b 'irm.ccki.in'
git add .github deploy && git commit -m "Add EC2 CI/CD" && git push
```
Do not `git add .` : `.env` and `aws-deploy-kit/` are untracked on purpose.

## IMPORTANT: the publisher must keep these folders
This repo is generated and force-pushed from a private repo. A force-push that does not include `.github/` and `deploy/` deletes them,
and CI/CD silently stops. Add the two folders to the publisher's keep-list (or have it copy them in). Until then, the manual path still works:
`DOMAIN=irm.ccki.in ./deploy/deploy.sh`.

## If AWS says "Not authorized to perform sts:AssumeRoleWithWebIdentity"
Custom org OIDC subject. Set repository variable `OIDC_DEBUG=1`, re-run, read the `sub` in the run summary, then
`OIDC_SUBJECT='<that sub>' bash deploy/aws/02-github-oidc-role.sh`. Remove `OIDC_DEBUG` afterwards.

## Manual rollback
`ls /opt/ir-module/releases; ln -sfn /opt/ir-module/releases/<id> /opt/ir-module/current; cd /opt/ir-module && docker compose up -d --force-recreate`
