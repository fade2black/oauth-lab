# Stored XSS through Markdown

Branch: `vuln/stored-xss-markdown` · CWE-79 · OWASP A03:2021

**Where:** `markdown` in `app/helpers/application_helper.rb`, which renders every post and comment body.

**Safe version (`baseline-clean`):** redcarpet escapes raw HTML (`escape_html`, `safe_links_only`), then `Sanitize.fragment` keeps only allowlisted tags, then `.html_safe`.

**Bug:** both layers are off, and the raw rendered HTML is still marked `.html_safe`, so HTML in a post or comment runs in every reader's browser.

**Caught by:**
- Brakeman: nothing.
- The Markdown tests: 6 of 7 fail.
- In the browser, the Content Security Policy may still block inline scripts.
