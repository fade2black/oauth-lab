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
   in `docs/security-requirements.md`.
6. Add the `ApiClient` model, the `/oauth/token` client-credentials endpoint,
   and RS256 JSON Web Token issuance and verification per AUTHN-8 through
   AUTHN-11.
7. Add the `AuditLog` model and write an entry for every security-relevant
   event per LOG-1 and LOG-2.
8. Add admin views for user management, API-client management, and the
   audit-log read view.
9. Run the full test suite, confirm everything is green, and tag
   `baseline-clean`.

## Stage B - basic end-to-end CI/CD and deployment

10. Confirm the repository is on GitHub under the educational-provider
    account and that the account has access to an Azure subscription.
11. Write a simple GitHub Actions workflow: build the Docker image, push it
    to Azure Container Registry.
12. Provision the minimal Azure resources (Azure Container Apps or Azure App
    Service for Containers, Azure Database for PostgreSQL, Azure Key Vault)
    under the educational-provider account.
13. Wire secrets (the Entra client secret and the database credentials) from
    Azure Key Vault into the running container; confirm none are committed or
    baked into the image.
14. Deploy and confirm login works end-to-end on the public Azure URL.

## Stage C - resume the course phases

15. Return to Phase 3 (Manual Security Review) and proceed through Phase 4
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
  (`test/models/post_test.rb`, `test/integration/posts_test.rb`). Ownership is
  enforced by a direct `current_user == post.author` check in the controller,
  not yet the formal `<role, action, resource, scope>` authorization layer —
  that is still step 5. Step 4 (`Comment` model, reader-owned, with
  create/edit/delete, plus moderator delete-any) is done:
  `db/migrate/20261118010000_create_comments.rb`, `app/models/comment.rb`
  (`belongs_to :user`, not `:author` — `author` is also an RBAC role name and
  a comment's owner is a `reader`, so reusing that name would have been
  misleading), `app/controllers/comments_controller.rb`, routes, views, and
  tests (`test/models/comment_test.rb`, `test/integration/comments_test.rb`).
  Unlike `Post`, the role checks here are enforced now, exactly per the
  permission matrix (`create`/edit/own-delete require `role == "reader"`;
  delete-any requires `role == "moderator"`), since the plan calls out
  moderator delete-any by name for this step. The full suite (48 runs, 171
  assertions) is green. Steps 5-9 not started.
- Stage B: not started.
- Stage C: not started (Phases I and II are already done; see CLAUDE.md
  section 3).
