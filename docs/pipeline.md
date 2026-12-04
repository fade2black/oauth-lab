# DevSecOps Pipeline

Litepress has three pipelines. GitHub Actions checks every branch and
deploys nothing. Two AWS pipelines deploy only the `baseline` branch: one
for the app, one for the infrastructure.

```
push to any branch ──► GitHub Actions: checks · secrets · trivy · semgrep   (no deploy)

push to baseline ───► AWS app pipeline:   Source ► bin/ci + build image ► deploy to ECS
                  └─► AWS infra pipeline: Source ► tofu plan ► human approval ► tofu apply
                      (only when files under infra/main/ change)
```

## GitHub Actions (`.github/workflows/ci.yml`)

It runs on every push and pull request (changes to documents only are
skipped), and every day at 06:00 UTC on `baseline`, so a new advisory turns
the run red without a push. Each scanner has its own job, so a red mark
names the tool that failed:

| Job | What it runs | Fails when |
|---|---|---|
| `checks` | `bin/ci`: RuboCop, bundler-audit, Brakeman, the tests, the seeds | any step fails or Brakeman warns |
| `secrets` | betterleaks over the branch's whole history | a secret is found |
| `trivy` | Trivy over the OpenTofu code and the `Dockerfile` | a HIGH or CRITICAL finding |
| `semgrep` | the custom rule tests, then `p/ruby` and the four custom rules | a rule test fails or any finding |

Dependabot opens weekly pull requests for gems, actions, and the base image.
They go through the same four jobs.

## AWS app pipeline (`infra/main/pipeline.tf`, `buildspec.yml`)

1. **Source:** CodePipeline fetches the new commit on `baseline` from
   GitHub.
2. **Test and build:** CodeBuild runs `bin/ci` in the same Ruby image the
   `Dockerfile` uses, against a throw-away PostgreSQL. Any failure stops the
   build. It then builds the image, pushes it to ECR, which scans it (the deploy does not wait for the result), and
   records its tag in the SSM parameter `/litepress/image-tag`.
3. **Deploy:** ECS replaces the running container with the new image.

## AWS infrastructure pipeline (`infra/pipeline/pipeline.tf`)

1. **Source:** a push to `baseline` that changes files under `infra/main/`.
2. **Plan:** `tofu plan` with a read-only role. The plan is encrypted.
3. **Approval:** a person reads the plan and approves or rejects it.
4. **Apply:** `tofu apply` runs exactly the approved plan.

The apply role may not change its own roles, this pipeline, the state
bucket, or the state key, and the build steps live in OpenTofu, not in the
repository, so a pushed commit cannot change what Plan and Apply run.

## Security properties

- **Every check runs on every branch,** so a bug is found without
  deploying it.
- **Every tool is pinned** (by `Gemfile.lock`, checksum, or digest), so the
  same commit gives the same result.
- **No infrastructure change without a person reading the plan.**
- **Secrets never pass through the pipeline:** ECS reads them from Secrets
  Manager when the container starts.

## Known gap

The AWS app pipeline runs only `bin/ci`. betterleaks, Trivy, and Semgrep run
only in GitHub Actions, and nothing stops a push to `baseline` while they are
red, because branch protection is not available for a private repository on
a free GitHub plan. In production, branch protection would require all four
jobs to pass before a merge, or the app pipeline would run the same four
checks.
