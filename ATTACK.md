# Draft readable by other users (IDOR)

CWE-639 (insecure direct object reference - IDOR) · OWASP A01:2021

**Where:** `PostsController#show` in `app/controllers/posts_controller.rb`, which shows a post at `GET /posts/:id`.

**Safe version:** `authorize! :read, resource_name, ...` checks a draft as `:draft`, which only its author may read.

**Bug:** the check uses `:post` for every post, so a draft is checked like a published post, and anyone, even without logging in, can read someone else's draft by trying ids.

**Caught by:**
- Brakeman: nothing.
- The test "a draft is visible to its author but not to another user" fails.
