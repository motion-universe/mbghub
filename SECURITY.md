# Security Hardening

This branch (`security/rls-hardening`) contains source-based hardening for the
Supabase/Postgres row-level-security layer. Findings are from static review of
the migrations and app code; they have not been verified against a live
deployment.

## Migrations

| File | Fixes |
| --- | --- |
| `scripts/027_security_fixes.sql` | C1 `profiles` open UPDATE (privilege escalation), C2 signup role from client metadata, M3 cross-branch `inventories`, L1 payroll cross-branch read |
| `scripts/028_security_fixes_2.sql` | M2 anon read of `profiles`, L1 RLS self-reference recursion, L2 missing `employee_profiles` INSERT/UPDATE policies |

Run both after `scripts/001..026`, in order. They are idempotent.

## Findings summary

| # | Severity | Summary |
| --- | --- | --- |
| C1 | Critical | `profiles` UPDATE policy used `USING (true)` with no `WITH CHECK`, letting any authenticated user set their own `role='admin'`. |
| C2 | Critical | `handle_new_user()` copied `role` from client-controlled signup metadata. |
| H1 | High | `/api/cron` ran with the service role when `CRON_SECRET` was unset (fail-open). |
| M1 | Medium | `/api/recommendations` had no auth or role gate and leaked supplier catalog/pricing via its fallback path. |
| M2 | Medium | `profiles` was readable by anon; all emails/phones were public with the anon key. |
| M3 | Medium | `inventories` policies checked role only, so any branch user could read/write every branch's stock. |
| L1 | Low | `employee_profiles` salary management was not branch-scoped. |
| L2 | Low | `employee_profiles` had no INSERT/UPDATE policy, so the payroll upsert failed silently. |

## Residual risk

- `profiles` remains readable by every authenticated user (email/phone of
  colleagues). A full fix needs a public-profiles view and refactoring joins.
- No rate limiting on signup/login.
