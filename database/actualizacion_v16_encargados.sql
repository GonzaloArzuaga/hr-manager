-- =====================================================================
-- HR Manager · actualización v16: el Encargado no gestiona Encargados
-- =====================================================================
--
-- Requiere la actualización v15 aplicada.
--
-- Un Encargado gestiona (horarios, francos, vacaciones, sueldos, fichajes,
-- ficha y estado) solo a los empleados de su sucursal cuyo puesto no está
-- marcado como Encargado. A los Encargados, él incluido, los gestiona la
-- Empresa: así nadie se asigna a sí mismo vacaciones, horarios o francos.
--
-- Sigue pudiendo VER a toda su sucursal (por ejemplo, en la grilla de
-- horarios); lo que cambia es qué puede modificar.
--
--   · private.in_scope        lo usan todas las funciones de asignación y
--                             resolución, así que el cambio las cubre a todas.
--   · private.managed_employee_ids / managed_days_off_request_ids
--                             alcance de escritura de las políticas RLS.
--   · scoped_employee_ids     queda como alcance de lectura (toda la sucursal).
--   · notify_supervisors      la solicitud de un Encargado le llega solo a la
--                             Empresa, que es quien puede resolverla.
-- =====================================================================

BEGIN;

-- ¿El empleado ocupa un puesto de Encargado?
CREATE OR REPLACE FUNCTION private.employee_is_manager(p_employee_id BIGINT)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE((
    SELECT p.is_manager
      FROM public.employees e
      JOIN public.job_positions p ON p.id = e.job_position_id
     WHERE e.id = p_employee_id), FALSE)
$$;

-- ¿Quien llama puede gestionar a este empleado?
CREATE OR REPLACE FUNCTION private.in_scope(p_employee_id BIGINT)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.employees e
    JOIN public.job_positions p ON p.id = e.job_position_id
    WHERE e.id = p_employee_id
      AND e.company_id = private.current_company_id()
      AND (private.is_company()
           OR (private.is_manager()
               AND e.branch_id = private.current_branch_id()
               AND NOT p.is_manager))
  )
$$;

CREATE OR REPLACE FUNCTION private.managed_employee_ids()
RETURNS BIGINT[]
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $fn$
  SELECT array_agg(e.id)
  FROM public.employees e
  JOIN public.job_positions p ON p.id = e.job_position_id
  WHERE e.company_id = private.current_company_id()
    AND (private.is_company()
         OR (private.is_manager()
             AND e.branch_id = private.current_branch_id()
             AND NOT p.is_manager))
$fn$;

CREATE OR REPLACE FUNCTION private.managed_days_off_request_ids()
RETURNS BIGINT[]
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $fn$
  SELECT array_agg(r.id)
  FROM public.days_off_requests r
  WHERE r.company_id = private.current_company_id()
    AND r.employee_id = ANY (private.managed_employee_ids())
$fn$;

GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA private TO authenticated;

-- Tablas operativas: el Encargado lee toda la sucursal y modifica solo a
-- quienes gestiona.
DO $$
DECLARE t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'work_schedules', 'attendance_records', 'days_off_requests',
    'vacation_periods', 'vacation_requests', 'payroll_records'
  ] LOOP
    EXECUTE format('DROP POLICY IF EXISTS "manager manages branch" ON public.%I', t);
    EXECUTE format(
      'CREATE POLICY "manager manages branch" ON public.%I FOR ALL TO authenticated
         USING ((SELECT private.is_manager())
                AND company_id = (SELECT private.current_company_id())
                AND employee_id IN (SELECT unnest(private.managed_employee_ids())))
         WITH CHECK ((SELECT private.is_manager())
                AND company_id = (SELECT private.current_company_id())
                AND employee_id IN (SELECT unnest(private.managed_employee_ids())))', t);
    EXECUTE format('DROP POLICY IF EXISTS "manager reads branch" ON public.%I', t);
    EXECUTE format(
      'CREATE POLICY "manager reads branch" ON public.%I FOR SELECT TO authenticated
         USING ((SELECT private.is_manager())
                AND company_id = (SELECT private.current_company_id())
                AND employee_id IN (SELECT unnest(private.scoped_employee_ids())))', t);
  END LOOP;
END;
$$;

DROP POLICY IF EXISTS "manager manages branch dates" ON public.days_off_request_dates;
CREATE POLICY "manager manages branch dates" ON public.days_off_request_dates
  FOR ALL TO authenticated
  USING ((SELECT private.is_manager())
         AND company_id = (SELECT private.current_company_id())
         AND request_id IN (SELECT unnest(private.managed_days_off_request_ids())))
  WITH CHECK ((SELECT private.is_manager())
         AND company_id = (SELECT private.current_company_id())
         AND request_id IN (SELECT unnest(private.managed_days_off_request_ids())));

DROP POLICY IF EXISTS "manager reads branch dates" ON public.days_off_request_dates;
CREATE POLICY "manager reads branch dates" ON public.days_off_request_dates
  FOR SELECT TO authenticated
  USING ((SELECT private.is_manager())
         AND company_id = (SELECT private.current_company_id())
         AND request_id IN (SELECT unnest(private.scoped_days_off_request_ids())));

-- Fichas de empleados: lee toda la sucursal, modifica solo a quienes no son
-- Encargados (y no puede pasar a nadie a un puesto de Encargado).
DROP POLICY IF EXISTS "manager manages branch employees" ON public.employees;
CREATE POLICY "manager manages branch employees" ON public.employees
  FOR ALL TO authenticated
  USING ((SELECT private.is_manager())
         AND company_id = (SELECT private.current_company_id())
         AND branch_id = (SELECT private.current_branch_id())
         AND NOT private.position_is_manager(job_position_id))
  WITH CHECK ((SELECT private.is_manager())
         AND company_id = (SELECT private.current_company_id())
         AND branch_id = (SELECT private.current_branch_id())
         AND NOT private.position_is_manager(job_position_id));

DROP POLICY IF EXISTS "manager reads branch employees" ON public.employees;
CREATE POLICY "manager reads branch employees" ON public.employees
  FOR SELECT TO authenticated
  USING ((SELECT private.is_manager())
         AND company_id = (SELECT private.current_company_id())
         AND branch_id = (SELECT private.current_branch_id()));

-- Cuentas: el Encargado solo da de baja cuentas de quienes gestiona.
DROP POLICY IF EXISTS "manager updates branch accounts" ON public.user_accounts;
CREATE POLICY "manager updates branch accounts" ON public.user_accounts
  FOR UPDATE TO authenticated
  USING ((SELECT private.is_manager())
         AND company_id = (SELECT private.current_company_id())
         AND role = 'employee'
         AND employee_id IN (SELECT unnest(private.managed_employee_ids())))
  WITH CHECK (company_id = (SELECT private.current_company_id()) AND role = 'employee');

-- La solicitud de un Encargado le llega solo a la Empresa.
CREATE OR REPLACE FUNCTION private.notify_supervisors(
  p_company_id BIGINT, p_employee_id BIGINT, p_kind TEXT, p_title TEXT, p_body TEXT, p_link TEXT
)
RETURNS VOID
LANGUAGE sql SECURITY DEFINER
SET search_path = ''
AS $$
  INSERT INTO public.notifications (company_id, recipient_account_id, kind, title, body, link)
  SELECT p_company_id, ua.id, p_kind, p_title, p_body, p_link
  FROM public.user_accounts ua
  WHERE ua.company_id = p_company_id
    AND ua.is_active
    AND ua.employee_id IS DISTINCT FROM p_employee_id
    AND (ua.role = 'company'
         OR (ua.role = 'manager'
             AND NOT private.employee_is_manager(p_employee_id)
             AND private.employee_branch(ua.employee_id) = private.employee_branch(p_employee_id)));
$$;

COMMIT;
