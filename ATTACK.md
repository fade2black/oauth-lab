# SQL injection in search

CWE-89 · OWASP A03:2021

**Where:** `Post.search` in `app/models/post.rb`, reached by `GET /search?q=...` without login.

**Safe version:** the text is a bound parameter, so it can't change the SQL.

**Bug:** the text is pasted straight into the SQL command, so what the user types becomes part of the command.

**Attack:** searching for `x%') OR status='draft' OR ('1'='1` returns every user's drafts, without login.

**Caught by:**
- Brakeman: "Possible SQL injection", Weak confidence (it doesn't trace `text` back to `params[:q]`). The gate fails because of `--exit-on-warn`.
- The search tests: 3 of 9 fail (2 failures, 1 error).
