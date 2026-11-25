# Vulnerable gem: redcarpet 3.5.0

CWE-1395 (dependency on a vulnerable component) · OWASP A06:2021

**Where:** `Gemfile` and `Gemfile.lock`. redcarpet renders every post and comment body.

**Safe version:** `gem "redcarpet", "~> 3.6"`, which locks a patched release.

**Bug:** `gem "redcarpet", "3.5.0"`, which has CVE-2020-26298 (injection/XSS, fixed in 3.5.1).

**Caught by:**
- `bundler-audit`: CVE-2020-26298, Medium. The gate fails.
- Brakeman and the tests: nothing (the code is unchanged).
