-- ============================================================
-- 027_security_fixes.sql
-- Consolidated RLS hardening. Run AFTER 001..026.
-- Idempotent: safe to re-run.
-- ============================================================

-- ------------------------------------------------------------
-- C1. profiles: anyone could UPDATE any row, incl. role -> admin
-- ------------------------------------------------------------
DROP POLICY IF EXISTS "Anyone can update profile" ON public.profiles;

-- Users may update only their own row, and may NOT change the
-- privileged columns (role / is_active / is_linked / email).
DROP POLICY IF EXISTS "Users update own profile" ON public.profiles;
CREATE POLICY "Users update own profile" ON public.profiles
  FOR UPDATE
  USING (auth.uid() = id)
  WITH CHECK (
    auth.uid() = id
    AND role = (SELECT p.role FROM public.profiles p WHERE p.id = auth.uid())
    AND is_active IS NOT DISTINCT FROM (SELECT p.is_active FROM public.profiles p WHERE p.id = auth.uid())
    AND is_linked IS NOT DISTINCT FROM (SELECT p.is_linked FROM public.profiles p WHERE p.id = auth.uid())
    AND email = (SELECT p.email FROM public.profiles p WHERE p.id = auth.uid())
  );

-- Admins keep full update (server actions already double-check admin).
DROP POLICY IF EXISTS "Admins can update profiles" ON public.profiles;
CREATE POLICY "Admins can update profiles" ON public.profiles
  FOR UPDATE
  USING (EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = auth.uid() AND p.role = 'admin'))
  WITH CHECK (EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = auth.uid() AND p.role = 'admin'));

-- ------------------------------------------------------------
-- C2. handle_new_user(): role came from CLIENT metadata
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.profiles (id, email, full_name, role, phone)
  VALUES (
    NEW.id,
    NEW.email,
    COALESCE(NEW.raw_user_meta_data ->> 'full_name', NULL),
    'supplier',  -- never trust client-supplied role
    COALESCE(NEW.raw_user_meta_data ->> 'phone', NULL)
  )
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

-- ------------------------------------------------------------
-- M1. inventories: tenant-scoped (was role-only -> cross-branch)
-- ------------------------------------------------------------
DROP POLICY IF EXISTS "Admins, organizations, and branches can view inventories" ON public.inventories;
DROP POLICY IF EXISTS "Admins and branches can manage inventories" ON public.inventories;

CREATE POLICY "View inventories in scope" ON public.inventories
  FOR SELECT USING (
    EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid() AND role = 'admin')
    OR EXISTS (
      SELECT 1 FROM public.profiles p
      JOIN public.branch_users bu ON bu.user_id = p.id
      WHERE p.id = auth.uid() AND inventories.branch_id = bu.branch_id
    )
  );

CREATE POLICY "Manage inventories in scope" ON public.inventories
  FOR ALL USING (
    EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid() AND role = 'admin')
    OR EXISTS (
      SELECT 1 FROM public.profiles p
      JOIN public.branch_users bu ON bu.user_id = p.id
      WHERE p.id = auth.uid() AND inventories.branch_id = bu.branch_id
    )
  ) WITH CHECK (
    EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid() AND role = 'admin')
    OR EXISTS (
      SELECT 1 FROM public.profiles p
      JOIN public.branch_users bu ON bu.user_id = p.id
      WHERE p.id = auth.uid() AND inventories.branch_id = bu.branch_id
    )
  );

-- ------------------------------------------------------------
-- L1. employee_profiles: branch owners/managers across ALL branches
-- ------------------------------------------------------------
DROP POLICY IF EXISTS "Branch owners/managers can manage salaries" ON public.employee_profiles;
CREATE POLICY "Branch owners/managers can manage salaries in own branch" ON public.employee_profiles
  FOR ALL USING (
    EXISTS (
      SELECT 1 FROM public.profiles p
      JOIN public.branch_users bu ON bu.user_id = p.id
      JOIN public.employee_profiles ep ON ep.profile_id = employee_profiles.profile_id
      WHERE p.id = auth.uid() AND bu.role IN ('owner','manager')
        AND bu.branch_id = (SELECT branch_id FROM public.profiles WHERE id = employee_profiles.profile_id)
    )
  ) WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.profiles p
      JOIN public.branch_users bu ON bu.user_id = p.id
      WHERE p.id = auth.uid() AND bu.role IN ('owner','manager')
    )
  );
