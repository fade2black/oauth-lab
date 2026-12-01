# HTTPS no longer enforced

CWE-319 (cleartext transmission of sensitive information) · OWASP A02:2021

**Where:** `config/environments/production.rb`, line 28.

**Safe version:** `config.force_ssl = true`, which redirects HTTP to HTTPS, sends the HSTS header, and marks the session cookie `Secure`.

**Bug:** `config.force_ssl = false` turns all three off. The browser no longer remembers to use HTTPS only, and it sends the session cookie over plain HTTP too, where anyone on the same network (public Wi-Fi) can read it and take over the session.

**How to see it by hand:** `grep -n force_ssl config/environments/production.rb` shows `false`.

**Caught by:**
- `p/ruby`: `force-ssl-false` at `production.rb:28`. The gate fails at "Scan the code with Semgrep".
- Brakeman: nothing (checked on a copy of `baseline`, 2026-12-01).
- The tests: nothing, because they run with the test configuration, not the production one.
- betterleaks and Trivy: nothing (they do not read Rails configuration).
