# OWASP and CWE Mapping

This page maps every bug and every finding from testing the deployed
app to its OWASP Top 10 category and its CWE (Common Weakness Enumeration)
number. The threat model was written against the OWASP Top 10 (2021), so
this mapping uses the same edition. The "Threat" column names the attack
scenario in `docs/threat-model.md` (A1 to A10 there are our own scenarios,
not OWASP categories).

## Bugs and findings

| Item | Weakness | OWASP Top 10 (2021) | CWE | Threat | Caught by |
|---|---|---|---|---|---|
| Bug 1 | SQL injection in search | A03 Injection | CWE-89 | A6 | Brakeman, tests |
| Bug 2 | SSRF in the post import | A10 Server-Side Request Forgery | CWE-918 | A3 | Tests |
| Bug 3 | Stored XSS through Markdown | A03 Injection | CWE-79 | A7 | Tests |
| Bug 4 | A JWT check with verification off | A02 Cryptographic Failures | CWE-347 | A4 | Tests, Semgrep custom rule |
| Bug 5 | `==` on a client secret | A02 Cryptographic Failures | CWE-208 | A5 | Semgrep custom rule |
| Bug 6 | An admin action without `authorize!` | A01 Broken Access Control | CWE-862 | A1 | Tests |
| Bug 7 | A draft readable by other users (IDOR) | A01 Broken Access Control | CWE-639 | A2 | Tests |
| Bug 8 | Login CSRF through an unbound `state` | A01 Broken Access Control | CWE-352 | A8 | Tests |
| Bug 9 | A committed AWS access key | A07 Identification and Authentication Failures | CWE-798 | A5 | betterleaks |
| Bug 10 | `SECRET_KEY_BASE` in plain text in the ECS task definition | A05 Security Misconfiguration | CWE-312 | A5, A10 | Semgrep custom rule |
| Bug 11 | A vulnerable gem (redcarpet 3.5.0) | A06 Vulnerable and Outdated Components | CWE-1395 | A9 | bundler-audit |
| Bug 12 | The container runs as root | A05 Security Misconfiguration | CWE-250 | A10 | Trivy |
| Bug 13 | An unpinned base image (`ruby:latest`) | A08 Software and Data Integrity Failures | CWE-494 | A9 | None (Trivy reports it as MEDIUM, below the gate) |
| Bug 14 | An IAM policy with a wildcard action | A05 Security Misconfiguration | CWE-269 | A10 | Semgrep custom rule |
| 15 | `websocket-driver` 0.8.2 (GHSA-pf93-24xc-xgxc, real) | A06 Vulnerable and Outdated Components | CWE-1395 | A9 | bundler-audit |
| Bug 16 | `config.force_ssl = false` in production | A02 Cryptographic Failures | CWE-319 | none | Semgrep `p/ruby` |
| TLS-1 | CBC ciphers in TLS 1.2 | A02 Cryptographic Failures | CWE-327 | none | testssl.sh |
| TLS-2 | No DNS CAA record | A05 Security Misconfiguration | none fits | none | testssl.sh |
| PT-9 | Logged-in pages stay in the browser cache | A04 Insecure Design | CWE-525 | none | Manual pentest |

The informational TLS findings (TLS-3 to TLS-5) were accepted and are not
mapped.

## Coverage by OWASP category

| OWASP Top 10 (2021) | Items | Controls that hold it |
|---|---|---|
| A01 Broken Access Control | Bugs 6, 7, 8 | `authorize!` and the grants table, `state` bound to the session; authorization and login tests; PT-1 to PT-3 and PT-8 |
| A02 Cryptographic Failures | Bugs 4, 5, 16; TLS-1 | Fixed-algorithm JWT, `secure_compare`, `force_ssl`, the restricted TLS policy; PT-4 |
| A03 Injection | Bugs 1, 3 | Bound parameters, the Markdown allowlist and the CSP; PT-5, PT-6 |
| A04 Insecure Design | PT-9 | The threat model and the manual pentest; `no-store` for logged-in pages |
| A05 Security Misconfiguration | Bugs 10, 12, 14; TLS-2 | Secrets Manager, a non-root container, least-privilege IAM, the CAA record |
| A06 Vulnerable and Outdated Components | Bugs 11, 15 | bundler-audit on every push and daily, Dependabot weekly |
| A07 Identification and Authentication Failures | Bug 9 | Cognito with PKCE, `sub` and `iss` identity, betterleaks |
| A08 Software and Data Integrity Failures | Bug 13 | Pinned tools with checksums, a pinned base image, approved infrastructure plans |
| A09 Security Logging and Monitoring Failures | No bug | CloudWatch alarms on failed logins, 401, 403, and 5xx, CloudTrail; tested with a forced alarm on 2026-12-02 |
| A10 Server-Side Request Forgery | Bug 2 | `SsrfFilter` with address checks, and no task role; PT-7 |

## What the mapping shows

- **Every OWASP category has at least one control, and nine of ten were
  tested with a bug or a finding.** A09 has no bug: a missing
  alarm breaks no build, so it was tested only by forcing an alarm.
- **Access control (A01) and injection (A03) are caught by tests, not
  scanners.** These are the app's highest risks, and they depend on a test
  existing for each rule.
- **A08 is the weakest category.** Its one bug, 13, passes every gate.
