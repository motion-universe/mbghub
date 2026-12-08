-- ============================================================
-- 028_security_fixes_2.sql
-- Follow-up: profiles anon exposure, employee_profiles write,
-- and L1 self-reference fix. Run AFTER 027. Idempotent.
-- ============================================================

-- ------------------------------------------------------------
-- M2. profiles readable by ANON (no login) -> PII harvest.
-- Keep authenticated reads working (app joins need them),
-- but anon visitors must not read profiles at all.
-- Residual risk: any authenticated staff can still read
-- email/phone of colleagues (needs a public-profiles view
-- refactor to fully fix).
-- ------------------------------------------------------------
DROP POLICY IF EXISTS "Anyone can view profiles" ON public.profiles;
DROP POLICY IF EXISTS "Authenticated can view profiles" ON public.profiles;
CREATE POLICY "Authenticated can view profiles" ON public.profiles
  FOR SELECT TO authenticated USING (true);

-- ------------------------------------------------------------
-- L1-fix. Previous policy on employee_profiles referenced
-- employee_profiles inside its own USING -> RLS recursion.
-- Compare via branch_users only.
-- ------------------------------------------------------------
DROP POLICY IF EXISTS "Branch owners/managers can manage salaries in own branch" ON public.employee_profiles;
CREATE POLICY "Branch owners/managers can manage salaries in own branch" ON public.employee_profiles
  FOR ALL USING (
    EXISTS (
      SELECT 1
      FROM public.branch_users bu_mgr
      JOIN public.branch_users bu_emp ON bu_emp.branch_id = bu_mgr.branch_id
      WHERE bu_mgr.user_id = auth.uid()
        AND bu_mgr.role IN ('owner', 'manager')
        AND bu_emp.user_id = employee_profiles.profile_id
    )
    OR EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid() AND role = 'admin')
  ) WITH CHECK (
    EXISTS (
      SELECT 1
      FROM public.branch_users bu_mgr
      JOIN public.branch_users bu_emp ON bu_emp.branch_id = bu_mgr.branch_id
      WHERE bu_mgr.user_id = auth.uid()
        AND bu_mgr.role IN ('owner', 'manager')
        AND bu_emp.user_id = employee_profiles.profile_id
    )
    OR EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid() AND role = 'admin')
  );

-- ------------------------------------------------------------
-- L2. employee_profiles had no INSERT/UPDATE policy, so the
-- payroll upsert (runs as the logged-in user) failed silently.
-- ------------------------------------------------------------
DROP POLICY IF EXISTS "Branch owners/managers can insert employee salaries" ON public.employee_profiles;
CREATE POLICY "Branch owners/managers can insert employee salaries" ON public.employee_profiles
  FOR INSERT WITH CHECK (
    EXISTS (
      SELECT 1
      FROM public.branch_users bu_mgr
      JOIN public.branch_users bu_emp ON bu_emp.branch_id = bu_mgr.branch_id
      WHERE bu_mgr.user_id = auth.uid()
        AND bu_mgr.role IN ('owner', 'manager')
        AND bu_emp.user_id = employee_profiles.profile_id
    )
    OR EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid() AND role = 'admin')
  );

DROP POLICY IF EXISTS "Branch owners/managers can update employee salaries" ON public.employee_profiles;
CREATE POLICY "Branch owners/managers can update employee salaries" ON public.employee_profiles
  FOR UPDATE USING (
    EXISTS (
      SELECT 1
      FROM public.branch_users bu_mgr
      JOIN public.branch_users bu_emp ON bu_emp.branch_id = bu_mgr.branch_id
      WHERE bu_mgr.user_id = auth.uid()
        AND bu_mgr.role IN ('owner', 'manager')
        AND bu_emp.user_id = employee_profiles.profile_id
    )
    OR EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid() AND role = 'admin')
  ) WITH CHECK (
    EXISTS (
      SELECT 1
      FROM public.branch_users bu_mgr
      JOIN public.branch_users bu_emp ON bu_emp.branch_id = bu_mgr.branch_id
      WHERE bu_mgr.user_id = auth.uid()
        AND bu_mgr.role IN ('owner', 'manager')
        AND bu_emp.user_id = employee_profiles.profile_id
    )
    OR EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid() AND role = 'admin')
  );
