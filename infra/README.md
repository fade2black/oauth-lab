# Litepress infrastructure

All AWS resources that run Litepress at `https://litepress.bayram.link` are
written as OpenTofu code in this folder. Nothing is created by hand in the
AWS console, except two one-time approvals described below.

## Before you start: replace the author's settings

The code is set up for the author's AWS account. To deploy your own copy,
you need a domain whose hosted zone is in Route 53, and you replace these
values before running anything:

| What | Where | Replace with |
|---|---|---|
| The app's domain name, `litepress.bayram.link` | `infra/main/dns.tf:8`, `config/environments/production.rb:63`, `:68`, `:69` | A name under your own domain, for example `litepress.example.com`. |
| The hosted zone, `bayram.link` | `infra/main/dns.tf:14` | Your domain's hosted zone in Route 53. |
| The Cognito login prefix, `litepress-bayram` | `infra/main/cognito.tf:81` | Any unused prefix. It must be unique across all AWS customers in the region. |
| The GitHub repository, `fade2black/oauth-lab` | The `github_repository` default in `infra/main/pipeline.tf:23` and `infra/pipeline/pipeline.tf:30` | Your fork, as `owner/name`. |

The state bucket name and the alert email are not in the code. The steps
below pass them as variables.

## Background for readers new to OpenTofu

- **OpenTofu** is an infrastructure-as-code tool, the open-source fork of
  Terraform. You describe AWS resources in `.tf` files, and the `tofu`
  command creates, changes, or deletes the real resources so they match the
  files. Each folder below is a separate project with its own state.
- **The state** is a JSON file OpenTofu writes after each change. It records
  which real AWS resource belongs to which block in the `.tf` files, so the
  next run knows what already exists. It can contain secrets that AWS returns
  when a resource is created, so it must be stored privately and encrypted,
  and it is never committed to git.

## The three folders

| Folder | What it creates | Who applies it | Where its state lives |
|---|---|---|---|
| `bootstrap/` | The S3 bucket and KMS key that hold the state of the other two folders. | An administrator, once, from the laptop. | A local `terraform.tfstate` (git-ignored). |
| `pipeline/` | The GitHub connection and the infrastructure pipeline. | An administrator, from the laptop only. | The state bucket, key `pipeline/terraform.tfstate`, encrypted. |
| `main/` | Everything that runs the app: Cognito, network, DNS and certificate, load balancer, image registry, database, secrets, ECS, monitoring, and the app pipeline. | The infrastructure pipeline, or an administrator from the laptop. | The state bucket, key `main/terraform.tfstate`, encrypted. |

## Two pipelines, two jobs

Litepress has two pipelines. Both use CodePipeline and CodeBuild, but they
change different things:

- **The infrastructure pipeline** (`pipeline/`) runs `tofu apply`. It
  creates, changes or deletes AWS resources: the VPC, RDS, Cognito, IAM
  roles, and also the app pipeline itself.
- **The app pipeline** (`main/pipeline.tf`) creates no AWS resources. It
  builds a new Docker image of our Rails code, pushes it to the existing ECR
  repository, and tells the existing ECS service to run it. The VPC, the
  database and Cognito stay untouched.

The infrastructure pipeline builds the house. The app pipeline moves new
furniture into it.

Both pipelines write the ECS task definition, which describes the container
(image, size, secrets, environment). They stay in step through the SSM
parameter `/litepress/image-tag`:

- The app pipeline (`litepress`) is the source of truth for the image tag.
  After pushing an image, its build writes the tag to the parameter, and it
  deploys the image itself.
- The infrastructure pipeline (`litepress-infra`) is the source of truth for
  the settings. Its task definition reads the image tag from the parameter,
  so every change to the settings reaches the running app together with the
  current image.

One rule follows: do not leave an infrastructure plan waiting for approval
while the app pipeline deploys new code. The plan reads the image tag when it
is made. Approving it later would run the image tag from that moment until
the next app deploy.

## Requirements

- OpenTofu 1.13.
- An AWS CLI login with administrator rights. The AWS provider reads the
  credentials from `~/.aws/`. They never appear in the code.
- Your domain's hosted zone already in Route 53 (see "Before you start").
- The alerts email address, which is not stored in the code. Set it once per
  terminal before running `pipeline/` or `main/`:

  ```
  export TF_VAR_alert_email=you@example.com
  ```

Every folder is run with the same three commands:

```
tofu init                    # download the AWS provider (and connect to the state bucket)
tofu plan -out=<name>.tfplan # show what would be created. Changes nothing
tofu apply <name>.tfplan     # create exactly what the plan showed
```

## Step 1: bootstrap/

`bootstrap.tf` creates:

- a KMS key, rotated yearly, with the alias `alias/litepress-tofu-state`.
- an S3 bucket, `litepress-tofu-state-59376934`, that is private, encrypted with that
  key, versioned (old states are kept 90 days for recovery), reachable only
  over TLS, and protected against deletion by OpenTofu.

The digits at the end make a name collision unlikely, because bucket names are
global across all AWS accounts. If the name is still taken, replace the digits
in `state_bucket_name` in `bootstrap.tf` and in the
`state_bucket` local in `pipeline/main.tf` and `main/main.tf`.

```
cd infra/bootstrap
tofu init
tofu plan -out=bootstrap.tfplan    # must say: Plan: 9 to add, 0 to change, 0 to destroy
tofu apply bootstrap.tfplan
```

The bucket can't hold the state of the code that creates it, so bootstrap's
own state stays in a local `terraform.tfstate`. It holds no secrets, only the
ids of the bucket and the key. If it is lost, the bucket and key keep
working. They can be brought back under OpenTofu with `tofu import`.

## Step 2: pipeline/

`pipeline.tf` creates:

- **the GitHub connection** (AWS CodeConnections) to the repository, used by
  both pipelines.
- **the pipeline `litepress-infra`.** A push to the branch that changes files
  under `main/` starts it:
  1. **Source:** CodePipeline fetches the commit from GitHub.
  2. **Plan:** CodeBuild runs `tofu plan` and saves the plan, which OpenTofu
     encrypts with the state's KMS key. It plans with `-refresh=false`:
     a refresh re-reads every secret value, which the read-only plan role is
     not allowed to do. So the pipeline does not notice changes made by hand
     in the console. A `tofu plan` run from the laptop shows them.
  3. **Approval:** a person reads the plan in the log of the CodeBuild
     project `litepress-infra-plan` and approves or rejects it in the
     console.
  4. **Apply:** CodeBuild runs `tofu apply` on exactly the approved plan.
- **two CodeBuild projects and their IAM roles:** `litepress-infra-plan`
  runs with a read-only role. `litepress-infra-apply` runs with
  `PowerUserAccess` (everything except IAM) and may manage only IAM roles
  named `litepress-*`.
- **an artifact bucket** for passing the source and the plan between stages,
  and a CloudWatch log group for the build logs.

This pipeline lives in its own folder because a pipeline that applies
`main/` must not be defined inside `main/`, or it could change its own
permissions. In addition, the apply role is explicitly denied any change to
the `litepress-infra-*` roles, this pipeline and its builds, the GitHub
connection, the state bucket, the artifact bucket, and the state KMS key. The
build steps are written in `pipeline.tf`, not in the repository, so a pushed
commit cannot change what Plan and Apply run. CodeBuild downloads OpenTofu
1.13.9 and checks it against the official SHA-256 checksum before running it.

If the repository or branch differs, change `github_repository` or
`github_branch` in `pipeline/pipeline.tf` and `main/pipeline.tf`.

Push all your commits first. A new pipeline runs once by itself, on the
code that is on GitHub at that moment. If GitHub holds older code, that run
would plan the older infrastructure.

```
cd infra/pipeline
tofu init
tofu plan -out=pipeline.tfplan
tofu apply pipeline.tfplan
```

Then approve the GitHub connection once: in the AWS console, open
**Developer Tools > Settings > Connections**, select `litepress-github`, and
choose **Update pending connection**. When GitHub asks which installation of
the AWS Connector app to use, choose the one on the account that owns the
repository. With another account's installation, the pipelines fail with
"No Branch found". The GitHub login needs a person, so OpenTofu cannot do
this step.

The pipeline's first run starts before the connection is approved, so it
fails at Source with "Connection litepress-github is not available". That
failure is expected and harmless. After approving, start the pipeline again
with `aws codepipeline start-pipeline-execution --name litepress-infra`, or
push a commit that changes `main/`.

## Step 3: main/

| File | What it creates |
|---|---|
| `main.tf` | No resources. It sets the state location, the state encryption, and the AWS provider. |
| `cognito.tf` | The Cognito user pool where people sign up and log in, the app client Litepress uses for OpenID Connect login, and the hosted login page. |
| `network.tf` | A VPC in two availability zones with three pairs of subnets: public (load balancer and two NAT gateways), app (private, the app containers, which connect out only through the NAT gateway in their zone), and database (private, no route to the internet). |
| `dns.tf` | The TLS certificate for `litepress.bayram.link` in AWS Certificate Manager, validated through the Route 53 zone, and a CAA record that lets only Amazon issue certificates for the domain. |
| `alb.tf` | The load balancer: HTTP redirects to HTTPS, TLS 1.2 and 1.3 only with AEAD ciphers (no CBC), access logs, and the DNS record that points the domain at it. |
| `ecr.tf` | The image registry, with fixed tags and a vulnerability scan of every pushed image. |
| `database.tf` | RDS PostgreSQL 17 in the private subnets, encrypted, with daily backups. AWS generates the master password and keeps it in Secrets Manager. |
| `secrets.tf` | Three Secrets Manager entries: Rails' `secret_key_base` and the JWT signing key, which OpenTofu generates without ever writing them to the state, and `litepress/cognito`, which holds the four Cognito settings (issuer, client id, client secret, login domain) as JSON. |
| `ecs.tf` | The ECS cluster, task definition and service on Fargate, the SSM parameter `/litepress/image-tag` with the current image tag, the execution role, the app log group, and the firewall rules between load balancer, containers and database. The app has no AWS permissions of its own. |
| `monitoring.tf` | Email alerts through an SNS topic encrypted with its own KMS key, CloudWatch alarms on rejected login callbacks, HTTP 401 and 403 responses, server errors and unhealthy containers, a log bucket, and a CloudTrail trail, encrypted with its own KMS key, that records every AWS API call. |
| `pipeline.tf` | The app pipeline: Source (GitHub), Build (`buildspec.yml` at the repository root: tests and scanners, then the image, whose tag it writes to `/litepress/image-tag`), Deploy (ECS). |

```
cd infra/main
tofu init
tofu plan -out=main.tfplan
tofu apply main.tfplan
```

After the first apply, an administrator does one thing once:
**confirm the alerts subscription.** AWS emails a confirmation link to the
alerts address. Alerts arrive only after it is clicked. To check that the
encrypted topic delivers alarms, force one alarm into the alarm state and
wait for the email (the alarm returns to normal at its next evaluation):

```
aws cloudwatch set-alarm-state --alarm-name litepress-server-errors \
  --state-value ALARM --state-reason "Delivery test"
```

No email means the KMS key policy does not let CloudWatch use the key.

No secret has to be stored by hand: OpenTofu generates or copies every
secret the app needs (see `main/secrets.tf`), and production needs no Rails
master key. The app pipeline runs once by itself when it is created and
deploys the first image. Until that image exists, ECS keeps retrying to
start the container.

No user has to be created by hand either. Anyone can sign up on Cognito's
login page: open the app, choose **Log in**, then **Sign up**, enter an
email address, a display name (shown as the author of posts and comments)
and a password (at least 12 characters, with lower case,
upper case and a number), and type in the code Cognito emails. On the first
login, the app creates the user with the `reader` and `author` roles.

**Make the first admin.** Nobody is an admin after a fresh deployment. Sign
up and log in once, then add the `admin` role to that user with a one-off
container that runs a single Rails command and stops. A Rails console in the
running container is not possible: that needs ECS Exec, which needs a task
role, and the app deliberately has none. From the repository root:

```
EMAIL=you@example.com
TD=$(aws ecs describe-services --cluster litepress --services litepress --query 'services[0].taskDefinition' --output text)
NET=$(aws ecs describe-services --cluster litepress --services litepress --query 'services[0].networkConfiguration' --output json)

aws ecs run-task --cluster litepress --launch-type FARGATE \
  --task-definition "$TD" --network-configuration "$NET" \
  --overrides "{\"containerOverrides\":[{\"name\":\"app\",\"command\":[\"bin/rails\",\"runner\",\"u = User.find_by!(email: '$EMAIL'); u.update!(roles: u.roles | ['admin']); puts u.roles.inspect\"]}]}"
```

About a minute later, `aws logs tail /ecs/litepress --since 5m | grep -E
'admin|Error'` should show `["reader", "author", "admin"]`. Log out and in
again to see the admin pages. Further roles are then given on the admin
pages.

`tofu output` prints the app URL, the Cognito issuer, client id and login
page, the ECR repository URL, and the ARN of the database password secret.
The Cognito client secret is hidden. `tofu output -raw cognito_client_secret`
prints it for copying into the development credentials. In production the
container reads all four Cognito values from the `litepress/cognito` secret,
and when the user pool is recreated, ECS restarts the containers so they read
the new values (see `main/ecs.tf`).

## Destroy

Destroy in reverse order:

1. `cd infra/main && tofu destroy` removes everything that runs the app,
   including the database (without a final snapshot), the images in ECR, and
   the logs.
2. `cd infra/pipeline && tofu destroy` removes the pipeline and the GitHub
   connection.
3. `bootstrap/` is normally kept, and `tofu destroy` refuses to delete its
   bucket (`prevent_destroy`). This is on purpose. The bucket holds the state
   of `pipeline/` and `main/`, which is OpenTofu's only record of what exists
   in AWS. If the bucket were lost while those resources still existed,
   OpenTofu could no longer manage them, and they would have to be found and
   deleted by hand. The KMS key encrypts that state, so losing the key makes
   the state unreadable, which is just as bad. Keeping both costs about
   1 USD per month.

   To remove `bootstrap/` as well (for example, to test a deployment from
   scratch), do it by hand, and only after steps 1 and 2:

   1. In the S3 console, open the state bucket, click **Empty** (this also
      removes the old versions), then **Delete**.
   2. In the KMS console, schedule the key with the alias
      `alias/litepress-tofu-state` for deletion (AWS waits 7 to 30 days),
      and delete the alias.
   3. Delete the local files `infra/bootstrap/terraform.tfstate`,
      `terraform.tfstate.backup`, and `bootstrap.tfplan`. If they are left
      behind, the next `tofu apply` in `bootstrap/` still believes the old
      bucket and key exist.

After a new apply of `main/`, repeat the three one-time steps above.

## Cost

- `bootstrap/`: about 1 USD per month (the KMS key), plus a few cents for S3.
- `pipeline/`: about 1 USD per month, plus about 0.005 USD per build minute.
- `main/`: about 4 USD per day while it runs (load balancer, database, one
  Fargate container, public IP addresses, and the two NAT gateways, which
  alone cost about 2.50 USD per day). Deploy it for a session and destroy it
  afterwards. After `tofu destroy`, almost nothing.

## Rules

- Never change these resources by hand in the AWS console. Change the code
  and apply it.
- Never commit `terraform.tfstate`, `*.tfplan` or `.terraform/`.
- Always commit `.terraform.lock.hcl`: it pins each provider's version and
  checksums. Commit it again whenever `tofu init -upgrade` changes it.
