# Missing authorization check on role changes

CWE-862 · OWASP A01:2021

**Where:** `Admin::UsersController#update` in `app/controllers/admin/users_controller.rb`, which changes a user's roles (`PATCH /admin/users/:id`).

**Safe version:** the action starts with `authorize! :write, :user`, which only the admin role holds.

**Bug:** that check is gone, so any logged-in user can change another user's roles. With two accounts, one makes the other admin, which then makes the first admin.

**Caught by:**
- Brakeman: nothing (it doesn't know our `authorize!` rule).
- The test "a non-admin cannot grant themselves admin (privilege escalation)" fails.
