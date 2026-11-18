# Roadmap - Litepress

This file is the working plan for finishing the application and the AppSec
program. It exists so that the plan survives a restarted session. Update it as
steps complete or the plan changes; do not let it drift out of date.

**Decision (confirmed 2026-11-17):** build the full baseline feature set
first, then deploy a basic end-to-end pipeline, then resume the course phases.
This supersedes the "thin skeleton first" option that CLAUDE.md section 4
used to list as undecided.

## Stage A - finish the baseline application

1. Migrate the datastore from SQLite to PostgreSQL (local docker compose). ✅
2. Add a `User` model keyed by `oid` + `tid` with a `role` column, and have
   login look up or create that record instead of only holding claims in the
   session. ✅
3. Add `Post` and `Draft` models (author-owned) with create, edit, delete, and
   publish actions. ✅
4. Add a `Comment` model (reader-owned) with create, edit, and delete, plus
   moderator delete-any. ✅
5. Add a default-deny authorization layer enforcing
   `<role, action, resource, scope>` per requirements AUTHZ-1 through AUTHZ-6
   in `docs/security-requirements.md`. ✅
6. Add the `ApiClient` model, the `/oauth/token` client-credentials endpoint,
   and RS256 JSON Web Token issuance and verification per AUTHN-8 through
   AUTHN-11. ✅ (scoped to read-only `GET /api/posts`/`GET /api/posts/:id`,
   per the user's call to keep the API surface minimal and security-focused
   rather than building out a full CMS API)
7. Add admin views for user management and API-client management. ✅
   (users may now hold several roles)
8. Run the full test suite, confirm everything is green, and tag
   `baseline-clean`.

## Stage B - basic end-to-end CI/CD and deployment

9. Confirm the repository is on GitHub under the educational-provider
   account and that the account has access to an Azure subscription.
10. Write a simple GitHub Actions workflow: build the Docker image, push it
    to Azure Container Registry.
11. Provision the minimal Azure resources (Azure Container Apps or Azure App
    Service for Containers, Azure Database for PostgreSQL, Azure Key Vault)
    under the educational-provider account.
12. Wire secrets (the Entra client secret and the database credentials) from
    Azure Key Vault into the running container; confirm none are committed or
    baked into the image.
13. Deploy and confirm login works end-to-end on the public Azure URL.

## Stage C - resume the course phases

14. Return to Phase 3 (Manual Security Review) and proceed through Phase 4
    onward (Tool Selection, DevSecOps Pipeline, Security Gates, Hardening,
    Adversarial Validation, Findings Management, Developer Enablement,
    OWASP/CWE Mapping, Security Metrics), building the heavier pipeline and
    governance on top of the basic one from Stage B.

## Accounts

Two Azure accounts are available: a personal account and one provided by the
user's educational provider. The educational-provider account is used first
for Stage B.

## Status

- Stage A: in progress. Step 1 (migrate SQLite to PostgreSQL via docker
  compose) is done: `Gemfile`, `config/database.yml`, and `db/schema.rb`
  updated, `docker-compose.yml` added, and the full test suite is green
  against Postgres. See `docs/journal.md` Entry #2. Step 2 (`User` model
  keyed by `oid`+`tid`, default role `reader` on first login, `current_user`
  now backed by the database) is done: migration, `app/models/user.rb`,
  `SessionsController#callback`, `ApplicationController#current_user`, and
  tests (`test/models/user_test.rb`, `test/integration/user_provisioning_test.rb`)
  all in place and the full suite is green. Step 3 (`Post` model, author-owned,
  with create/edit/delete/publish) is done: `db/migrate/20261118000000_create_posts.rb`,
  `app/models/post.rb` (single model with a `status` column — `draft`/`published`
  — rather than a separate `Draft` model, per CLAUDE.md section 6's framing of
  drafts as a scope, not a separate resource), `app/controllers/posts_controller.rb`,
  routes, views under `app/views/posts/`, and tests
  (`test/models/post_test.rb`, `test/integration/posts_test.rb`). Step 4
  (`Comment` model, reader-owned, with create/edit/delete, plus moderator
  delete-any) is done: `db/migrate/20261118010000_create_comments.rb`,
  `app/models/comment.rb` (`belongs_to :user`, not `:author` — `author` is
  also an RBAC role name and a comment's owner is a `reader`, so reusing
  that name would have been misleading), `app/controllers/comments_controller.rb`,
  routes, views, and tests (`test/models/comment_test.rb`,
  `test/integration/comments_test.rb`). Step 5 (the default-deny
  authorization layer) is done: `app/services/authorization.rb` encodes the
  permission matrix as a static `<role, action, resource, scope>` grants
  table, with `ApplicationController#authorize!` checking it and rendering
  `403` on denial and writing the denial to the application log (AUTHZ-6). Both
  `PostsController` and `CommentsController` now call `authorize!` instead
  of their earlier ad-hoc ownership/role checks — this also *fixed* two real
  gaps: creating a post now actually requires the `author` role (previously
  any logged-in user could), and `editor` can now write (not publish/delete)
  any published post, per AUTHZ-3/AUTHZ-4. New tests cover the editor and
  admin cases (AUTHZ-3, AUTHZ-4, AUTHZ-5) plus a unit-test suite against
  `Authorization` itself (`test/services/authorization_test.rb`),
  independent of any controller. The full suite (65 runs, 224 assertions)
  is green, and `bin/rubocop` is clean across the whole repo (also fixed
  several pre-existing style offenses from steps 1-4 along the way). Step 6
  (`ApiClient`, `/oauth/token`, RS256 issuance/verification) is done, scoped
  to read-only API access (`GET /api/posts`, `GET /api/posts/:id`) rather
  than a full CMS API: `app/models/api_client.rb` (SHA-256 hashed secrets,
  constant-time compare, expiry, revocation via `active`); `app/services/
  api_token.rb` + `api_token/issuer.rb` + `api_token/verifier.rb` (a
  completely separate RS256 keypair/issuer/audience from Entra's — nothing
  shared); `OauthTokensController` (`POST /oauth/token`, rate-limited via
  Rails 8's built-in `rate_limit`, <=10/min per client id + source IP,
  AUTHN-11) and `Api::BaseController`/`Api::PostsController` (Bearer-JWT
  authenticated, reusing `Authorization::GRANTS` from step 5 so a draft is
  unreachable via the API regardless of client role, since a machine client
  can never satisfy `owner: true`). Both machine-facing controllers inherit
  `ActionController::API`, not `ApplicationController`, since the latter's
  `allow_browser` check and session/CSRF plumbing don't apply to a
  stateless JSON API. Tests at every layer, including the `alg:none` and
  RS256-to-HS256 confusion attacks from AUTHN-10. Full suite: 88 runs, 276
  assertions, 0 failures (confirmed stable across repeated runs, after
  Entry #7's segfault fix); `bin/rubocop` and `bin/brakeman` both clean.
  Step 7 (admin views) is done, together with a change to the role model:
  a user now holds one or more roles (`users.roles`, a PostgreSQL string
  array; permissions are the union of their roles' grants), so an admin who
  should moderate is also given `moderator`. Admins can list users, set
  their roles, and disable or enable accounts (a disabled user can't log in
  and an existing session ends on the next request); an admin can't change
  their own roles or status. Admins can list, create, rotate, and revoke API
  clients; a new or rotated secret is rendered once with `Cache-Control:
  no-store`. Views now ask the same `Authorization` table (`can?`) before
  showing a control, and a denial renders a readable 403 page. New users
  start with `reader` and `author`, so every logged-in user can comment and
  write their own posts. Full suite: 111 runs, 368 assertions, 0 failures;
  `bin/rubocop` and `bin/brakeman` clean. Step 8 (tag `baseline-clean`) not
  started.
- Stage B: not started.
- Stage C: not started (Phases I and II are already done; see CLAUDE.md
  section 3).
