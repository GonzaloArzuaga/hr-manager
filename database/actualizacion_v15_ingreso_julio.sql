-- =====================================================================
-- HR Manager · actualización v15: licencia completa con ingreso hasta el 1/7
-- =====================================================================
--
-- Requiere la actualización v14 aplicada.
--
-- Quien ingresó hasta el 1 de julio inclusive del año de la licencia recibe
-- los días completos de su tramo (14 con la escala legal del primer tramo).
-- Hasta ahora eso dependía solo del artículo 151 (la mitad de los días
-- hábiles del año), y por los feriados un ingreso el 1 de julio podía quedar
-- por debajo y caer en el proporcional del artículo 153. Para ingresos
-- posteriores sigue rigiendo el artículo 151 y, si no se cumple, el 153.
-- Es la misma regla que vacationDaysFor en data/legal.js.
-- =====================================================================

BEGIN;

CREATE OR REPLACE FUNCTION public.vacation_entitlement_days(p_employee_id BIGINT, p_year INTEGER)
RETURNS INTEGER
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  v_emp    public.employees;
  v_cutoff DATE;
  v_start  DATE;
  v_days   INTEGER;
  v_worked INTEGER;
  v_total  INTEGER;
BEGIN
  SELECT * INTO v_emp FROM public.employees WHERE id = p_employee_id;
  IF v_emp.id IS NULL THEN RETURN 0; END IF;
  IF v_emp.id IS DISTINCT FROM private.current_employee_id()
     AND NOT private.in_scope(p_employee_id) THEN
    RAISE EXCEPTION 'No podés consultar los datos de ese empleado';
  END IF;

  v_cutoff := make_date(p_year, 12, 31);
  IF v_emp.hire_date > v_cutoff THEN RETURN 0; END IF;

  -- Artículo 150: el tramo se decide sobre la fecha exacta.
  SELECT r.entitlement_days INTO v_days
    FROM public.vacation_entitlement_ranges r
   WHERE r.company_id = v_emp.company_id
     AND (
       r.seniority_months_from = 0
       OR v_cutoff > (v_emp.hire_date + make_interval(months => r.seniority_months_from))::DATE
     )
     AND (
       r.seniority_months_to IS NULL
       OR v_cutoff <= (v_emp.hire_date + make_interval(months => r.seniority_months_to))::DATE
     )
   ORDER BY r.seniority_months_from DESC
   LIMIT 1;

  v_days := COALESCE(v_days, 0);
  IF v_days = 0 THEN RETURN 0; END IF;

  -- Ingreso hasta el 1 de julio inclusive: licencia completa.
  IF v_emp.hire_date <= make_date(p_year, 7, 1) THEN
    RETURN v_days;
  END IF;

  -- Artículo 151: la mitad, como mínimo, de los días hábiles del año. Los
  -- feriados no laborables no son días hábiles y quedan descontados de los
  -- dos lados de la comparación.
  v_start  := GREATEST(v_emp.hire_date, make_date(p_year, 1, 1));
  v_worked := private.workdays_between(v_emp.company_id, v_start, v_cutoff);
  v_total  := private.workdays_between(v_emp.company_id, make_date(p_year, 1, 1), v_cutoff);

  IF v_worked * 2 >= v_total THEN
    RETURN v_days;
  END IF;

  -- Artículo 153: un día de descanso por cada veinte de trabajo efectivo.
  RETURN FLOOR(v_worked / 20.0)::INTEGER;
END;
$fn$;

COMMIT;
