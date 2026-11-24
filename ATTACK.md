# SQL injection in search

Branch: `vuln/sqli-search` · CWE-89 · OWASP A03:2021

**Where:** `Post.search` in `app/models/post.rb`, reached by `GET /search?q=...` without login.

**Safe version (`baseline-clean`):** the text is a bound parameter, so it can't change the SQL.

**Bug:** the text is pasted straight into the SQL command, so what the user types becomes part of the command.

**Caught by:**
- Brakeman: "Possible SQL injection", Weak confidence (it doesn't trace `text` back to `params[:q]`). The gate fails because of `--exit-on-warn`.
- The search tests: 6 of 9 fail.
