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
  flip status, and so publishing is a distinct, auditable event once logging
  (step 7) exists.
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
