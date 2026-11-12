# Vulnerability: Login CSRF via unbound `state`

Branch: `vuln/login-csrf-unbound-state`
Reference: RFC 9700 §4.7 (Cross-Site Request Forgery)

## Parties
- **Victim** — a normal user of our app.
- **Attacker** — has a valid account in the same tenant.
- **Client** — our Rails app (`oauth-lab`).
- **Entra** — the authorization server.

## Setup (where in the flow)
Step 7 of the flow: the browser arrives at the Client's `/auth/callback`
carrying `code` and `state`. The Client must decide whether *this* browser
is the one that started *this* login.

## The right way (what `main` does)
At `/login` the Client stores `state` **in the browser's own server-side
session**. At the callback it compares the `state` in the URL against the
`state` in the session of the browser making the request. A callback whose
`state` does not belong to the requesting browser's session is rejected
(`401 Invalid state`).

## The wrong way (what this branch does)
The Client stores the login data in a **shared cache keyed by `state`** and,
at the callback, only checks that the `state` **exists in the cache** — it
never checks that it belongs to the requesting browser's session.

Two stores `Rails.cache` and `session` have different scope:

- **`session[:oauth]`** lives **inside one browser's session**. It's reachable only by the browser holding that session's cookie. The Attacker's browser and the Victim's browser have separate sessions, so the Victim's browser can never read what the Attacker's browser stored. The data is *implicitly bound to one browser*.

- **`Rails.cache["oauth:#{state}"]`** is a **single server-wide store**, shared by every request from every browser. Anything written there can be read by any request that knows the key. The key here is `state`, which travels in the URL, so the Attacker's cache entry is readable the moment *any* browser presents that `state`, including the Victim's.

So the vulnerability is exactly this move: taking the login data out of a **per-browser** container (session) and putting it in a **global** container (cache) keyed by a value that travels in the open. The session gave us browser-binding for free; the cache throws it away.

## The attack
1. The Attacker starts a login in the Attacker's own browser and signs in at
   Entra with the **Attacker's** account.
2. The Attacker halts the flow before the callback is consumed and captures the
   fresh, unused `code` + `state` (here: via DevTools request blocking).
3. The Attacker lures the **Victim** into opening a trap page
   (`attacker-site/trap.html`) whose link points at
   `http://localhost:3000/auth/callback?code=<attacker>&state=<attacker>`.
4. The Victim's browser makes a top-level GET to the callback. Its
   `SameSite=Lax` session cookie is sent.
5. The Client finds the `state` in the shared cache, exchanges the code, and
   logs the **Victim's browser in as the Attacker**.

## What the Attacker gains
The Victim is now operating inside the **Attacker's** account without noticing.
Anything the Victim writes (notes, data, later a saved payment method) lands in
the Attacker's account, visible to the Attacker. With account-linking features
this escalates to full takeover of the Victim's own account.

## The fix
Bind `state` to the requesting browser's session and compare them at the
callback (constant-time). See `main`:
`ActiveSupport::SecurityUtils.secure_compare(params[:state], session_oauth["state"])`.
