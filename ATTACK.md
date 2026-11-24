# SSRF in post import

Branch: `vuln/ssrf-import` · CWE-918 · OWASP A10:2021

**Where:** `PostImporter.fetch` in `app/services/post_importer.rb`, reached by the "import from URL" field on the new-post form (any author).

**Safe version (`baseline-clean`):** the fetch goes through `SsrfFilter.get`, which blocks internal addresses, re-checks every redirect, and allows only `https`.

**Bug:** the guard is swapped for a plain `Net::HTTP.get_response`, so the server fetches any URL, including internal ones.

**Caught by:**
- Brakeman: nothing (it has no SSRF check for this).
- The importer tests: 4 of 18 fail (internal addresses, plain `http`, other schemes).
