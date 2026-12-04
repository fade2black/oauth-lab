# Tool Selection and AppSec Strategy

## Strategy

Each tool covers one kind of risk, runs on every push and every day, and
fails the build on its own, so a red mark names the tool. Tools are chosen
for the risks in the threat model, not for their number. Where no tool
covered a bug, a small custom rule was written and tested. The
coverage table in `docs/validation-report.md` shows that no single tool is
enough: 13 of the 16 bugs are caught by exactly one tool.

## Tools in use

| Risk | Tool | Why this tool | How it runs |
|---|---|---|---|
| Insecure Rails code | **Brakeman** | Built for Rails: it understands controllers, models, and views, and needs no setup. | `bin/ci`, fails on any warning (`config/ci.rb:9`). |
| Vulnerable gems | **bundler-audit** | It checks `Gemfile.lock` against the RubySec advisory database, which also imports GitHub's advisories. | `bin/ci` (`config/ci.rb:8`), plus the daily 06:00 UTC run, which found the `websocket-driver` advisory without any push. |
| Outdated dependencies | **Dependabot** | Free on GitHub, and it opens a pull request that CI checks like any other change. | Weekly, for gems, GitHub Actions, and the Ruby base image (`.github/dependabot.yml`). |
| Committed secrets | **betterleaks** 1.10.1 | The maintained successor of gitleaks, which is now in maintenance mode. It scans the branch's whole history. | Its own job. The binary is pinned and checked against its SHA-256. |
| Insecure infrastructure and `Dockerfile` | **Trivy** 0.76.2 | It reads OpenTofu and Dockerfiles with no account and no server. KICS was the alternative. Both were hit by the same supply-chain attack in 2026, which is why the binary is pinned. | Its own job. Pinned binary with a checksum and `--skip-check-update`, so the rules change only when we upgrade. Fails on HIGH and CRITICAL. |
| Project-specific mistakes | **Semgrep** 1.187.0 | Rules are short YAML that look like the code, and each rule has a test. It catches what the fixed checks above cannot. | Its own job in the official image, pinned by digest: a committed copy of the `p/ruby` pack and four custom rules (timing-unsafe comparison, unsafe `JWT.decode`, IAM wildcard actions, plain-text secrets in ECS and CodeBuild settings). |
| Business logic and access control | **The test suite** | No scanner knows our permission rules, so each risk in the threat model has a test, including the token attacks and the IDOR checks. | `bin/ci`. |
| Vulnerable OS packages in the image | **Amazon ECR image scanning** | Built into the registry, no extra tool. | On every push of an image (`infra/main/ecr.tf:14`). The pipeline does not read the result, so it does not block a deploy. |

## Choices behind the tools

- **Pinned versions everywhere.** Brakeman and bundler-audit are pinned by
  `Gemfile.lock`, betterleaks and Trivy by version and SHA-256, and the
  Semgrep image by digest, so the same commit always gives the same result and
  a compromised release cannot slip in unnoticed.
- **Free and open-source only.** Every tool runs without an account or a
  licence, so anyone can rerun the pipeline.
- **A false positive is better than a missed bug.** Custom rules have no
  exclusions. An accepted finding carries a written reason on the line
  above it (`# nosemgrep: <rule>`, `#trivy:ignore:<rule>:exp:<date>`).
- **A copy of `p/ruby`, not the live registry.** The pack changes whenever
  its maintainers update it. A copy changes only on purpose.

## Considered and not used

| Tool | Why not |
|---|---|
| CodeQL | Free only for public repositories. This one is private. |
| Snyk, Semgrep Pro rules | They need an account and send code or results to a third party. |
| Semgrep taint mode | The free edition follows data only within one method, and our bugs cross methods. |
| KICS | One infrastructure scanner is enough for the demo, and Trivy also reads the `Dockerfile`. |
| Dependabot for OpenTofu providers | No advisory database covers them, so it would bring only version noise. Providers are updated by hand with a `tofu plan` review. |
| Nmap, Nikto, Nessus | Cut for time. The pentest uses testssl.sh and manual tests. |
