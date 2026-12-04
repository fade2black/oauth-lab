# Engineering Journal

Security decisions, tool choices, and findings, in the order they happened.
Each entry says what happened, what was decided, and why.

### 16 Nov · Build our own app
- **What happened:** The course needs a public web app to build an AppSec program around.
- **Decision:** Build a small Rails blog ("Litepress") with login, an API, user input, a database, Docker, and admin pages.
- **Why:** We control the code, so we can tag a secure baseline and then plant realistic bugs to prove the program catches them.

### 18 Nov · Default-deny authorization
- **What happened:** Each controller had its own hand-written permission checks.
- **Decision:** One grants table (`<role, action, resource, scope>`) and one `authorize!` check. Anything not listed is denied with 403 and logged.
- **Why:** One source of truth is easier to test and review. The switch closed two real gaps: any user could create posts, and editors could not edit published posts.

### 18 Nov · Machine API tokens
- **What happened:** API clients needed to log in without a person.
- **Decision:** Client-credentials grant with 15-minute RS256 tokens. Secrets stored as SHA-256 hashes and compared in constant time. The verifier accepts only RS256. The token endpoint is rate-limited.
- **Why:** These block the classic token attacks (`alg:none`, RS256-to-HS256 confusion, secret theft from the database, brute force), and the tests prove each one fails.

### 18 Nov · Admin safety rules
- **What happened:** Admins manage users and API clients, which makes their mistakes costly.
- **Decision:** An admin cannot change their own roles, `admin` has no content powers, and a new API secret is shown once with `Cache-Control: no-store`.
- **Why:** This prevents locking out the last admin, keeps duties separate, and keeps secrets out of caches, logs, and URLs.

### 18 Nov · Vulnerable Puma
- **What happened:** `bundler-audit` found seven advisories, mostly denial of service, in Puma 8.0.2, the web server.
- **Decision:** Upgrade to Puma 8.1.2 before tagging the baseline.
- **Why:** No test or code scan could see this. The gem was safe when added and became vulnerable later. Only a dependency scan catches that.

### 18 Nov · Reading the code against the requirements
- **What happened:** A side-by-side review found three gaps that every test passed: commenting on another user's draft, a weak rate-limit key, and login secrets that lived 60 minutes instead of 10.
- **Decision:** Fix each one with a test that failed first.
- **Why:** Tests check what the code was written for, not the full requirement. A manual review finds the rest.

### 19 Nov · OpenTofu for all infrastructure
- **What happened:** The AWS deployment needed to be repeatable and reviewable.
- **Decision:** Every AWS resource is OpenTofu code, chosen over Terraform (closed licence) and CloudFormation (AWS only).
- **Why:** Code is reviewed and scanned like application code, the state file is encrypted by OpenTofu itself, and infrastructure bugs can be planted and caught like code bugs.

### 19 Nov · No AWS role for the app
- **What happened:** On ECS, the address `169.254.170.2` hands out the task role's AWS keys to anything in the container, so an SSRF bug could steal them (as in the Capital One breach).
- **Decision:** The app never calls AWS, so the task gets no task role at all.
- **Why:** With no keys to hand out, even a broken URL check cannot leak AWS credentials: defence in depth.

### 20 Nov · Every secret in Secrets Manager
- **What happened:** Production used the Rails master key, which unlocks every secret at once.
- **Decision:** Four separate secrets in Secrets Manager. Two are generated so they never enter the OpenTofu state.
- **Why:** Each secret gets its own permission, audit trail, and rotation. The cost: the read-only plan role cannot read secrets, so it plans with `-refresh=false`.

### 20 Nov · Two pipelines wrote the same task definition
- **What happened:** A rule (`ignore_changes`) silenced one pipeline's changes, and a Cognito change took the app down.
- **Decision:** The app pipeline owns the image tag, OpenTofu owns everything else.
- **Why:** Each field needs exactly one owner. Silencing a writer hides the conflict until it breaks something.

### 23 Nov · SSRF guard with `ssrf_filter`
- **What happened:** The "import from URL" feature fetches any URL an author gives, the classic SSRF entry point.
- **Decision:** Use the maintained `ssrf_filter` gem instead of a hand-written check, plus HTTPS only, text only, 5 seconds, and 100 KB read piece by piece.
- **Why:** A correct address check is much harder than it looks (many encodings of "localhost"). Checking the size only after download allowed memory exhaustion.

### 23 Nov · Markdown in two layers
- **What happened:** Post and comment bodies are rendered as HTML, the classic stored-XSS path.
- **Decision:** `redcarpet` escapes typed HTML, then `Sanitize` keeps an allowlist. The Content Security Policy is a third layer.
- **Why:** A bug in one layer is caught by the next. Brakeman gives no warning on the one `html_safe`, so the tests are the real guard.

### 23 Nov · Semgrep next to Brakeman
- **What happened:** Brakeman's checks are fixed and missed the `html_safe` above.
- **Decision:** Add Semgrep later, after the seeded bugs have shown what the basic gate misses.
- **Why:** Semgrep can turn our own design rules into build failures, and running it after the baseline test shows with evidence what it adds.

### 23 Nov · Vulnerable Ruby
- **What happened:** Brakeman reported a critical remote-code-execution flaw in Ruby 3.4.10, the interpreter itself.
- **Decision:** Upgrade to 3.4.13 in all three files that pin it.
- **Why:** `bundler-audit` checks gems, not the interpreter, so the runtime and the base image need their own scan.

### 23 Nov · Comments on drafts
- **What happened:** Manual testing showed an author could comment on their own draft, and a test even asserted it.
- **Decision:** Comments only on published posts.
- **Why:** This was a missing business rule. No scanner finds those, and tests prove only that the code matches the intent, not that the intent is right.

### 23 Nov · Check every branch, deploy only one
- **What happened:** The AWS pipeline deploys whatever passes, so a bug branch the checks miss would go live.
- **Decision:** GitHub Actions checks every branch and never deploys. AWS deploys only `baseline`.
- **Why:** Bugs are tested without going live and without paying for AWS.

### 25 Nov · betterleaks as the secret scanner
- **What happened:** Nothing scanned the repository for committed secrets.
- **Decision:** betterleaks 1.10.1, the maintained successor of gitleaks (now in maintenance mode), as its own GitHub Actions step, pinned with a checksum.
- **Why:** It caught the committed AWS key (bug 9). The throwaway test-database password is a known false positive, listed in `.betterleaksignore`.

### 25 Nov · Trivy as the infrastructure scanner
- **What happened:** Nothing scanned the OpenTofu code or the `Dockerfile`.
- **Decision:** Trivy 0.76.2, pinned with a checksum and run with `--skip-check-update`, failing on HIGH and CRITICAL.
- **Why:** Trivy and KICS were both hit by a supply-chain attack in 2026, so the binary and its rules are pinned. The same commit always gives the same result.

### 26 Nov · Trivy triage
- **What happened:** The first scan found 1 CRITICAL and 6 HIGH findings, so the gate would be red on the clean baseline.
- **Decision:** Two fixed with KMS keys. Five accepted with inline ignores that name the rule, give the reason, and expire on 2027-06-01.
- **Why:** A rule-wide ignore would hide every future unencrypted bucket (tested). Trap avoided: the AWS-managed SNS key silences the finding but breaks the alarms.

### 26 Nov · Gate threshold
- **What happened:** Bug 13 (`ruby:latest`) is DS-0001 (MEDIUM), so the HIGH-and-CRITICAL gate let it through.
- **Decision:** Keep the threshold for this demo, and keep the full scan in `evidence/trivy-baseline-full.txt`.
- **Why:** Failing on MEDIUM needs 21 more findings triaged first. In production, every finding is handled and the gate fails on MEDIUM too.

### 26 Nov · Trivy misses IAM wildcards
- **What happened:** Bug 14 gave a role every action on every resource, and the Trivy gate stayed green.
- **Why:** Trivy's only rule for this (AWS-0057) is deprecated and no longer runs.
- **What we do:** A Semgrep rule will catch it, because no single scanner covers everything.

### 26 Nov · Trivy misses the task-definition secret
- **What happened:** Bug 10 (a plain-text secret in the ECS task definition) stayed green with Trivy in the gate.
- **Why:** The rule exists (AWS-0036), but one value known only after deploy inside `jsonencode` hides the whole container definition from Trivy.
- **What we do:** Re-test bugs 5, 10, 13, and 14 after Semgrep, and write a custom rule only for what all tools still miss.

### 30 Nov · Vulnerable websocket-driver
- **What happened:** The first run of the split CI failed at `bundler-audit`: a Critical advisory (GHSA-pf93-24xc-xgxc, message corruption and denial of service) for `websocket-driver` 0.8.2, which Rails' Action Cable pulls in. The same check passed on the laptop.
- **Decision:** Upgrade to 0.9.1, which also raises `websocket-extensions` to 0.3.0.
- **Why:** The laptop used a 13-day-old copy of the advisory database, while CI downloads a fresh one on every run. A local pass proves little. The CI gate is the source of truth.

### 30 Nov · One CI job per scanner, plus a daily run
- **What happened:** betterleaks and Trivy ran as steps inside the Ruby test job, although neither needs Ruby or the database, and Semgrep needs Python, which that container lacks.
- **Decision:** Four jobs (`checks`, `secrets`, `trivy`, `semgrep`), Semgrep's image pinned by version and digest, and a daily 06:00 UTC run on `baseline`, now the default branch.
- **Why:** A red mark names the tool that failed, and a new advisory is found even when nobody pushes.

### 30 Nov · Semgrep rules: a committed copy and our own rules
- **What happened:** `p/ruby` changes whenever its maintainers update it, and it has no rule for `==` on secrets, unsafe `JWT.decode`, or IAM wildcards (Trivy's own IAM rule is deprecated).
- **Decision:** Commit a copy of `p/ruby`. Write three custom rules, each with a test file that `semgrep test` checks in CI. No exclusions inside the rules, only a `nosemgrep` with the reason on the accepted line.
- **Why:** The same commit gives the same result. A false positive costs a minute, a missed bug a breach. And a rule test proves the rule still sees what it should.

### 30 Nov · Host allowlist
- **What happened:** Production accepted any `Host` header, and Rails builds redirect URLs from it.
- **Decision:** `config.hosts` allows only `litepress.bayram.link`, with an exception for `/up`, the load balancer's health check.
- **Why:** It closes the whole class of Host header injection for one line. Without the `/up` exception every health check gets a 403 and the site goes down.

### 01 Dec · Re-run of the bug branches and a fourth rule
- **What happened:** Scanning all 14 bug branches with Semgrep, Trivy, and betterleaks: the custom rules catch bugs 4, 5, and 14. `p/ruby` catches none (it misses the SQL injection, whose input comes through a local variable). Bug 10, a plain-text `SECRET_KEY_BASE` in the task definition, was still missed by everything.
- **Decision:** Add a Semgrep rule that flags a secret-like name with a plain value (ECS `environment`, CodeBuild variables) or a `valueFrom` that is not an ARN, instead of a betterleaks regex.
- **Why:** It checks the block, not the value, so it also catches a secret set from a variable, and it keeps all custom rules in one folder with one test convention.

### 01 Dec · A bug for the generic Semgrep pack
- **What happened:** `p/ruby` caught none of bugs 1 to 14. On copies of `baseline`, `force_ssl = false` and MD5 were caught only by `p/ruby`, `VERIFY_NONE` by it and Brakeman, and a CSRF opt-out by nothing.
- **Decision:** Seed bug 16, `force_ssl = false`. Leave CSRF opt-outs to code review.
- **Why:** It shows what the pack adds that no other tool does. CSRF protection is on by default in Rails and the app never turns it off.

### 01 Dec · Documents that promised more than the code
- **What happened:** Checking the documents against the code found Dependabot promised (DEP-3) but never configured, and Cognito MFA described as enforced while `cognito.tf:40` makes it optional.
- **Decision:** Add `.github/dependabot.yml` (gems, actions, base image, weekly). Keep MFA optional in the demo and state that production must require it.
- **Why:** A control that exists only on paper gives false confidence, and no scanner compares documents with code.

### 01 Dec · First Dependabot round
- **What happened:** Dependabot opened five pull requests. jwt 3.3.2 broke two attack tests: the gem now refuses to sign an HS256 token with a public key, so the tests could no longer build the forged token. Puma 8.1.3 fixed five advisories, one of them log injection, which the daily `bundler-audit` run had not reported.
- **Decision:** Build the forged tokens by hand in the tests (`test/support/forged_token.rb`), check that they are real HS256 tokens, then rebase and merge. Merge Puma at once.
- **Why:** An attacker never uses our gem, so the tests must not depend on it. And an update is merged only when all four jobs are green on it.

### 02 Dec · A red gate nobody looked at
- **What happened:** Commenting out the only line of `config/bundler-audit.yml` left a file with no YAML document, which bundler-audit 0.9.3 refuses. GitHub Actions went red within 6 minutes (push on 1 Dec) and again in the daily run, but nobody looked. The failure surfaced only when the AWS pipeline stopped the deploy, about 20 hours later.
- **Decision:** Write `ignore: []`. Watch the GitHub notification for failed runs.
- **Why:** A gate only helps if someone reads it. Without branch protection a red check does not stop a push.

### 02 Dec · TLS check from outside
- **What happened:** testssl.sh gave grade A+ but found CBC ciphers in TLS 1.2 (LUCKY13) and no DNS CAA record. Three more notes (no OCSP stapling, no post-quantum key exchange, SHA-1 signatures) come from what the AWS load balancer supports.
- **Decision:** Switch to the restricted policy `ELBSecurityPolicy-TLS13-1-2-Res-2021-06` and add a CAA record for `amazon.com`. Accept the other three.
- **Why:** Both fixes are one change each and cost only Internet Explorer 11 on old Windows.

### 02 Dec · Logged-in pages stayed in the browser cache
- **What happened:** In the manual pentest, Back after logout still showed the last page as logged in. Rails' default `Cache-Control: private, max-age=0, must-revalidate` lets the browser keep the page (CWE-525). No scanner reported it.
- **Decision:** Send `no-store` to logged-in users only, with a test that fails without it.
- **Why:** On a shared computer the next person could read drafts or admin pages. Anonymous pages can still be cached.

### 02 Dec · AI review against tools and tests
- **What happened:** On one merged copy with all 15 bugs, tools plus tests found 14 (missed bug 13). Four blind AI runs found 13 to 15 each (bug 5 missed in three). The AI also found that bug 1 is a syntax error, the master database user, tag-pinned actions, an ignored lock file, and an admin-capable infra role.
- **Decision:** Use AI as an extra reviewer, run twice, every finding checked by a person.
- **Why:** Each side missed a different bug. Neither found PT-9.

## A crash that told attackers which client ids exist

- **What happened:** The AI review found that `/oauth/token` answered 500 for a real client id with no secret (`Digest::SHA256.hexdigest(nil)` raises) but 401 for an unknown id, so an attacker could list valid client ids and then use the per-client rate limit to lock a client out.
- **Decision:** Reject a missing or non-string secret before the lookup (`app/models/api_client.rb:27`), with a test that sends no secret and an array.
- **Why:** Every failure must look the same from outside (CWE-204).

## The app containers move behind NAT gateways

- **What happened:** The containers ran in public subnets with their own public IP addresses, so one firewall rule was all that kept the internet from connecting to them.
- **Decision:** Run them in private app subnets with no public address, and connect out through one NAT gateway per availability zone (`infra/main/network.tf:90`, `:108`, `:120`). The database subnets keep no internet route.
- **Why:** Two layers instead of one. The demo runs only for a session of a few hours, so the NAT gateways cost cents.
