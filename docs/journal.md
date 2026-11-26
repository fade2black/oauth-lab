# Engineering Journal

Maintained continuously. One entry per meaningful decision, finding, or milestone.

## Entry #1 - 16 Nov, 2026 - Project framing & application selection

**Assignment.** AppSec course project: design and implement a *practical
Application Security program* around a real, publicly-accessible web application
- not merely run scanners. Management concerns to address: secrets committed to
repos, vulnerable dependencies, issues found late, inconsistent deployment, no
security standards, no findings-handling process.

**Application chosen: build my own (Rails 8 blog/CMS, "oauth-lab").**
The assignment permits building a small application of your own. I am extending
an app I already built for OAuth/OIDC study (Entra ID login with authorization
code + PKCE). Rationale for suitability:
- It exercises every surface the brief asks for: authentication (OIDC), APIs
  (client-credentials token endpoint + JSON API), user input (posts, comments,
  search, image URL), database access (PostgreSQL via Active Record), third-party
  dependencies, Docker deployment, and administrative functionality.
- I control the code, so I can tag a known-good baseline and then introduce
  realistic, *intentional* vulnerabilities to prove the program detects them.
- The domain (multi-user content with roles) produces authentic AppSec risk:
  broken access control, SSRF, JWT/auth flaws, injection, secret exposure.

**Three-phase plan.**
1. Secure baseline (branch `baseline`, tagged `baseline-clean` when green):
   build the app applying security best practices throughout.
2. Vulnerable fork: deliberately seed realistic bugs (insecure secret compare,
   broken JWT verification, broken auth flows, SSRF, injection, framework
   footguns).
3. The AppSec program: secret scanning, dependency scanning, SAST (and later
   DAST), secure-SDLC standards, a vulnerability-management process, developer
   enablement, and a hardened public deployment. The program's value is proven
   by CI failing the build when a seeded bug is introduced.

**Why secure-first.** A believable program is measured by whether it catches
regressions. A tagged clean baseline gives a diff target and lets the CI gates
demonstrate they fail on an introduced vulnerability.

**Deliverable mapping (course phases -> artifacts).**
- Phase I Application Discovery -> docs/application-overview.md
- Phase II Threat Modeling & Requirements -> docs/threat-model.md,
  docs/security-requirements.md
- Later phases -> automation (CI), governance, deployment/hardening docs.

## Entry #2 - 17 Nov, 2026 - Datastore migration: SQLite to PostgreSQL

**Decision.** Confirmed the build-full-baseline-first plan in `docs/plan.md`
and started Stage A. Step 1 is migrating the datastore from SQLite to
PostgreSQL, since the locked design decisions in `CLAUDE.md` section 6 call
for PostgreSQL and local docker compose.

**What changed.**
- `Gemfile` / `Gemfile.lock`: dropped `sqlite3`, added `pg` (~> 1.5).
- `config/database.yml`: adapter changed to `postgresql`; host, port,
  username, and password read from `DATABASE_HOST`, `DATABASE_PORT`,
  `DATABASE_USERNAME`, and `DATABASE_PASSWORD` environment variables, with
  development-only defaults (`oauth_lab` / `oauth_lab_dev_password`) so a
  fresh checkout runs without extra setup; production has no password
  default, so a missing environment variable fails loudly instead of
  connecting with a guessable one.
- `docker-compose.yml` (new, at repo root): a single `postgres:16` service
  for local development, matching the `config/database.yml` defaults.
- `db/schema.rb` regenerated against Postgres (now declares the
  `pg_catalog.plpgsql` extension instead of SQLite pragmas).
- Local `storage/development.sqlite3` and `storage/test.sqlite3` are stale
  and were left in place (they are gitignored, so this is not a committed
  change); they can be deleted locally whenever convenient.

**Verification.** `bin/rails db:create db:migrate` against the docker
compose Postgres container, then `bin/rails test`: full suite green (login,
CSRF, replay, PKCE, session fixation, ID token, headers).

## Entry #3 - 17 Nov, 2026 - `User` model backed by the database

**Decision.** Stage A step 2: stop holding identity only in the session and
back it with a `User` record keyed by `oid` + `tid`, per `CLAUDE.md` section 6
("Users are identified by `oid` + `tid`, never by email").

**What changed.**
- Migration adds `users` (`oid`, `tid`, `role`, `name`, `email`), with a
  unique index on `[oid, tid]`.
- `app/models/user.rb`: fixed `ROLES` list (`reader`, `author`, `editor`,
  `moderator`, `admin`), presence/uniqueness/inclusion validations.
- `SessionsController#callback`: finds or creates the `User` by `oid` + `tid`
  on every successful login, defaulting role to `reader` on first login and
  refreshing `name`/`email` (but never `role`) on subsequent logins, so a
  manual role promotion survives a re-login.
- `ApplicationController#current_user`: now looks up the `User` row by
  `session[:user_id]` instead of reading claims out of the session directly.

**Verification.** `test/models/user_test.rb` and
`test/integration/user_provisioning_test.rb` added; full suite green.

## Entry #4 - 18 Nov, 2026 - `Post` model: create, edit, delete, publish

**Decision.** Stage A step 3. Chose one `Post` model with a `status` column
(`draft`/`published`) over two separate `Post`/`Draft` models, per `CLAUDE.md`
section 6, which frames drafts as a `scope` of ownership (private to the
author), not a separate resource — and because a single table is simpler to
query and to later gate with the authorization layer (step 5).

**What changed.**
- Migration adds `posts` (`title`, `body`, `status` default `"draft"`,
  `author_id` referencing `users`).
- `app/models/post.rb`: `belongs_to :author, class_name: "User"` (named
  `author` rather than `user` so the later `editor` role, which can edit any
  *published* post, reads naturally as `post.author`); presence validation on
  `title`/`body`; inclusion validation on `status`; `published`/`draft`
  scopes.
- `app/controllers/posts_controller.rb`: `index`/`show` open to everyone
  (anonymous reads published posts, per the permission matrix); `new`,
  `create`, `edit`, `update`, `destroy`, and a separate `publish` action all
  require login. Ownership is currently enforced by a direct
  `current_user == post.author` check in a `before_action` — a placeholder,
  not yet the formal `<role, action, resource, scope>` authorization layer
  that step 5 will build. `publish` is kept as its own PATCH action (rather
  than folded into `update`) so the title/body edit form can never also
  flip status.
- Routes: `resources :posts` plus a `publish` member route. Minimal views
  added under `app/views/posts/` (index, show, new, edit, shared form
  partial); nav link added to the layout.

**Verification.** `test/models/post_test.rb` and
`test/integration/posts_test.rb` added, covering validations, status
defaults/scopes, draft invisibility to non-authors (including anonymous
visitors), the three IDOR checks (edit/delete/publish another user's post),
and mass-assignment protection on `status` and `author_id`. Full suite: 40
runs, 145 assertions, 0 failures.

## Entry #5 - 18 Nov, 2026 - `Comment` model: create, edit, delete, moderator delete-any

**Decision.** Stage A step 4. Unlike `Post`, the role checks are enforced
now rather than deferred to step 5, because the plan calls out moderator
delete-any by name for this step, and the permission matrix in
`docs/security-requirements.md` is unambiguous: `reader` creates/edits/
deletes their own comment, `moderator` deletes any comment, nothing else.
So `CommentsController` checks `current_user.role` directly on `create`,
`edit`/`update`, and `destroy`, rather than only checking ownership the way
`PostsController` currently does.

**Naming fix.** The owning association on `Comment` is `belongs_to :user`,
not `:author` — `author` is also the name of one of the six RBAC roles, and
a comment's owner is normally a `reader`-role user, not an `author`-role
one. Reusing `author` here (as was first drafted) would have read as if
commenters hold the `author` role, contradicting the matrix. `Post#author`
keeps its name, since there the role and the association line up. This also
simplified the schema: `user_id` is Rails' own convention, so (unlike
`posts.author_id`) no `class_name:`/`foreign_key:` overrides were needed on
either side of the association.

**What changed.**
- Migration adds `comments` (`body`, `post_id` references `posts`, `user_id`
  references `users`).
- `app/models/comment.rb`: `belongs_to :post`, `belongs_to :user`, presence
  validation on `body`. `Post` gets `has_many :comments, dependent: :destroy`
  (needed: `PostsController#destroy` really deletes posts, and
  `comments.post_id` is `NOT NULL` + foreign-key constrained, so without the
  cascade, deleting a post with comments would raise
  `ActiveRecord::InvalidForeignKey`). `User` gets a plain `has_many :comments`
  with no `dependent:` option, matching its existing `has_many :posts` —
  nothing in the app ever destroys a `User` record (the matrix only grants
  `admin` `read`/`write` on users, no `delete`).
- `app/controllers/comments_controller.rb`: `create` is nested under a post
  (`POST /posts/:post_id/comments`); `edit`/`update`/`destroy` are flat
  (`/comments/:id`). Three `before_action` role checks:
  `require_reader` (create), `require_own_comment` (`role == "reader"` and
  ownership, for edit/update), `require_own_comment_or_moderator` (that, or
  `role == "moderator"`, for destroy). A failed `create` redirects back to
  the post with a flash `alert` rather than re-rendering a form, since a
  comment has no page of its own to re-render — this needed a small flash
  block added to the layout.
- Routes, `posts/show.html.erb` (comment list + form), and
  `comments/edit.html.erb` added.

**Verification.** `test/models/comment_test.rb` and
`test/integration/comments_test.rb` added, covering presence validations,
the role gate on `create` (a `reader` can comment, an `author` cannot), the
IDOR checks on edit and delete, and the moderator delete-any case. Full
suite: 48 runs, 171 assertions, 0 failures.

## Entry #6 - 18 Nov, 2026 - Default-deny authorization layer (AUTHZ-1 to AUTHZ-6)

**Decision.** Stage A step 5. Until now, `PostsController` and
`CommentsController` each enforced permissions with their own ad-hoc,
parallel checks (`require_author`, `require_reader`, `require_own_comment`,
...) — workable for a placeholder, but exactly the kind of duplicated,
hand-rolled logic AUTHZ-1 (default deny, enforced server-side at every
entry point) is meant to replace with one source of truth. Built a single
`Authorization` class encoding the permission matrix from
`docs/security-requirements.md` as a static grants table, and a shared
`authorize!` helper in `ApplicationController` that every controller calls
instead of writing its own check.

**Two deliberate deviations from the matrix's literal text**, both
sign-posted to the user and confirmed before writing code:
1. The matrix's prose baseline ("anyone, including anonymous visitors, can
   read published posts") isn't a table row, so it's encoded as an explicit
   grant (`role: :any, read, post, any`).
2. `{ role: :author, read, draft, own }` is **not** a row in the matrix —
   added because AUTHZ-3 requires an author to be able to read their own
   draft, and the matrix only lists `create`/`write`/`delete`/`publish` for
   own-draft, never `read`, which would make editing an unreadable draft
   impossible. Treated as an omission, not a real restriction.

**What changed.**
- `app/services/authorization.rb` (new): `Authorization::GRANTS`, one entry
  per matrix row (plus the two additions above), and
  `Authorization.allowed?(role:, action:, resource:, owner:)`. `create`
  actions use `scope: :any` regardless of the matrix's `own`/`-` notation,
  since there's no existing record to own yet — the controller sets the
  owner to `current_user` by construction.
- `app/controllers/application_controller.rb`: `authorize!(action, resource,
  owner:)` looks up `current_user&.role&.to_sym || :anonymous`, checks it
  against `Authorization`, and **renders `403` on denial** — not a redirect,
  per AUTHZ-6, and writes the denial to the application log through
  `log_authorization_failure` (`Rails.logger.warn`).
- `app/controllers/posts_controller.rb` and `app/controllers/comments_controller.rb`
  rewired to call `authorize!` instead of their bespoke checks. For
  `Post`, the resource name passed is `:draft` or `:post` depending on the
  record's `status`, so the matrix's two distinct resources map onto the
  one `Post` model's `status` column. This rewiring **fixed two real gaps**
  that had been deferred since steps 3 and 4: creating a post now actually
  requires the `author` role (previously any logged-in user could create
  one), and `editor` can now write — never publish or delete — any
  published post (AUTHZ-3/AUTHZ-4), which `require_author` had blocked
  outright. `CommentsController`'s rewiring changed no decisions, only the
  denial response (403 instead of a redirect).

**Verification.** Every existing test asserting a redirect on denial now
asserts `403`. New tests: `editor` writing any published post but never a
draft and never publishing/deleting it (AUTHZ-3, AUTHZ-4); `admin` having
no content rights over posts or comments (AUTHZ-5); a non-`author` denied
at `create`. `test/services/authorization_test.rb` (new) unit-tests
`Authorization` directly, independent of any controller, covering every
grant row plus several default-deny combinations. Full suite: 65 runs, 224
assertions, 0 failures. Also ran `bin/rubocop -A` across the whole repo,
fixing several small pre-existing style offenses left over from steps 1-4
(missing final newlines, array-bracket spacing, trailing whitespace); `bin/
rubocop` is now clean on all 48 files.

## Entry #7 - 18 Nov, 2026 - Local environment: `pg`/libpq segfault on Kerberos GSS negotiation

**Finding, not an app bug.** Once the suite crossed 65 tests, Rails' test
runner crosses its parallelization threshold (default 50) and started
forking 10 worker processes; `bin/rails test` then crashed intermittently
with `SIGSEGV` on this machine, 3-5 times in quick succession. The crash
reports (`~/Library/Logs/DiagnosticReports/ruby-*.ips`) showed the
crashing thread every time inside `PQconnectStart` ->
`pg_GSS_have_cred_cache` -> `gss_acquire_cred` -> macOS's Kerberos/AppSSO
credential-cache lookup (`heimdalodpac`, `AppSSOConfigPlugin_macOS`). Each
forked worker opens its own fresh PostgreSQL connection, and `libpq`
attempts GSSAPI encryption negotiation by default on every new connection
- on this machine, that Kerberos lookup itself segfaults. Nothing in the
Rails app, the authorization layer just added in Entry #6, or the test
code was at fault; this is a known class of libpq-on-macOS issue with
the system's Kerberos/single-sign-on stack, and it would not show up on a
machine without that AppSSO configuration (or in CI).

**Fix.** Added `gssencmode: disable` to the shared `default:` block in
`config/database.yml`. This is a standard `libpq` connection parameter
(Rails forwards unrecognized `database.yml` keys straight to `PG.connect`)
that skips GSS/Kerberos negotiation entirely, distinct from `sslmode`
(TLS), which is untouched. We don't use Kerberos auth for local Postgres
(plain docker-compose Postgres per `CLAUDE.md` section 6), so there's no
functional loss.

**Verification.** `bin/rails test` run three times back-to-back after the
change: 65 runs, 224 assertions, 0 failures, 0 crashes each time.

## Entry #8 - 18 Nov, 2026 - Machine auth: `ApiClient`, `/oauth/token`, RS256 tokens (AUTHN-8 to AUTHN-11)

**Scope decision.** Stage A step 6's wording only ever covered the
machine-auth plumbing (the client model, the token endpoint, issuance,
verification) - it never called for a full JSON CMS API. The user's call:
expose only read access (`GET /api/posts`, `GET /api/posts/:id`), since the
project's focus is the AppSec program around the app, not building out a
professional CMS API surface. This also gave the JWT verifier something
real to exercise end-to-end over HTTP, rather than leaving it tested only
in isolation.

**Kept strictly separate from Entra**, per the user's explicit concern:
different keypair (ours, generated by the user and stored under `jwt:` in
Rails credentials - never passed through the assistant), different
issuer/audience strings, different code namespace (`ApiToken::`, not
`Entra::`), and `ApiToken::Verifier` never calls `Entra::Discovery` or any
Entra JWKS endpoint. The only thing shared is the `jwt` gem's
`JWT.encode`/`JWT.decode` API - two unrelated trust boundaries.

**What changed.**
- `db/migrate/20261118020000_create_api_clients.rb`, `app/models/api_client.rb`:
  `client_id` (unique), `secret_digest` (SHA-256), `role` (validated against
  `User::ROLES` directly rather than a second, parallel list), `active`,
  `secret_expires_at`. `ApiClient.issue!(role:)` generates a random id and
  secret, stores only the secret's hash, and returns the plaintext secret
  once - the admin-provisioning half of the flow (no admin UI yet; that's
  step 8). `ApiClient.authenticate(client_id:, client_secret:)` is a
  constant-time check (`ActiveSupport::SecurityUtils.secure_compare`) that
  also rejects an inactive or expired client (SEC-3, SEC-6).
- `app/services/api_token.rb` (shared `ISSUER`/`AUDIENCE`/`LIFETIME`
  constants and a memoized `ApiToken.signing_key`), `api_token/issuer.rb`
  (`ApiToken::Issuer.issue(client_id:)`, a 15-minute RS256 JWT with
  `iss`/`aud`/`sub`/`iat`/`exp`/`jti`), `api_token/verifier.rb`
  (`ApiToken::Verifier.verify(token)`, fixed `algorithms: ["RS256"]`
  allowlist plus signature/`exp`/`iss`/`aud` checks, raising
  `ApiToken::Verifier::Invalid` on any failure) - same structure and
  `rescue JWT::DecodeError` pattern as the existing `Entra::IdToken`, but a
  fully independent key and claim set (AUTHN-9, AUTHN-10).
- `app/controllers/oauth_tokens_controller.rb` (`POST /oauth/token`):
  authenticates the client, issues a token, rate-limited via Rails 8's
  built-in `rate_limit` at <=10/min keyed by client id *and* source IP
  (AUTHN-11). `app/controllers/api/base_controller.rb` (Bearer-JWT
  authentication, plus `authorize_api!` which calls the *same*
  `Authorization::GRANTS` table built in step 5) and
  `app/controllers/api/posts_controller.rb` (`index`/`show`, read-only).
  Both machine-facing controllers inherit `ActionController::API`, not
  `ApplicationController` - confirmed by inspecting `ActionController::API`
  directly that it has `rate_limit` available but no CSRF-protection
  callback to work around, unlike `ActionController::Base` (whose default
  CSRF protection, from `config.load_defaults 8.1`, would otherwise reject
  every machine request for lacking a session-based authenticity token).
  Because `authorize_api!` always passes `owner: false` (a machine client
  never owns a post), a draft is unreachable via the API under any client
  role - not a special case, just a direct consequence of reusing step 5's
  grants table as-is.
- Caught and fixed two review misses before they shipped: a missing comma
  in `ApiClient.issue!` (`role:` hash-value-omission shorthand needs a
  trailing comma like any other argument - `ruby -c` confirmed the exact
  syntax error) and the controllers not actually being written as `OauthTokensController < ActionController::API` / `Api::PostsController`
  existing at all, on a first pass that only *described* the fix without
  applying it.

**Verification.** Four new test files (model, service, and two integration
suites) cover: constant-time auth, inactive/expired client rejection,
issuance/verification round-trip, the `alg:none` and RS256-to-HS256
confusion attacks, expired-token rejection, wrong-audience rejection, the
token endpoint's rate limit, and that a draft stays unreachable via the API
even with a valid token of any role. Full suite: 88 runs, 276 assertions, 0
failures - re-run three times back-to-back with no crashes, since this
step adds more DB connections under the parallel-fork path Entry #7 fixed.
`bin/rubocop`: clean on all 60 files (fixed a few more missing-newline/
array-bracket offenses introduced this step). `bin/brakeman`: 0 security
warnings across 9 controllers, 5 models, 9 templates.

## Entry #9 - 18 Nov, 2026 - Admin pages, and users with several roles

**Decision: one or more roles per user.** Building the admin pages showed a
practical problem with one role per user: an admin who should also moderate
comments had no way to do it. Two fixes were possible: give the `admin` role
moderation rights, or let a user hold several roles. We chose several roles.
The `admin` role stays administration-only (AUTHZ-5 is unchanged in
substance), and an admin who should moderate is given `moderator` as well.
Permissions are the union of the user's roles' grants. Combining roles never
creates a permission that none of the roles holds, which the unit tests
check. API clients keep exactly one role, since machine clients don't need
more.

**What changed.**
- `users.role` (string) became `users.roles` (PostgreSQL string array,
  default `["reader"]`). The migration copies each existing role into a
  one-item list and is reversible; rolling it back and applying it again was
  checked against real data.
- `Authorization.allowed_any?(roles:, ...)` asks the unchanged per-role
  `allowed?` once per role. `ApplicationController#can?` wraps it and is
  shared by `authorize!` and the views, so a button is only shown to
  someone the controller would let through. The views had been checking
  role strings directly (`role == "reader"`); they now use `can?`.
- `users.active`: an admin can disable an account. A disabled user is
  refused at login, and `current_user` only loads active users, so an
  existing session ends on the next request without any session cleanup.
- `Admin::UsersController` lists users and edits roles (check boxes) and
  status; an admin can't change their own roles or status, so the last admin
  can't lock everyone out. `Admin::ApiClientsController` lists, creates,
  rotates (`ApiClient#rotate_secret!`), and revokes (`ApiClient#revoke!`,
  a soft delete) clients. A new or rotated secret is rendered once in the
  response, never put in the flash, session, or URL, and sent with
  `Cache-Control: no-store`.
- Added `admin | read | client | any` to the matrix: the matrix let an admin
  create, rotate, and revoke clients but not list them, so under default-deny
  the client list was unreachable.
- A denial now renders a readable 403 page ("You don't have permission to do
  that.", plus the user's roles) instead of an empty body, which browsers
  showed as their own generic error. The status is still 403 (AUTHZ-6).
- Admin pages use a separate dark theme (`admin.css`) with system fonts only,
  so the Content Security Policy stays at `'self'` for styles and fonts.

**Found while testing by hand.** Logged in as an admin, "New post" returned
an empty 403. That was correct under AUTHZ-5 (admins have no authorship),
but the app offered a link the user couldn't use and gave no explanation;
both are fixed above.

**Verification.** New tests cover multi-role unions, admin user and client
management, the self-protection guard, a moderator trying to grant
themselves admin (403), disabled-user lockout, and a revoked client's
existing token being rejected. Full suite: 110 runs, 367 assertions, 0
failures. `bin/rubocop` clean on 67 files; `bin/brakeman` 0 warnings.

**Follow-up decision: new users are readers and authors.** With `reader`
as the only default, a new user could comment but not post, and an admin
had to grant `author` to every writer by hand. The user decided that every
logged-in user should be able to write and publish their own posts, so a
first login now creates the user with `["reader", "author"]` (in
`SessionsController` and as the column default). The permission matrix is
unchanged, and an admin can still remove `author` from an account. Existing
accounts are not changed by the migration. Full suite: 111 runs, 368
assertions, 0 failures.

## Entry #10 - 18 Nov, 2026 - Restyle, and the first finding at the baseline gate

**Restyle.** The light theme and the separate navy admin theme were replaced
with a dark dashboard theme adapted from an earlier project of ours
(`variables.css`, `content.css`, `form.css`, `login.css`). The original used
Google Fonts and the Font Awesome icon font from a content delivery network;
both were dropped, because the Content Security Policy allows styles and
fonts only from our own origin (`'self'`). Fonts now use the system font
stack, and the flash-message icons are plain Unicode characters. Admin pages
keep a visual difference through an amber accent instead of a separate theme.
No Ruby code changed.

**Finding: vulnerable Puma at the baseline gate.** Before tagging
`baseline-clean` (then plan step 8, now step 11), the gate ran the tests, RuboCop, Brakeman,
and `bundler-audit`. The first three were clean, but `bundler-audit` reported
seven advisories against Puma 8.0.2, the web server that runs the app:

| Advisory | What it allows |
|---|---|
| GHSA-x646-wp7c-h9mg | A client that stops reading a TLS or file response holds a worker thread indefinitely. |
| GHSA-xw3h-pgr9-3vg7 | The reactor blocks on `100 Continue` writes to a client that stops reading, which stalls other connections. |
| GHSA-m5xw-3hrw-qcmf | A slow client can keep other connections open past their timeout. |
| GHSA-jm4r-w4xx-qxw7 | A graceful shutdown waits indefinitely on request bodies that arrive very slowly. |
| GHSA-rf6g-xhmp-gm7v | When file descriptors run out, the accept loop retries without pausing and floods the log. |
| GHSA-r885-m39c-939g | A `ssl_cipher_filter` value containing `+` is decoded to a wider cipher list than intended. |
| GHSA-86xc-wrr9-xmmq | `pumactl` does not verify the TLS identity of a control server. |

(GHSA is a GitHub Security Advisory identifier.) Most are denial-of-service
issues, which matter for a public internet-facing app. The advisory database
did not rate their severity.

**Decision.** A baseline tagged "clean" must not ship a dependency with known
advisories, so the tag waits for the fix. All seven are fixed from Puma
8.0.3 onward. Puma was upgraded to 8.1.2 (the newest release, and no other
gem changed in `Gemfile.lock`); `bundler-audit` then reported no
vulnerabilities and the full suite stayed green.

**Lesson.** The dependency scan caught a problem that tests, style checks,
and static analysis could not, because the vulnerable code is in a gem, not in
our code. This is the case the CI dependency-scanning job (planned for Stage
B and Phase 5) exists for: the gem was safe when added and became vulnerable
later, when the advisories were published.

## Entry #11 - 18 Nov, 2026 - Review of the app against the requirements and threat model

Before tagging the baseline, the code was read side by side with
`docs/security-requirements.md` and `docs/threat-model.md`. The core controls
matched: the permission matrix, the OpenID Connect login checks, the API-token
checks, hashed client secrets, CSRF protection, security headers, and log
filtering. The review found three gaps in the code, several mismatches in the
documents, and three missing features.

**Code gaps (all fixed, each with a test that failed before the fix).**

| # | Requirement | Gap | Fix |
|---|---|---|---|
| F1 | AUTHZ-3 (draft privacy) | `CommentsController#create` did not check that the commenter could read the post, so a reader who guessed a draft's id could attach a comment to another user's private draft (an IDOR, threat A2). | The action now requires `read` on the post (draft or published) before `create` on the comment. |
| F2 | AUTHN-11 (brute-force resistance) | `/oauth/token` was rate-limited on the combined key `ip:client_id`, so one IP could make 10 guesses per minute for every client id it tried, and many IPs could each make 10 against one client id. | Two independent limits: 10 per minute per source IP and 10 per minute per client id. |
| F3 | AUTHN-2 (per-login secrets expire within 10 minutes) | `state`, `nonce`, and the PKCE code verifier lived as long as the session (60 minutes). | The login records its start time; a callback after 10 minutes is refused before the code is exchanged. |

All three passed every existing test, because the tests checked the cases
the code was written for, not the requirement's full wording. Reading the
requirement next to the code found them; this is the kind of finding the
Phase 3 manual review is meant to produce.

**Document mismatches (corrected).**
- The matrix lacked `author | read | draft | own`, which the code has and
  AUTHZ-3 implies; under default-deny the matrix must list every grant.
- The matrix gave `author | create | draft` the scope `own`, while the code
  uses `any`. A new draft has no owner until it is created, so the scope is
  "not applicable" (`-`), the same as `reader | create | comment`.
- The threat model listed entry point E3 as `POST /comments` (the real route
  is `POST /posts/:id/comments`) and E5's user as "editor" (authors create
  and publish posts; editors only edit published ones). Threat A2 now also
  covers commenting on a draft.
- `CLAUDE.md` still described the app as login-only with a smoke-test model,
  and said PostgreSQL was being migrated to.
- The application overview said the public "leaves comments" (anonymous
  visitors are read-only; only logged-in readers comment), and its
  architecture diagram said Entra's ID token carries a role. Roles live only
  in our database; Entra supplies identity (`oid`, `tid`) and nothing that
  grants permissions.

**Missing features (decision: build them).** The threat model and overview
describe post search (A6, SQL injection), a server-fetched featured-image URL
(A3, SSRF), and Markdown rendered through `redcarpet` and `sanitize` (A7,
stored XSS), but none existed. Removing them from the documents was the
alternative, but the vulnerable fork needs these surfaces to seed SQL
injection, SSRF, and XSS, so they were added to the plan as Stage A steps 8
to 10, before the tag.

**Deferred to Stage B (deployment).** No `Dockerfile` yet (DEP-5, DEPLOY-3);
no production `config.hosts` allowlist (DEPLOY-6); no shared production cache
store, without which sessions and rate-limit counters would not be shared
between containers; the JWT signing key is in Rails credentials rather than
Key Vault, so rotating it needs a redeploy (SEC-2, SEC-4, SEC-6); gitleaks,
the CI dependency scan, and Dependabot do not exist yet (SEC-1, DEP-2, DEP-3).
These are now named in plan steps 13, 15, and 16.

**Left as is.** An anonymous visitor who posts a comment is redirected to
the home page rather than given 403; that is an authentication failure (not
logged in), not an authorization one. AUTHZ-1 asks for tests of every role
against every endpoint; the suite covers the important combinations but not
the full grid, which is a candidate for the Phase 3 review.

Full suite after the fixes: 115 runs, 388 assertions, 0 failures;
`bin/rubocop` and `bin/brakeman` clean.

## Entry #12 - 18 Nov, 2026 - Move from Azure and Entra ID to AWS and Cognito

**Decision.** The deployment target moved from Azure to AWS, and the human
identity provider from Microsoft Entra ID to an Amazon Cognito user pool. The
reason is practical: the user has hands-on experience with AWS
(CodePipeline, Secrets Manager) and none with Azure, and an unfamiliar cloud
would have made the deployment, hardening, and monitoring phases slow and
error-prone. The instructor agreed that AWS is acceptable. AWS services are
used wherever one fits, so the pipeline, runtime, secrets, logs, and audit
trail all come from one provider and one set of permissions (IAM).

**What stays the same.** The login flow is unchanged: OpenID Connect
authorization code flow with PKCE, `state` and `nonce` bound to the
server-side session, ID-token validation, session reset on login, and logout
at the identity provider. Every AUTHN requirement keeps its meaning. The
machine API (`/oauth/token`, our own RS256 tokens) never depended on Entra and
does not change.

**What changes in the app (plan step 8).**

| Before (Entra ID) | After (Cognito) |
|---|---|
| Users keyed by `oid` + `tid` | Users keyed by `sub` + `iss`: the pool's permanent user id and the pool itself |
| `tid` must equal our tenant | `iss` must equal our user pool, `aud` our app client, and `token_use` must be `id`, so an access token is never accepted as an ID token |
| Microsoft's `end_session_endpoint` | Cognito's `/logout` endpoint with `client_id` and `logout_uri` |
| MFA and lockout from the Entra tenant | MFA and threat protection configured on the user pool |

Existing local users carry Entra ids and won't match Cognito users, so the
local development data is reset during the switch. The `main` branch and the
`vuln/login-csrf-unbound-state` example stay on Entra; the example is redone
on Cognito in Stage C.

**The AWS stack.**

| Need | AWS service |
|---|---|
| Pipeline | CodePipeline, with CodeBuild running tests, Brakeman, `bundler-audit`, gitleaks, and the image build |
| Images | ECR (Elastic Container Registry) with image scanning |
| Runtime | ECS (Elastic Container Service) on Fargate, chosen over App Runner because it allows a non-root user, a read-only filesystem, and dropped Linux capabilities (DEPLOY-3) |
| HTTPS and domain | Application Load Balancer with an ACM certificate for `litepress.bayram.link`; the domain is already in Route 53, so certificate validation is automatic |
| Database | RDS for PostgreSQL in private subnets |
| Secrets | Secrets Manager (Cognito client secret, database password, JWT signing key) |
| Logs, alarms, alerts | CloudWatch and SNS |
| Audit of the cloud account | CloudTrail |

The source code stays on GitHub, because AWS no longer offers CodeCommit to
new customers; CodePipeline reads it through AWS CodeConnections, and
Dependabot keeps working.

**Document changes.** The requirements now name Cognito and the AWS services
(AUTHN-1, -4, -5, -6; SEC-2, -4; MON-4, -5; DEP-5; DEPLOY-1, -2, -4) and gain
two requirements for the cloud itself: MON-6 (CloudTrail records every change
to the account) and DEPLOY-8 (least-privilege IAM roles, no wildcard actions,
no database open to the internet). The threat model gains entry point E9 (the
repository and the pipeline), a delivery-pipeline trust boundary, AWS IAM
roles as a sensitive asset, and threat A10 (cloud and pipeline
misconfiguration). The SSRF threat A3 now names the ECS task metadata
endpoint, which on Fargate hands out the task's AWS credentials. The plan
gains step 8 (the login switch), and Stage C now seeds AWS-specific bugs
(secrets in `buildspec.yml`, over-broad IAM roles, an open database security
group, CloudTrail turned off) in place of GitHub Actions ones.

Until step 8 is done, the documents describe Cognito while the code still
uses Entra.

## Entry #13 - 19 Nov, 2026 - Infrastructure as code with OpenTofu

**Decision.** Every AWS resource is defined as code with OpenTofu, the
open-source fork of Terraform (Mozilla Public License, run with the `tofu`
command). The alternatives were AWS CloudFormation and HashiCorp Terraform.

| | OpenTofu | Terraform | CloudFormation |
|---|---|---|---|
| Skills transfer | The same language and workflow as Terraform, which is what most job postings ask for | The industry default | AWS only |
| Licence | Open source | Business Source License since 2023 | Part of AWS |
| State | A state file we must store safely, which OpenTofu can also encrypt itself | A state file we must store safely | AWS keeps it |
| Security scanners | Shared with Terraform | Many | `cfn_nag` (Ruby) and others |

OpenTofu was chosen for the Terraform skills it teaches, its open licence,
and its built-in state encryption. OpenTofu is actively maintained (1.13 was
released in September 2026); the laptop runs 1.13.9. CloudFormation would
have avoided state management entirely, which was the main argument against.

**Why infrastructure as code matters for the program.** Infrastructure written
as code is reviewed like application code, scanned in the pipeline, and
rebuilt the same way every time. It also means the Stage C infrastructure bugs
(a wildcard IAM role, an open security group, CloudTrail turned off) can be
planted as code changes that a scanner should catch, the same way as the
application bugs.

**Design.**
- `infra/bootstrap/` holds the S3 state bucket, the GitHub connection, the
  pipelines, and their IAM roles. The administrator applies it from the
  laptop, rarely. The pipeline cannot change it, so the pipeline can never
  widen its own permissions.
- `infra/main/` holds everything else (Cognito, network, database, ECS,
  load balancer, secrets, logging). Until the pipeline exists (plan step 16),
  it is applied from the laptop; after that, only the infrastructure pipeline
  applies it, after an infrastructure-as-code scan, a `tofu plan`, and a
  manual approval of that plan.
- The only console action is approving the GitHub connection once, because
  that OAuth handshake needs a person.

**New requirements and threats.**
- SEC-8 covers the state file. It can hold secrets in plain text, so it lives
  only in a versioned, encrypted, private, locked S3 bucket, is also encrypted
  by OpenTofu, and is readable only by the administrator and the pipeline.
  Where AWS can hold a secret itself (the RDS master password), it does.
- DEPLOY-9 makes infrastructure as code a rule: pinned versions, changes only
  through a scanned and approved plan, no console changes, and a scheduled plan
  to detect drift.
- The threat model lists the state file as a sensitive asset and extends
  threat A10 with a readable state bucket and a pipeline that could rewrite its
  own roles.

**Account access.** The user works as an IAM user with `AdministratorAccess`
and MFA, not as root, from the AWS CLI's `default` profile in region
`eu-central-1`. IAM Identity Center was considered and judged unnecessary for
a single-person account.

## Entry #14 - 19 Nov, 2026 - The app container gets no AWS permissions

**Context.** While writing the ECS task definition (`infra/main/ecs.tf`), we
decided which AWS permissions the app code needs. ECS uses two IAM roles. The
execution role is used by ECS itself to start the container: it pulls the
image, writes the logs, and reads the secrets. The task role is used by the
app code to call AWS services, such as S3.

**The risk.** Inside every ECS container, the ECS agent answers on the
internal address `169.254.170.2`. If the task has a task role, that address
hands out temporary AWS keys for the role to anything in the container that
asks. The attacker cannot reach the address from outside, but a server-side
request forgery (SSRF) bug can make our server fetch it for them. Our planned
featured-image fetcher is exactly such a feature (threat A3): an author
enters `http://169.254.170.2/v2/credentials/<id>` as the image URL, the
server fetches it, and the response carries the keys. The attacker then uses
them from their own machine with everything the role allows. Capital One was
breached in 2019 in this way, through the equivalent EC2 metadata endpoint.

**Decision.** Litepress never calls AWS from the app code, so the task has no
task role at all. The metadata address then has no keys to hand out, and an
SSRF bug cannot leak AWS credentials, even if the URL checks in the image
fetcher fail. The execution role is limited to our ECR repository, our log
group, and the app's secrets in Secrets Manager (DEPLOY-8).

**Why this matters.** This is defence in depth: the application control
(URL validation in the fetcher) and the infrastructure control (no
credentials to steal) protect against the same threat independently. It
belongs in the Deployment and Hardening Report and in the A3 mitigation.

## Entry #15 - 20 Nov, 2026 - Every production secret lives in Secrets Manager

**Context.** Until now, production received the Rails master key, which
decrypts `config/credentials.yml.enc` and with it every secret in that file
at once. An administrator had to store the key in Secrets Manager by hand
after every deploy.

**Decision.** Production now reads each secret separately from Secrets
Manager, and needs no master key:

| Secret | Who creates it |
|---|---|
| Database password | RDS generates and keeps it. |
| Cognito client secret | Cognito generates it; OpenTofu copies it into Secrets Manager, together with the pool's issuer, client id and login domain, as one JSON secret. |
| `SECRET_KEY_BASE` (Rails derives the cookie, session and CSRF keys from it) | OpenTofu generates it. |
| JWT signing key (signs the API tokens) | OpenTofu generates it. |

OpenTofu generates the last two with ephemeral resources, which exist only
during a run, and writes them with write-only arguments, which are sent to
AWS but never stored. So these values never enter the OpenTofu state, and
the infrastructure pipeline's read-only plan role, which can read the state,
cannot see them. ECS reads all four when it starts a container and passes
them in as environment variables. Rails reads `SECRET_KEY_BASE` from the
environment by itself; the app reads `JWT_PRIVATE_KEY` and the `COGNITO_*`
values from the environment first and falls back to the encrypted
credentials, which only development still uses.

**Why this matters.** Each secret now has its own IAM permission and its
own CloudTrail record of every read, and can be rotated on its own. A
leaked master key no longer exposes every production secret, and no manual
step is left after a deploy (SEC-2, SEC-5, SEC-8).

**Trade-off.** Before planning, `tofu plan` normally refreshes: it re-reads
every resource from AWS, and for a secret version that means reading the
secret value. The read-only plan role is denied that, which is the point, so
the pipeline plans with `-refresh=false`. The cost is that the pipeline does
not notice changes made by hand in the console; an administrator sees them
with a normal `tofu plan` from the laptop. Giving the plan role read access
to the secrets instead was rejected: the plan role runs whatever code is
pushed, so a malicious commit could print every secret.

## Entry #16 - 20 Nov, 2026 - Infrastructure changes did not reach the running app

**What happened.** Two pipelines write the ECS task definition (the
description of the app container): the infrastructure pipeline
(`litepress-infra`, OpenTofu) writes the settings, and the app pipeline
(`litepress`) writes the image tag. OpenTofu did not know the image tag, so
its task definition named a placeholder tag, `initial`, that never exists in
ECR. To keep OpenTofu from deploying that placeholder, the ECS service was
told to ignore OpenTofu's task definitions (`ignore_changes`). The app
pipeline's deploy step, by AWS's design, copies the task definition the
service is running and changes only the image. So no settings change from
OpenTofu ever reached the app. When the Cognito user pool was replaced, the
app kept the old pool's settings and a reference to a deleted secret, and
the app went down until the service was pointed at OpenTofu's revision by
hand.

**Fix.** The app pipeline is the source of truth for the image tag, and the
infrastructure pipeline for the settings. The app pipeline's build writes
each pushed tag to the SSM parameter `/litepress/image-tag`; OpenTofu reads
the parameter and puts the tag in its task definition. The `ignore_changes`
rule is gone, so every OpenTofu change reaches the app with the current
image. The Cognito settings additionally moved into one JSON secret with a
fixed name, so a new user pool needs no task definition change at all.

**Lesson.** When two automated processes write the same object, each field
needs exactly one owner, and the other process must read that field instead
of guessing it. A rule that silences one writer (`ignore_changes`) hides the
conflict instead of solving it, and it failed silently until a change
mattered. This belongs in the Deployment and Hardening Report as a
consistent-deployment finding.

## Entry #17 - 23 Nov, 2026 - Import from a URL replaces the featured image

**Decision.** Posts get no featured-image URL. Instead, the new-post form
gets an optional "import from URL" field: the server fetches a text or
Markdown file once and stores its text as the body of a new draft. Plan step
10 changed accordingly. Images meant download, storage, and layout work
that adds nothing to the security program.

**Why keep a URL fetch at all.** Without a feature that fetches a URL a user
supplies, server-side request forgery (SSRF) has no entry point, and the
OWASP Top 10 category A10:2021 would be "not applicable" instead of tested.
The importer keeps that surface with far less work, and it is a better
demonstration than images: the fetched response lands in the attacker's own
draft, so a seeded SSRF bug visibly leaks internal data (for example the
ECS task metadata at `169.254.170.2`), which makes the Stage C `ATTACK.md`
concrete.

**Effect on the documents.** Threat A3 is now "SSRF via import-from-URL"
with the same guard (HTTPS only, resolved address checked, no DNS rebinding,
no internal redirects, content-type, size, and time limits). The ECS task
still has no task role (Entry #14), so even an unguarded fetch cannot steal
AWS credentials. Cross-site scripting through imported Markdown is not a new
risk: imported text goes into the same body column as typed text and is
covered by the Markdown sanitizer of step 11 (threat A7).

## Entry #18 - 23 Nov, 2026 - Guarding the post import with ssrf_filter

**Decision.** The import fetch goes through the `ssrf_filter` gem (version
1.6.0, maintained, released September 2026) instead of a hand-written
address check. The gem resolves the hostname, rejects every reserved range
(loopback, private, link-local including `169.254.170.2`, IPv4-mapped IPv6
forms such as `::ffff:127.0.0.1`, and more), connects to the address it
checked so DNS rebinding fails, and checks each redirect again. Our wrapper,
`PostImporter`, adds what the gem does not do: HTTPS only, text content
types only, a 5-second limit on the whole fetch (`Timeout.timeout`), a
100 KB limit on the body (read piece by piece, stopping as soon as it is
passed), and a refusal of bodies that are not UTF-8 or
contain NUL bytes (PostgreSQL rejects those).

**Denial of service, found and fixed.** A simplified version checked the size
only after the whole download. In 5 seconds a fast server can send a few
hundred MB, the container has 512 MB of memory and three Puma threads, and
Cognito sign-up is open, so three parallel imports could have crashed the
app. The fetch now reads the body piece by piece and stops as soon as it
passes 100 KB, while `Timeout.timeout` still limits the time (no socket
timeouts or extra clock in our code). The tests confirm that an oversized
body is rejected, but they cannot show that the download stops early:
WebMock delivers a fake body in one piece, and a real local test server is
refused by the guard itself because it runs on `localhost`.

**Why not our own check.** A correct address check is longer than it looks:
the gem's list of blocked IPv6 forms alone shows how many encodings of
"localhost" exist. Writing it ourselves would add code to maintain and a
likely gap. The naive version, a check of the URL text, is exactly what the
Stage C branch `vuln/ssrf-import` will plant.

**Finding.** The network cannot stop SSRF here. The app's security group
allows outbound HTTPS to any address because the app needs Cognito and AWS
services, and security groups do not filter traffic to the link-local
metadata endpoint at all. The app-level guard is therefore the main
control, and the missing task role (Entry #14) is the backstop.

**Testing note.** Minitest 6 no longer ships `stub`, so the tests do not fake
DNS. They use IP-address URLs, which resolve without a lookup, plus
`localhost`, and WebMock answers for the remote server. Each rejection was
checked once by hand for the right reason, so that a test cannot pass
because the request failed for some other cause.

## Entry #19 - 23 Nov, 2026 - Markdown rendered through two layers

**Decision.** Post and comment bodies are rendered by one helper,
`markdown`, in two layers. `redcarpet` turns the Markdown into HTML with
`escape_html` (any HTML typed into the text is shown as text) and
`safe_links_only` (only safe link schemes become links). `Sanitize` then
keeps only an allowlist of elements and lets links use only `http`,
`https`, and `mailto`. Either layer alone would stop the common payloads;
both are kept so that a mistake or a parser bug in one is caught by the
other. The Content Security Policy (`script-src 'self'`) is a third layer.
The helper creates a new renderer on each call instead of sharing one,
because sharing a `redcarpet` renderer between Puma threads is not
documented as safe.

**The single `html_safe`.** The helper ends with `.html_safe`, which tells
Rails not to escape the result. This is the one place in the app where user
text reaches the page unescaped, and it is safe only because Sanitize runs
right before it. It is exactly the line the Stage C branch
`vuln/stored-xss-markdown` will break.

**Testing the tests.** The XSS tests were run once against an unsafe helper
(plain `redcarpet`, no escaping, no Sanitize). Six of seven failed, including
the page test, so the tests do detect a missing sanitizer; the seventh only
checks ordinary formatting. Brakeman reported no warning on the `html_safe`,
which suggests it will not catch the seeded bug either; Stage C will show
whether that is true.

## Entry #20 - 23 Nov, 2026 - Semgrep joins the plan

**Decision.** Semgrep will be added to the pipeline in Stage E (plan step
25; it was Stage D, step 22, when this entry was written), next to Brakeman, not instead of it. Brakeman knows Rails deeply but
follows fixed checks; it gave no warning on the one `html_safe` in the
Markdown helper (Entry #19). Semgrep lets us write rules for this codebase:
for example, "`html_safe` only inside `ApplicationHelper#markdown`" or "no
outbound HTTP call outside `PostImporter`", which turn our design decisions
into rules the build enforces.

**Why in Stage E and not now.** Stage C first records what the basic
pipeline (tests, RuboCop, Brakeman, `bundler-audit`) catches without
Semgrep. Running the same seeded branches again with Semgrep then shows,
with evidence, what it adds. This comparison belongs in the Tool Selection
Report.

**Tooling note.** Semgrep is built with Python and OCaml. The project's
language rule covers the code we write; Semgrep is a tool we run, with
rules written in YAML, in the same way Brakeman is a tool we run.

## Entry #21 - 23 Nov, 2026 - The baseline gate found a vulnerable Ruby

**What happened.** The baseline gate (`bin/ci`) failed at Brakeman. Rails'
generated `bin/brakeman` runs with `--ensure-latest`, so it refused to run
because Brakeman 8.1.1 had been released. After updating only that gem
(`bundle update brakeman --conservative`), the new Brakeman reported a
high-confidence warning: Ruby 3.4.10, the version the app runs, has a
critical remote-code-execution vulnerability (CVE-2026-132825), fixed in
3.4.13. The application code itself had no warnings.

**Fix.** Ruby was upgraded to 3.4.13 in all three places that pin it:
`.ruby-version` (local development), the `Dockerfile` (the production
image), and `buildspec.yml` (the image CodeBuild runs the checks in). They
must move together, or the checks would test a different Ruby than the one
in production. The full gate then passed, and the production image was
built and checked locally.

**Lessons.** First, `--ensure-latest` is unusual but useful: it fails the
build until the scanner is updated, so new checks, here a runtime
vulnerability, reach the project without anyone remembering to update
them. The cost is that an unrelated tool release can break the build;
that trade-off belongs in the Security Gate Policy. Second, `bundler-audit`
did not catch this, because it checks gems, not the Ruby interpreter;
vulnerability coverage of the runtime and the base image is a gap to
cover in Stage D (for example, ECR image scanning). Third, the Ruby version
is pinned in three files with nothing checking that they agree; a small
check for that is a candidate for the pipeline.

## Entry #22 - 23 Nov, 2026 - Manual testing found comments on drafts

**What happened.** While trying the redeployed app, the user found that the
author of a draft could comment on it. The authorization checks worked as
designed: other users could not comment on someone else's draft, because
they cannot read it (AUTHZ-3). But the requirements never said that
comments are only for published posts, and a test even asserted the
opposite ("an author can comment on their own draft").

**Fix.** AUTHZ-3 now says that comments can be created only on published
posts. `CommentsController#create` returns 422 for a draft, the post page
shows the comment form only on published posts, and the old test was
replaced by two tests: one for the refused comment, one for the hidden
form. A post cannot return to draft, so no draft can already have comments.

**Lessons.** This was a missing business rule, not a broken check, and no
scanner can find it: the code did exactly what the requirements and tests
said. Only a person using the app noticed. The test suite encoded the
mistake, which shows that tests prove the code matches the intent, not
that the intent is right. Rules like this belong in the requirements
first, and manual testing of the deployed app is part of the process.

## Entry #23 - 23 Nov, 2026 - Two layers: GitHub Actions checks, AWS deploys

**Problem.** Stage C needs every bug branch checked, but the AWS app
pipeline listens only to `baseline`, and it deploys whatever passes. A bug
that the checks miss, which Stage C expects, would go live at
`litepress.bayram.link`. Checking bug branches through AWS also requires a
running deployment, at about 1.50 USD per day.

**Decision.** Use the common two-layer flow:

1. **GitHub Actions** runs `bin/ci` on every push and pull request, on
   every branch. It only checks and never deploys.
2. **Branch protection** on `baseline` allows changes only through a pull
   request whose checks are green. Merging becomes the gate to deployment.
3. **The AWS pipeline** starts on a merge to `baseline`, runs `bin/ci`
   again on the exact merged commit, adds what only AWS can check (for
   example the ECR image scan, and later tests against the deployed app),
   and then deploys.

**Why.** Developers get feedback on every push, before review. Nothing
reaches production without passing both layers. Bug branches are checked
without deploying anything, and without AWS running. Both layers run the
same `bin/ci`, so "caught by GitHub Actions" also means "would be caught by
the AWS pipeline". This goes slightly against the "AWS wherever one fits"
choice of Entry #12, but the source and Dependabot already live on GitHub,
and checking every branch while deploying only from the main branch is a
standard industry pattern.

## Entry #24 - 26 Nov, 2026 - Trivy triage of the baseline infrastructure

**Problem.** The Trivy gate will fail on HIGH and CRITICAL findings, but the
first `trivy config .` on `baseline` (Trivy 0.76.2) reported 1 CRITICAL and
6 HIGH findings in the OpenTofu code. A gate that is red on the baseline
cannot show which seeded bug turned it red, so every finding needed a
decision before the gate is added.

**Decisions.**

| Rule | Resource | Decision | Reason |
|---|---|---|---|
| AWS-0095 | `aws_sns_topic.alerts` | Fixed | A customer-managed key (CMK) costs about 1 USD a month. The AWS-managed key `alias/aws/sns` would have silenced the finding but broken alerting, because CloudWatch alarms can publish to an encrypted topic only if the key policy allows `cloudwatch.amazonaws.com`. |
| AWS-0015 | `aws_cloudtrail.main` | Fixed | The audit trail now has its own CMK, so reading it needs `kms:Decrypt` as well as `s3:GetObject`. The key policy limits CloudTrail to this trail with `aws:SourceArn`. |
| AWS-0104 | `aws_vpc_security_group_egress_rule.app_to_https` | Accepted | The post import fetches any URL an author gives, so the destinations cannot be listed. Only port 443 is open, and the importer blocks SSRF. |
| AWS-0053 | `aws_lb.app` | Accepted | The load balancer is the site's only public entry point by design; the containers and the database are private. |
| AWS-0132 | log bucket encryption | Accepted | Load balancer access logs support only SSE-S3; the CloudTrail files in the bucket use their own CMK. |
| AWS-0132 | `aws_s3_bucket.pipeline` | Accepted | The bucket holds only source and build output, with no secrets. |
| AWS-0132 | `aws_s3_bucket.artifacts` | Accepted | The only sensitive file, the saved plan, is already encrypted by OpenTofu with the state CMK. |

**How acceptances are recorded.** Each accepted finding has an inline
`#trivy:ignore:<rule>:exp:2027-06-01` comment directly above its resource,
with the reason beside it. A rule-wide ignore in `.trivyignore` was
rejected: ignoring AWS-0132 for the whole repository would also hide a new
unencrypted bucket. A test in a scratch copy confirmed the
scope: a new bucket added to `infra/main/pipeline.tf`, next to an ignored
one, was still reported (AWS-0132 and four public-access-block rules). The
expiry date forces the acceptances to be reviewed again.

**Result.** `trivy config --severity HIGH,CRITICAL --exit-code 1 .` passes on
`baseline`. The two new keys still need a deploy to confirm that alarm
emails arrive and that CloudTrail delivers without errors.

## Entry #25 - 26 Nov, 2026 - The Trivy gate stays at HIGH and CRITICAL

**Problem.** Bug 13 (`ruby:latest` as the base image) was seen by Trivy as
DS-0001 (MEDIUM), but the gate fails only on HIGH and CRITICAL, so the check
stayed green. Failing on every level would first need the 21 MEDIUM and LOW
findings on `baseline` to be fixed or accepted.

**Decision.** The gate stays at HIGH and CRITICAL for this demo project,
because of the time left. The full scan of `baseline` at every level is kept
in `evidence/trivy-baseline-full.txt` (6 MEDIUM, 15 LOW; made from
`git archive HEAD`, so local state files are not scanned). Bug 13 is
recorded as a miss caused by the threshold.

**Why.** A threshold is a trade-off, and bug 13 shows its cost: the scanner
saw the bug, and the gate let it through. In production, every finding at
every level must be fixed or accepted with a reason, and the gate should
fail on MEDIUM too, or at least on rules such as DS-0001.

## Entry #26 - 26 Nov, 2026 - Trivy has no working IAM wildcard rule

**Finding.** Bug 14 gives the ECS execution role `actions = ["*"]` and
`resources = ["*"]`. Trivy 0.76.2 reported nothing at any severity, and the
GitHub Actions gate stayed green. The rule bundle has one IAM wildcard rule,
AWS-0057, and it is marked `deprecated: true` with no replacement. It did not
fire even with `--include-deprecated-checks`, on this code or on three small
test files (an `aws_iam_policy_document`, an inline `jsonencode` policy, and
an `aws_iam_policy`).

**Why it matters.** A scanner's rule set changes between versions, and the
vendor decides the balance between catches and false alarms. Every `"*"` is
not a bug: `ecr:GetAuthorizationToken` must use `resources = ["*"]`. Only a
seeded bug showed this gap.

**Decision.** Bug 14 is recorded as missed. A Semgrep custom rule (step 25)
will flag the dangerous combination, every action on every resource, so one
tool covers another's gap.

## Entry #27 - 26 Nov, 2026 - Trivy cannot see into an unresolved jsonencode

**Finding.** The bug 10 retest (a plain-text `SECRET_KEY_BASE` in the ECS
task definition) stayed green with Trivy in the gate. Trivy has a rule for
it, AWS-0036 (CRITICAL), and it fired on a small test task definition with
only fixed values. Adding one value that exists only after deploy,
`aws_db_instance.main.address`, made the finding disappear: Trivy cannot
build the `jsonencode` string, so it skips the whole container definition.
The real task definition always holds such values.

**Why it matters.** This gap is different from bug 14. There the rule is
gone; here the rule exists but cannot see the code. A green scan does not
mean the scanner read the code.

**Decision.** Custom rules are not added yet. After Semgrep is added
(step 25), the uncaught bugs (5, 10, 13, and 14) are re-run against Trivy,
betterleaks, and Semgrep together, and only a bug that all three miss gets a
custom rule.
