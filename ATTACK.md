# Secret compared with `==` (timing attack)

CWE-208 · OWASP A02:2021

**Where:** `ApiClient.authenticate` in `app/models/api_client.rb`, which checks the client secret at `POST /oauth/token`.

**Safe version:** `ActiveSupport::SecurityUtils.secure_compare`, which takes the same time whatever the input.

**Bug:** a plain `==`, which stops at the first differing character, so the response time leaks how much of the value matched. Here it compares SHA-256 hashes over the network, so it is hard to exploit, but it is still the classic mistake.

**Caught by:** nothing. Brakeman gives no warning, and all tests pass, because `==` returns the same true or false; only the timing differs.
