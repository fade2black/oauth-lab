# JWT accepted without verification (`alg:none`)

CWE-347 · OWASP A02:2021

**Where:** `ApiToken::Verifier.verify` in `app/services/api_token/verifier.rb`, which checks the token on every `/api/*` request.

**Safe version:** `JWT.decode(token, key, true, algorithms: ["RS256"], ...)` verifies the signature with a fixed algorithm, plus the issuer, audience, and expiry.

**Bug:** the third argument is `false`, so nothing is verified. A token with `alg: none` and no signature, or an expired one, is accepted for any client.

**Caught by:**
- Brakeman: nothing.
- The token tests: 5 fail (`alg:none`, RS256-to-HS256 confusion, expired, wrong audience).
