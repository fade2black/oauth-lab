# Deployment and Hardening Report

Litepress is deployed at `https://litepress.bayram.link` in one AWS account,
region `eu-central-1`, only for test sessions, and is torn down in between.
Every resource is OpenTofu code in `infra/`, scanned by Trivy and Semgrep
and changed only through a reviewed plan. `infra/README.md` explains how to
deploy it from scratch and how to destroy it.

```
Internet ──443──► Load balancer (TLS 1.2/1.3) ──app port──► ECS container ──5432──► RDS PostgreSQL
            80 ──► redirect to HTTPS                         (private app subnet,     (private subnet,
                                                              firewall: LB only,       no public access)
                                                              out only via NAT)
```

## Hardening in place

| Layer | Setting | Where |
|---|---|---|
| TLS | HTTP is redirected to HTTPS. The load balancer accepts only TLS 1.2 and 1.3 with AEAD ciphers (no CBC). Invalid header fields are dropped. A CAA record lets only Amazon issue certificates for the domain. | `infra/main/alb.tf:83`, `:96`, `:46`, `infra/main/dns.tf:51` |
| Network | The containers run in private subnets with no public address and connect out only through a NAT gateway in each availability zone, so nobody on the internet can connect to them. They accept traffic only from the load balancer, and the database only from the containers. The database subnets have no route to the internet. | `infra/main/network.tf:90`, `:108`, `:120`, `:77`, `infra/main/ecs.tf:32`, `:51` |
| Database | Not publicly accessible, storage encrypted, the master password generated and kept by RDS in Secrets Manager, 7 days of backups. | `infra/main/database.tf:37`, `:28`, `:33`, `:42` |
| Container | Runs as an unprivileged user, not root. The base image is pinned to Ruby 3.4.13 by its digest, so it is always exactly the same image. | `Dockerfile:12`, `:54` |
| Image registry | Tags cannot be overwritten. | `infra/main/ecr.tf:9` |
| Cloud permissions | The ECS task has no AWS role, so an SSRF bug finds no credentials to steal. Every pipeline role is limited to what it needs. | `infra/README.md` |
| Secrets | All four app secrets live in Secrets Manager and reach the container at start, never in the image or the repository. | `infra/main/ecs.tf:220` |
| Rails | HTTPS enforced with HSTS and secure cookies (`force_ssl`). Only our domain is accepted as Host (`config.hosts`, `/up` excepted for the health check). | `config/environments/production.rb` |
| Browser | A strict Content Security Policy (`default-src 'self'`, no other site may frame our pages). The session cookie is `SameSite=Lax` and holds no personal data, because the session lives on the server. Pages for a logged-in user are sent with `Cache-Control: no-store`, so they do not stay in the browser cache after logout. | `config/initializers/content_security_policy.rb:34`, `:45`, `config/initializers/session_store.rb:3`, `app/controllers/application_controller.rb:6` |
| Audit | CloudTrail records every account change in all regions, with log-file validation, encrypted with its own KMS key. | `infra/main/monitoring.tf:350`, `:352`, `:310` |
| Alerts | Email alarms for rejected login callbacks (a code or token from Cognito that fails the app's checks, 10 in a minute), bursts of 403 and 401 responses, server errors, and an unhealthy container. The alert topic is encrypted with its own KMS key. | `infra/main/monitoring.tf:70`, `:129`, `:144`, `:27` |

## When an alarm sends an email

The app writes its log to CloudWatch. A metric filter counts the log lines
that match a pattern, and an alarm checks the count. When the count reaches
the threshold, the alarm switches from OK to ALARM and sends a message to
the `litepress-alerts` topic, which emails every confirmed subscriber
(`infra/main/monitoring.tf:50`, `:57`). The email goes out only at that
switch. An alarm that is already in ALARM sends nothing more, and no email
says that the alarm is back to OK.

| Alarm | Sends an email when | Why it matters | Where |
|---|---|---|---|
| `litepress-failed-logins` | 10 or more log lines say `ID token rejected` or `Token exchange failed` within one minute. | Someone may be sending forged or replayed login callbacks, with a code or token that Cognito or the app rejects. | `infra/main/monitoring.tf:71` |
| `litepress-forbidden` | 20 or more responses are `403 Forbidden` within one minute. | Someone may be probing for pages or records their role does not allow. | `infra/main/monitoring.tf:76` |
| `litepress-unauthorized` | 20 or more responses are `401 Unauthorized` within one minute. | Someone may be guessing API client secrets. | `infra/main/monitoring.tf:81` |
| `litepress-server-errors` | The load balancer counts 5 or more `5xx` responses from the app within five minutes. | The app is failing, perhaps because of a bug or an attack that crashes requests. | `infra/main/monitoring.tf:128` |
| `litepress-unhealthy` | At least one container fails the `/up` health check for three minutes in a row. | The site may be down, and the load balancer has no healthy container to send users to. | `infra/main/monitoring.tf:143` |

`evidence/attacks/forge_callback.rb` tests the first alarm, and with 20 or
more rounds also the third.

## Accepted for the demo, and what production needs

Each row is a setting accepted for the demo, why it was accepted, and what
a production deployment must change.

| Setting | Why we accept it | Production |
|---|---|---|
| The app containers may open HTTPS connections to any address on the internet (Trivy rule AWS-0104). An attacker who takes over a container could send data to their own server. | The post import must download from any URL an author gives, so the allowed destinations cannot be listed. Outgoing data can therefore never be fully blocked. | Move the import into a separate service (for example an AWS Lambda function) outside the VPC, with no access to the database or the secrets, so an SSRF bug reaches nothing of ours. Log every fetched URL and alarm on unusual volume. |
| One database, no Multi-AZ, no deletion protection. | Cost, and the demo is destroyed after grading. | Multi-AZ and deletion protection on. |
| Cognito MFA is optional. | Convenience during development. | MFA required, threat protection on. |
| The app connects to the database as the RDS master user. | A separate least-privilege user needs changes to the infrastructure and the entrypoint. | A separate app user without the right to change the schema. Migrations run as the master user in a one-off task. |
| `tofu destroy` deletes the log bucket together with the CloudTrail logs in it (`force_destroy`), so anyone who can run OpenTofu can also erase the audit trail. | The demo is destroyed after each session, and without this setting the destroy fails while the bucket holds logs. | Keep the logs: no `force_destroy`, and S3 Object Lock, which stops anyone, administrators included, from deleting a log file for a set period. |
| The pipeline that changes our AWS setup may create new AWS roles with any permissions, even full access to the account (`AdministratorAccess`). | Adding the ceiling is extra IAM work, and the risk is small in the demo: only the owner can push code, and the owner approves every change after seeing each new role and its permissions. | Every role the pipeline creates gets a ceiling on its permissions (AWS calls it a permissions boundary). Then no new role can get full access to the account, even if someone writes it into the code. |
| Sessions and the token rate-limit counters are files in the container's `tmp/cache/` (Rails' default cache), so only one container can run, a restart logs users out, and the folder has no size limit. | One container is enough for the demo. | A shared cache with a size limit, such as Solid Cache in the database, so several containers can run. |
| A deleted post is gone for good, and the log records the request (`DELETE /posts/42`) but not who sent it. Only refused attempts are logged with the user. | The demo holds no real content, and the database backup can restore a post. | An audit log entry for every deletion and role change, with the user, the time, and the record. A soft delete, so a post can be restored. |
| ECR scans every pushed image, but nothing reads the result, so an image with a known vulnerability is still deployed. | bundler-audit and Trivy already block the build on vulnerable gems and an insecure `Dockerfile`. | The build scans the finished image (`trivy image`) and stops before deploy on a HIGH or CRITICAL finding. |
| A login callback with a forged `state` is refused without a log line (`app/controllers/sessions_controller.rb:36`), so the alarm for rejected login callbacks does not count it. | The request is refused either way, so no attacker gains access. | Log every refused callback and count it in the alarm. |
| No alarm fires when no container runs at all. `litepress-unhealthy` counts unhealthy containers, so with none it stays at 0. `litepress-server-errors` counts errors from the app, while the load balancer itself answers `503` when no container is left. | The two alarms cover a broken container, and the demo is watched by hand while it runs. | Alarm when the number of healthy containers (`HealthyHostCount`) drops below 1, and on errors from the load balancer itself (`HTTPCode_ELB_5XX_Count`). |

## Checks after deployment

After a full deployment, these checks confirm the hardening works on the
live site:

1. `/up` answers 200, and a request with a foreign `Host` header answers
   403, so `config.hosts` admits real traffic and rejects the rest.
2. Logging in works end to end.
3. Every alarm sends an email through the KMS-encrypted topic.
   `ruby evidence/attacks/forge_callback.rb 25` fires `litepress-failed-logins`
   and `litepress-unauthorized`. Reloading `/admin/users` 25 times in a
   minute as a user without the admin role fires `litepress-forbidden`.
   `aws cloudwatch set-alarm-state` tests the email of the other two without
   breaking the site.
4. `aws cloudtrail get-trail-status` shows that CloudTrail is logging and
   delivering, with no delivery error, under its KMS key.
5. testssl.sh confirms the TLS settings from outside. The results are in
   `docs/validation-report.md`.
6. A draft post imported from `https://checkip.amazonaws.com` shows the
   address the app connects out from. It must be one of the NAT gateways'
   addresses (`aws ec2 describe-nat-gateways`).
7. The ECR scan of the deployed image shows no HIGH or CRITICAL finding
   that has a fix. A finding without a fix is recorded and accepted with an
   expiry date.
