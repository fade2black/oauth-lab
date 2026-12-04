# Secure Development Policy

This policy applies to everyone who changes Litepress: its code, its
dependencies, its container image, and its AWS infrastructure code. "Must"
is a rule. "should" is the expected practice.

## 1. Pull request reviews

- Every change reaches `baseline` through a pull request. Nobody pushes to
  `baseline` directly.
- A pull request must be approved by one person other than its author.
- The reviewer must check the pre-merge list in `docs/developer-guidance.md`.
  Changes to authorization, login, the API token code, the importer, the
  Markdown helper, or `infra/` must be reviewed by someone who knows that
  area.

## 2. Dependency management

- Gems, GitHub Actions, the base image, and every downloaded tool must be
  pinned (`Gemfile.lock`, a commit SHA, a version, or a SHA-256 checksum).
- Dependabot opens update pull requests weekly. They follow the same review
  and gate rules as any other change, and a major version also needs its
  release notes read.
- A new dependency needs a reason in the pull request, and should be
  avoided when a few lines of our own code would do.

## 3. Secret handling

- No secret may ever be committed, in code, configuration, tests, or
  infrastructure code.
- Production secrets live only in AWS Secrets Manager and reach the app
  through the ECS `secrets` setting. Development secrets live in the Rails
  encrypted credentials.
- API client secrets are stored only as hashes and shown once.
- A secret that was committed or exposed must be rotated at once, even if
  the commit is removed, and reported as a Critical finding.

## 4. Security testing expectations

- All four GitHub Actions jobs (checks and tests, secrets, Trivy, Semgrep)
  must be green before a merge. They also run every day at 06:00 UTC.
- Every security fix must come with a test that fails without the fix.
- New code that handles permissions, user input turned into SQL or HTML,
  outbound requests, secrets, or tokens must have tests for the attack, not
  only for the normal case.
- The deployed app must be tested from outside (TLS check and manual
  tests of the main attack paths) before each release, at least once a
  quarter.

## 5. Release approvals

- The app is released only from `baseline`, through the AWS app pipeline,
  which repeats the checks and tests before it builds the image.
- Infrastructure changes are released only through the infrastructure
  pipeline, after a person has read the plan and approved it.
- No release goes out while a High or Critical finding is open, unless an
  exception has been approved (section 6).

## 6. Security exception process

- A finding that cannot be fixed by its deadline (`docs/findings-management.md`)
  needs an exception: a "Security finding" issue that states the risk, the
  reason, any compensating control, the person who accepts it, and an
  expiry date of at most six months.
- High and Critical exceptions must be accepted by the product owner, not
  by the developer alone.
- In the code, an exception is written on the affected line, with the
  reason above it (`nosemgrep`, `trivy:ignore` with its expiry), never as a
  rule-wide ignore.
- Exceptions are reviewed in the monthly findings review, and an expired
  one is reopened.

## Where the demo falls short

The repository is private on a free GitHub plan, which cannot enforce
branch protection, so sections 1 and 4 are followed by convention rather
than enforced. With one developer, the second reviewer in section 1 is not
available. In production both must be enforced by GitHub settings.

The AI review found two parts of section 2 not met: the GitHub Actions were
pinned by version tag, and the OpenTofu provider lock files were ignored.
Both were fixed after the review: the actions are pinned by commit SHA
(`.github/workflows/ci.yml:37`), and the lock files are committed
(`infra/main/.terraform.lock.hcl`).
