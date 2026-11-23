# Application Overview - Litepress

## 1. Purpose
A small multi-user blog / content management application. Employees author,
review, and publish blog content; the public reads published posts, and
logged-in users leave comments. It also exposes a machine-to-machine JSON API for integrations. The
application is intended to be publicly accessible on the internet.

## 2. Main technologies
- **Language/framework:** Ruby 3.4, Ruby on Rails 8.1 (Propshaft, Puma).
- **Datastore:** PostgreSQL (Active Record).
- **Identity provider:** Amazon Cognito user pool (OpenID Connect).
- **Key libraries:** `jwt` (API token signing/verification), `redcarpet` +
  `sanitize` (Markdown rendering with HTML allowlist), `brakeman`,
  `bundler-audit`, `rubocop` (dev/security tooling), `webmock` (tests).
- **Packaging/deploy:** Docker image built by AWS CodeBuild and run on Amazon
  ECS (Fargate); docker compose for local development.
- **Infrastructure as code:** OpenTofu (the open-source fork of Terraform)
  defines every AWS resource; its state is kept in an encrypted S3 bucket.

## 3. Architecture

```mermaid
flowchart LR
    Browser["Browser<br/>users and visitors<br/>HTTPS, session cookie"]
    APIClient["API client<br/>external system<br/>client credentials, JWT"]

    subgraph AWS["AWS account"]
        ALB["Application Load Balancer<br/>HTTPS, ACM certificate<br/>litepress.bayram.link"]
        Rails["Rails 8 app on ECS Fargate<br/>Web UI and JSON API<br/>OIDC client for Cognito<br/>/oauth/token issues JWTs<br/>RBAC checks"]
        DB[("RDS PostgreSQL<br/>posts, users, clients")]
        SM[("Secrets Manager<br/>client secret, DB password,<br/>JWT signing key")]
        Cognito["Cognito user pool<br/>signs users in<br/>ID token with identity (sub, iss)"]
        CP["CodePipeline + CodeBuild<br/>test, scan, build"]
        ECR["ECR<br/>image to deploy, scanned"]
        CW["CloudWatch + CloudTrail<br/>logs, alarms, audit"]
    end

    GH["GitHub repository"]
    Images["Image hosts<br/>https URLs from authors<br/>fetched by the server"]

    Browser --> ALB --> Rails
    APIClient --> ALB
    Browser -. "redirect to sign in" .-> Cognito
    Rails -- "code exchange" --> Cognito
    Rails -- "fetch image" --> Images
    Rails --> DB
    Rails -- "secrets at start-up" --> SM
    Rails -- "logs" --> CW
    GH -- "source" --> CP
    CP -- "push image" --> ECR
    ECR -- "deploy" --> Rails
```

Trust boundaries (detailed in the Phase II threat model): internet ↔ application,
application ↔ database, application ↔ external IdP, application ↔ external image
hosts, and the delivery pipeline ↔ the running app. The IdP is trusted for human
identity; the application is the sole authority for authorization (RBAC) and for
machine identity (API tokens).

## 4. Deployment model
- **Local development only:** docker compose (PostgreSQL container) for a
  reproducible dev/test environment. Not used in production.
- **Infrastructure:** every AWS resource is OpenTofu code in `infra/`. A
  small `infra/bootstrap/` (state bucket, GitHub connection, pipelines and
  their roles) is applied once by the administrator; everything else in
  `infra/main/` is applied only by the infrastructure pipeline after a
  reviewed plan.
- **Production (AWS):** AWS CodePipeline takes the source from GitHub,
  AWS CodeBuild tests, scans, and builds the image and pushes it to Amazon ECR,
  and the pipeline deploys it to Amazon ECS on Fargate. An Application Load
  Balancer ends HTTPS with an AWS Certificate Manager certificate for
  `litepress.bayram.link` (DNS in Amazon Route 53). Stateless app; no secrets
  baked into the image.
- **Database (production):** Amazon RDS for PostgreSQL in private subnets -
  least-privilege application role, TLS-required connections, not publicly
  exposed.
- **Secrets:** AWS Secrets Manager, injected into the ECS task at runtime;
  Rails encrypted credentials for app-level config. No secrets in the repo or
  image.
- **Identity:** an Amazon Cognito user pool dedicated to this application.
- **Logging and audit:** application logs and alarms in Amazon CloudWatch,
  alerts through Amazon SNS, and AWS CloudTrail for every change to the account.

## 5. External dependencies
- **Amazon Cognito** - OIDC provider for human authentication (discovery,
  authorize, token, JWKS, logout endpoints).
- **RubyGems packages** - application and tooling dependencies (tracked in
  `Gemfile.lock`, scanned for known vulnerabilities).
- **External text hosts** - arbitrary HTTPS URLs supplied by authors to import a
  post body from a text or Markdown file (controlled, SSRF-guarded egress).
- **Base Docker image** - upstream Ruby image (patched/scanned).
- **GitHub** - source repository and Dependabot.
- **AWS platform services** - CodePipeline, CodeBuild, ECR, ECS on Fargate,
  Application Load Balancer, ACM, Route 53, RDS for PostgreSQL, Secrets
  Manager, CloudWatch, SNS, and CloudTrail (managed infrastructure).

## 6. User types (principals)
An authenticated user holds one or more of these roles and may do whatever any
of them allows. A new user starts as a reader and an author.
- **Anonymous** - not logged in; reads published posts only.
- **Reader** - creates, edits, and deletes their own comments.
- **Author** - creates, edits, deletes, and publishes their own posts and drafts.
- **Editor** - edits any published post; cannot publish, delete, or see drafts.
- **Moderator** - deletes any comment.
- **Admin** - manages users (roles, enable/disable) and API clients; no content
  rights unless also given another role, such as moderator.
- **API client** - non-human machine principal authenticating via client
  credentials; holds exactly one role, resolved from the database per request.

## 7. Authentication methods
- **Humans:** OpenID Connect against the Amazon Cognito user pool - authorization
  code flow with PKCE, `state` and `nonce` bound to the server-side session,
  single-use short-lived values, ID-token validation
  (signature/iss/aud/exp/nonce/token_use), identity keyed by `sub`+`iss`. Session reset on login; logout clears app + IdP session.
- **Machines:** OAuth 2.0 client-credentials grant at `/oauth/token`; the
  application issues a short-lived RS256-signed JWT (iss/aud/sub/exp/iat/jti),
  verified with a fixed algorithm on each API request. Client secrets stored only
  as SHA-256 hashes; constant-time comparison.

## 8. Administrative functionality
- Manage users: view users and roles, disable/enable accounts.
- Manage API clients: create (secret shown once), rotate secret, revoke.

## 9. Why this application is suitable for security assessment
It concentrates, in a small codebase under my control, the high-value AppSec risk
areas the course targets: authentication and session handling, authorization /
access control, machine-to-machine tokens (JWT), untrusted user input
(injection, XSS, SSRF), secrets management, dependency risk, and public
deployment. Because it is self-built, a known-good baseline can be tagged and
realistic vulnerabilities deliberately introduced, so the security program can be
demonstrated detecting regressions rather than only asserting coverage.
