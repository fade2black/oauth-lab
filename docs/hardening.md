# Deployment and Hardening Report

Litepress runs at `https://litepress.bayram.link` in one AWS account, region
`eu-central-1`. Every resource is OpenTofu code in `infra/`, scanned by Trivy
and Semgrep and changed only through a reviewed plan. `infra/README.md`
explains how to deploy it from scratch and how to destroy it.

```
Internet ──443──► Load balancer (TLS 1.2/1.3) ──app port──► ECS container ──5432──► RDS PostgreSQL
            80 ──► redirect to HTTPS                         (public subnet,          (private subnet,
                                                              firewall: LB only)        no public access)
```

## Hardening in place

| Layer | Setting | Where |
|---|---|---|
| TLS | HTTP is redirected to HTTPS. The load balancer accepts only TLS 1.2 and 1.3 with AEAD ciphers (no CBC). Invalid header fields are dropped. A CAA record lets only Amazon issue certificates for the domain. | `infra/main/alb.tf:83`, `:96`, `:46`, `infra/main/dns.tf:51` |
| Network | The containers accept traffic only from the load balancer, the database only from the containers. | `infra/main/ecs.tf:32`, `:51` |
| Database | Not publicly accessible, storage encrypted, the master password generated and kept by RDS in Secrets Manager, 7 days of backups. | `infra/main/database.tf:37`, `:28`, `:33`, `:42` |
| Container | Runs as an unprivileged user, not root. The base image is pinned to Ruby 3.4.13. | `Dockerfile:52` |
| Image registry | Tags cannot be overwritten, and every image is scanned on push. | `infra/main/ecr.tf:9`, `:14` |
| Cloud permissions | The ECS task has no AWS role, so an SSRF bug finds no credentials to steal. Every pipeline role is limited to what it needs. | `infra/README.md` |
| Secrets | All four app secrets live in Secrets Manager and reach the container at start, never in the image or the repository. | `infra/main/ecs.tf:220` |
| Rails | HTTPS enforced with HSTS and secure cookies (`force_ssl`). Only our domain is accepted as Host (`config.hosts`, `/up` excepted for the health check). | `config/environments/production.rb` |
| Browser | A strict Content Security Policy (`default-src 'self'`, no other site may frame our pages). The session cookie is `SameSite=Lax` and holds no personal data, because the session lives on the server. Pages for a logged-in user are sent with `Cache-Control: no-store`, so they do not stay in the browser cache after logout. | `config/initializers/content_security_policy.rb:34`, `:45`, `config/initializers/session_store.rb:3`, `app/controllers/application_controller.rb:6` |
| Audit | CloudTrail records every account change in all regions, with log-file validation, encrypted with its own KMS key. | `infra/main/monitoring.tf:350`, `:352`, `:310` |
| Alerts | Email alarms for failed logins, bursts of 403 and 401 responses, server errors, and an unhealthy container. The alert topic is encrypted with its own KMS key. | `infra/main/monitoring.tf:70`, `:129`, `:144`, `:27` |

## Accepted for the demo, and what production needs

Each row is a setting accepted for the demo, why it was accepted, and what
a production deployment must change.

| Setting | Why | Production |
|---|---|---|
| The containers sit in public subnets with a public IP. | A NAT gateway costs more than the whole demo. The firewall still admits only the load balancer. | Private subnets with a NAT gateway or VPC endpoints. |
| The containers may reach any HTTPS address (Trivy AWS-0104). | The post import must fetch any author-given URL. The importer blocks private addresses. | VPC endpoints plus an egress proxy. |
| One database, no Multi-AZ, no deletion protection. | Cost, and the demo is destroyed after grading. | Multi-AZ and deletion protection on. |
| Cognito MFA is optional. | Convenience during development. | MFA required, threat protection on. |
| The app connects to the database as the RDS master user. | A separate least-privilege user needs changes to the infrastructure and the entrypoint (issue #13). | A separate app user without the right to change the schema. Migrations run as the master user in a one-off task. |
| The log bucket with the CloudTrail logs can be deleted with its contents (`force_destroy`). | Without it the demo cannot be torn down after grading (issue #12). | No `force_destroy`, and S3 Object Lock on the audit logs. |
| The infrastructure pipeline's apply role can create a `litepress-*` role with any policy, so it could grant itself admin rights. | Only the owner can push, and every apply waits for a person's approval (issue #14). | A permissions boundary that every `litepress-*` role must carry. |
| Sessions and the token rate-limit counters are files in the container's `tmp/cache/` (Rails' default cache), so only one container can run, a restart logs users out, and the folder has no size limit. | One container is enough for the demo. | A shared cache with a size limit, such as Solid Cache in the database, so several containers can run. |
| A deleted post is gone for good, and the log records the request (`DELETE /posts/42`) but not who sent it. Only refused attempts are logged with the user. | The demo holds no real content, and the database backup can restore a post. | An audit log entry for every deletion and role change, with the user, the time, and the record. A soft delete, so a post can be restored. |
| The base image is pinned by tag, not by digest. | Dependabot proposes base-image updates weekly. | Pinned by digest. |

## Checks after deployment

After a full deployment, these checks confirm the hardening works on the
live site:

1. `/up` answers 200, and a request with a foreign `Host` header answers
   403, so `config.hosts` admits real traffic and rejects the rest.
2. Logging in works end to end.
3. A test alarm arrives by email through the KMS-encrypted topic.
4. `aws cloudtrail get-trail-status` shows that CloudTrail is logging and
   delivering, with no delivery error, under its KMS key.
5. testssl.sh confirms the TLS settings from outside. The results are in
   `docs/validation-report.md`.
