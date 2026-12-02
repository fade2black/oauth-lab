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
| TLS | HTTP is redirected to HTTPS; the load balancer accepts only TLS 1.2 and 1.3 with AEAD ciphers (no CBC); invalid header fields are dropped; a CAA record lets only Amazon issue certificates for the domain. | `infra/main/alb.tf:83`, `:96`, `:46`, `infra/main/dns.tf:51` |
| Network | The containers accept traffic only from the load balancer, the database only from the containers. | `infra/main/ecs.tf:32`, `:51` |
| Database | Not publicly accessible, storage encrypted, the master password generated and kept by RDS in Secrets Manager, 7 days of backups. | `infra/main/database.tf:37`, `:28`, `:33`, `:42` |
| Container | Runs as an unprivileged user, not root; the base image is pinned to Ruby 3.4.13. | `Dockerfile:52` |
| Image registry | Tags cannot be overwritten, and every image is scanned on push. | `infra/main/ecr.tf:9`, `:14` |
| Cloud permissions | The ECS task has no AWS role, so an SSRF bug finds no credentials to steal; every pipeline role is limited to what it needs. | `infra/README.md` |
| Secrets | All four app secrets live in Secrets Manager and reach the container at start, never in the image or the repository. | `infra/main/ecs.tf:220` |
| Rails | HTTPS enforced with HSTS and secure cookies (`force_ssl`); only our domain is accepted as Host (`config.hosts`, `/up` excepted for the health check). | `config/environments/production.rb` |
| Browser | A strict Content Security Policy (`default-src 'self'`, no other site may frame our pages); the session cookie is `SameSite=Lax` and holds no personal data, because the session lives on the server; pages for a logged-in user are sent with `Cache-Control: no-store`, so they do not stay in the browser cache after logout. | `config/initializers/content_security_policy.rb:34`, `:45`; `config/initializers/session_store.rb:3`; `app/controllers/application_controller.rb:6` |
| Audit | CloudTrail records every account change in all regions, with log-file validation, encrypted with its own KMS key. | `infra/main/monitoring.tf:350`, `:352`, `:310` |
| Alerts | Email alarms for failed logins, bursts of 403 and 401 responses, server errors, and an unhealthy container; the alert topic is encrypted with its own KMS key. | `infra/main/monitoring.tf:70`, `:129`, `:144`, `:27` |

## Accepted for the demo

| Setting | Why | Production |
|---|---|---|
| The containers sit in public subnets with a public IP. | A NAT gateway costs more than the whole demo; the firewall still admits only the load balancer. | Private subnets with a NAT gateway or VPC endpoints. |
| The containers may reach any HTTPS address (Trivy AWS-0104). | The post import must fetch any author-given URL; the importer blocks private addresses. | VPC endpoints plus an egress proxy. |
| One database, no Multi-AZ, no deletion protection. | Cost, and the demo is destroyed after grading. | Multi-AZ and deletion protection on. |
| Cognito MFA is optional. | Convenience during development. | MFA required, threat protection on. |
| The base image is pinned by tag, not by digest. | Dependabot proposes base-image updates weekly. | Pinned by digest. |

## Still to do before the demo

The baseline was deployed from scratch on 2026-11-23. The changes since then
(the host allowlist and the two KMS keys) are deployed just before the demo,
then checked:

1. Log in end to end, to prove `config.hosts` lets real traffic through.
2. Trigger a test alarm and confirm the email arrives through the encrypted
   topic.
3. Confirm with `aws cloudtrail get-trail-status` that CloudTrail still
   delivers with its new key.
4. Run testssl.sh against the domain to confirm the TLS settings from the
   outside.
