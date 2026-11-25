# Login CSRF through an unbound `state`

CWE-352 · OWASP A01:2021

**Where:** `SessionsController#create` and `#callback` in `app/controllers/sessions_controller.rb` (`POST /login` and `GET /auth/callback`).

**Safe version:** `state`, `nonce`, and `code_verifier` are kept in this browser's session, so a callback works only in the browser that started the login.

**Bug:** they are kept in the shared cache, keyed by `state`, and the callback looks them up by the `state` in the URL. The state check still runs but always passes. An attacker starts a login, stops before the callback, and sends that callback link to a victim, who is then logged in as the attacker.

**Caught by:**
- Brakeman: nothing.
- The test "CSRF: a callback with a state from another browser is rejected" fails. Two more fail as side effects (the session ID no longer changes at login, and an expired login shows a different message).
