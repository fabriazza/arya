# Mission Control Jobs / Solid Queue Plan

## Context

Determine whether `mission_control-jobs` is already installed and exposed for monitoring Solid Queue, then plan missing integration.

Current finding: **No—Mission Control Jobs is not implemented.** Solid Queue 1.7.0 is installed and configured in development/production, but `Gemfile`/`Gemfile.lock` contain no `mission_control-jobs`; `config/routes.rb` has no mounted engine; and no Mission Control configuration exists. Current setup runs jobs but offers no monitoring UI.

## Approach

Add official `mission_control-jobs` engine and mount it at `/jobs` in development and production. Let it use configured `:solid_queue` Active Job adapter, which already points to dedicated `queue` database.

Protect engine through Devise plus an `admin` capability on existing `User`. Create dedicated engine base controller inheriting `ApplicationController`; existing `authenticate_user!` requires login, then an admin guard returns `404 Not Found` for ordinary users so operational UI presence is not disclosed. Configure Mission Control to use that controller and disable its built-in HTTP Basic auth, avoiding two stacked login systems.

Prefer `User.admin:boolean` over separate `Admin` Devise model: operators can reuse current account/session/recovery flow; self-registration stays safe through `false`, non-null DB default; and one binary privilege does not justify another identity table/routes/mailers/session scope. If broader RBAC appears later, migrate capability to roles then.

Compatibility confirmed from upstream documentation: Mission Control Jobs supports Solid Queue >= 1.0.1; repository uses 1.7.0. Existing Propshaft setup satisfies dashboard asset requirements.

## Files to modify

- `Gemfile` — add `mission_control-jobs` dependency.
- `Gemfile.lock` — bundler-resolved dependency update.
- `db/migrate/<timestamp>_add_admin_to_users.rb` — non-null boolean, default `false`.
- `db/schema.rb` — generated schema update.
- `app/controllers/mission_control_jobs_controller.rb` — Devise-authenticated, admin-only engine base controller.
- `config/application.rb` — set Mission Control base controller and disable built-in HTTP Basic auth.
- `config/routes.rb` — mount `MissionControl::Jobs::Engine` at `/jobs`.
- `test/fixtures/users.yml` — admin and ordinary-user fixtures.
- `test/controllers/mission_control_jobs_access_test.rb` — verify guest, ordinary-user, and admin behavior.
- `README.md` — document dashboard URL and safe admin promotion command.

## Reuse

- `config/environments/development.rb` and `config/environments/production.rb` — existing Solid Queue adapter and `queue` DB connection.
- `config/environments/development.rb:62-63` and `config/environments/production.rb:53-54` — existing adapter/connection, no duplicate adapter setup needed.
- `config/database.yml` — existing dedicated development/production `queue` databases.
- `config/queue.yml` and `Procfile.dev` — existing worker configuration/startup.
- `app/controllers/application_controller.rb` — global `authenticate_user!`; engine base controller can inherit it.
- `app/models/user.rb` and existing Devise routes — reuse current identity, login, password recovery, and session rather than introduce second Devise scope.
- `test/test_helper.rb` — existing `Devise::Test::IntegrationHelpers` supports engine access tests.
- `app/controllers/registrations_controller.rb` — normal self-registration; DB default and strong-parameter omission keep new users non-admin.

## Steps

- [x] Confirm current implementation status and compatible gem setup.
- [x] Decide dashboard environments and URL: development and production at `/jobs`.
- [x] Use existing-User `admin:boolean`; provision initial admin explicitly through production console.
- [x] Add non-null, false-by-default admin capability without exposing it through registration/account params.
- [x] Add Mission Control Jobs dependency and configure its admin-guarded base controller; disable HTTP Basic auth.
- [x] Mount engine at `/jobs`.
- [x] Add model/access tests and deployment documentation.
- [x] Document explicit production-console promotion for initial admin after deployment; never auto-promote first signup.

## Verification

- Run relevant Rails tests.
- Inspect routes for dashboard mount.
- Boot app and verify `/jobs` assets render and dashboard reads dedicated Solid Queue DB: queues, pending/running/failed jobs, and workers.
- Exercise retry/discard for a controlled failed test job.
- Verify guest access redirects to Devise sign-in; signed-in non-admin receives chosen denial response; signed-in admin renders dashboard.
- Verify new registrations remain non-admin and submitted registration/account parameters cannot grant admin access.
- Run `bin/rails assets:precompile` or production image build to confirm engine assets package correctly.
