-- =====================================================================
-- HR Manager · actualización v7: validaciones legales que faltaban
-- =====================================================================
--
-- Requiere las actualizaciones v4, v5 y v6 aplicadas.
--
-- Cierra los huecos detectados en la revisión del 28/11/2026 y pone al día
-- el sistema con la Ley 27.802 de Modernización Laboral, publicada en el
-- Boletín Oficial el 6 de marzo de 2026, que reemplazó el artículo 154 de la
-- Ley 20.744 y modificó el 198.
--
-- Qué trae:
--
--  1. Un feriado deja de contarse como ausencia.
--  2. No se puede configurar cero francos por semana.
--  3. El CUIL y el CUIT se validan por dígito verificador, no solo por
--     cantidad de dígitos. Ahora que el CUIL es la credencial de ingreso, un
--     dígito mal tipeado dejaba a esa persona sin poder entrar nunca.
--  4. Las vacaciones se fraccionan en tramos de siete días como mínimo, según
--     el nuevo artículo 154.
--  5. La asignación de vacaciones por parte del empleador exige treinta días
--     de anticipación, que es el aviso que manda ese mismo artículo, y se
--     avisa cuando el período cae fuera del 1 de octubre al 30 de abril.
--  6. Se respetan los descansos mínimos del artículo 198: doce horas entre
--     jornadas y treinta y cinco de descanso semanal.
--  7. Los fichajes que caen en un feriado quedan identificados, con el
--     recargo del cien por ciento del artículo 166.
--  8. La baja de un empleado calcula las vacaciones proporcionales que le
--     corresponden, según el artículo 156.
--
-- Se puede ejecutar más de una vez sin efectos adversos.
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- 1. Un feriado no es una ausencia
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION private.is_justified_day(p_employee_id BIGINT, p_date DATE)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = ''
AS $fn$
  SELECT EXISTS (
           SELECT 1 FROM public.vacation_requests v
            WHERE v.employee_id = p_employee_id
              AND v.status = 'approved'
              AND p_date BETWEEN v.start_date AND v.end_date)
      OR EXISTS (
           SELECT 1
             FROM public.days_off_request_dates d
             JOIN public.days_off_requests r ON r.id = d.request_id
            WHERE r.employee_id = p_employee_id
              AND r.status = 'approved'
              AND d.requested_date = p_date)
      OR EXISTS (
           SELECT 1 FROM public.employees e
            WHERE e.id = p_employee_id
              AND e.employment_status = 'on_leave')
      -- Un feriado no laborable no es una ausencia del empleado.
      OR EXISTS (
           SELECT 1 FROM public.employees e
            WHERE e.id = p_employee_id
              AND private.is_holiday(e.company_id, p_date));
$fn$;

-- ---------------------------------------------------------------------
-- 2. Mínimo de un franco por semana
-- ---------------------------------------------------------------------
--
-- El artículo 204 impone el descanso semanal y el 198, tal como quedó con la
-- Ley 27.802, exige treinta y cinco horas de descanso semanal. Con cero
-- francos no hay manera de cumplirlo.

UPDATE public.business_rules SET weekly_days_off = 1 WHERE weekly_days_off < 1;

DO $migracion$
DECLARE v_nombre TEXT;
BEGIN
  FOR v_nombre IN
    SELECT c.conname FROM pg_constraint c
     WHERE c.conrelid = 'public.business_rules'::regclass
       AND c.contype = 'c'
       AND pg_get_constraintdef(c.oid) LIKE '%weekly_days_off%'
  LOOP
    EXECUTE format('ALTER TABLE public.business_rules DROP CONSTRAINT %I', v_nombre);
  END LOOP;
END
$migracion$;

ALTER TABLE public.business_rules
  ADD CONSTRAINT business_rules_weekly_days_off_check
  CHECK (weekly_days_off BETWEEN 1 AND 7);

-- ---------------------------------------------------------------------
-- 3. Dígito verificador del CUIL y del CUIT
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.cuil_valido(p_cuil TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql IMMUTABLE
SET search_path = ''
AS $fn$
DECLARE
  v_pesos INTEGER[] := ARRAY[5, 4, 3, 2, 7, 6, 5, 4, 3, 2];
  v_suma INTEGER := 0;
  v_resto INTEGER;
  v_digito INTEGER;
  i INTEGER;
BEGIN
  IF p_cuil IS NULL OR p_cuil !~ '^[0-9]{11}$' THEN RETURN FALSE; END IF;

  FOR i IN 1..10 LOOP
    v_suma := v_suma + substr(p_cuil, i, 1)::INTEGER * v_pesos[i];
  END LOOP;

  v_resto := 11 - (v_suma % 11);
  IF v_resto = 11 THEN
    v_digito := 0;
  ELSIF v_resto = 10 THEN
    -- Un verificador de diez no existe: ese número no es válido.
    RETURN FALSE;
  ELSE
    v_digito := v_resto;
  END IF;

  RETURN v_digito = substr(p_cuil, 11, 1)::INTEGER;
END;
$fn$;

-- Se agregan como NOT VALID: rigen para toda alta y modificación a partir de
-- ahora, pero no rechazan la migración si hay fichas viejas con un CUIL mal
-- cargado. El aviso del final dice cuántas son.
DO $migracion$
DECLARE v_nombre TEXT;
BEGIN
  FOR v_nombre IN
    SELECT c.conname FROM pg_constraint c
     WHERE c.conrelid = 'public.employees'::regclass
       AND c.contype = 'c'
       AND c.conname = 'employees_cuil_digito_check'
  LOOP
    EXECUTE format('ALTER TABLE public.employees DROP CONSTRAINT %I', v_nombre);
  END LOOP;
END
$migracion$;

ALTER TABLE public.employees
  ADD CONSTRAINT employees_cuil_digito_check
  CHECK (public.cuil_valido(cuil)) NOT VALID;

ALTER TABLE public.companies DROP CONSTRAINT IF EXISTS companies_tax_id_digito_check;
ALTER TABLE public.companies
  ADD CONSTRAINT companies_tax_id_digito_check
  CHECK (tax_id IS NULL OR public.cuil_valido(tax_id)) NOT VALID;

ALTER TABLE public.system_admins DROP CONSTRAINT IF EXISTS system_admins_cuil_digito_check;
ALTER TABLE public.system_admins
  ADD CONSTRAINT system_admins_cuil_digito_check
  CHECK (cuil IS NULL OR public.cuil_valido(cuil)) NOT VALID;

-- ---------------------------------------------------------------------
-- 4 y 5. Vacaciones: fraccionamiento, aviso del empleador y época
-- ---------------------------------------------------------------------

-- Tramo mínimo de las vacaciones fraccionadas. El nuevo artículo 154 fija
-- siete días corridos; un convenio más favorable puede bajarlo.
ALTER TABLE public.business_rules
  ADD COLUMN IF NOT EXISTS vacation_min_block SMALLINT NOT NULL DEFAULT 7;
ALTER TABLE public.business_rules
  DROP CONSTRAINT IF EXISTS business_rules_vacation_min_block_check;
ALTER TABLE public.business_rules
  ADD CONSTRAINT business_rules_vacation_min_block_check
  CHECK (vacation_min_block BETWEEN 1 AND 30);

-- Aviso que debe dar el empleador al notificar las vacaciones. La Ley 27.802
-- lo bajó de cuarenta y cinco a treinta días.
CREATE OR REPLACE FUNCTION private.vacation_employer_notice()
RETURNS INTEGER
LANGUAGE sql IMMUTABLE
SET search_path = ''
AS $fn$ SELECT 30 $fn$;

-- ¿El período cae fuera del 1 de octubre al 30 de abril? Con la Ley 27.802
-- se pueden acordar otras fechas, así que esto avisa, no impide.
CREATE OR REPLACE FUNCTION public.vacation_outside_season(p_start DATE, p_end DATE)
RETURNS BOOLEAN
LANGUAGE sql IMMUTABLE
SET search_path = ''
AS $fn$
  SELECT p_start IS NOT NULL AND p_end IS NOT NULL
     AND (EXTRACT(MONTH FROM p_start) BETWEEN 5 AND 9
          OR EXTRACT(MONTH FROM p_end) BETWEEN 5 AND 9)
$fn$;

CREATE OR REPLACE FUNCTION private.register_vacation(
  p_acc public.user_accounts,
  p_employee_id BIGINT,
  p_start DATE,
  p_end DATE,
  p_period_year INTEGER,
  p_assigned BOOLEAN
)
RETURNS public.vacation_requests
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  v_rules public.business_rules;
  v_period public.vacation_periods;
  v_notice INTEGER;
  v_days INTEGER;
  v_used INTEGER;
  v_saldo INTEGER;
  v_resto INTEGER;
  v_minimo INTEGER;
  v_overlap INTEGER;
  v_req public.vacation_requests;
BEGIN
  IF p_start IS NULL OR p_end IS NULL OR p_end < p_start THEN
    RAISE EXCEPTION 'La fecha de fin no puede ser anterior a la de inicio';
  END IF;

  SELECT * INTO v_rules FROM public.business_rules WHERE company_id = p_acc.company_id;

  -- Aviso previo. Para la solicitud del empleado rige el de la organización,
  -- con su base de catorce días. Para la asignación del empleador rigen
  -- además los treinta días del artículo 154, que es el aviso que la ley le
  -- exige a él.
  v_notice := public.vacation_notice_days(p_acc.company_id);
  IF p_assigned THEN
    v_notice := GREATEST(v_notice, private.vacation_employer_notice());
  END IF;

  IF p_start - private.today() < v_notice THEN
    RAISE EXCEPTION 'Las vacaciones se cargan con al menos % días de anticipación. La primera fecha de inicio posible es %.',
      v_notice, to_char(private.today() + v_notice, 'DD/MM/YYYY');
  END IF;

  SELECT count(*) INTO v_overlap FROM public.vacation_requests
  WHERE employee_id = p_employee_id AND status IN ('pending', 'approved')
    AND start_date <= p_end AND end_date >= p_start;
  IF v_overlap > 0 THEN
    RAISE EXCEPTION 'Ya hay vacaciones solicitadas o aprobadas que se superponen con esas fechas';
  END IF;

  v_period := private.ensure_vacation_period(
    p_employee_id, COALESCE(p_period_year, EXTRACT(YEAR FROM p_start)::INTEGER));
  v_days := p_end - p_start + 1;

  SELECT COALESCE(SUM(requested_days), 0) INTO v_used
  FROM public.vacation_requests
  WHERE vacation_period_id = v_period.id AND status IN ('pending', 'approved');

  v_saldo := v_period.entitled_days - v_used;

  IF v_days > v_saldo THEN
    RAISE EXCEPTION 'Se solicitaron % días y quedan % disponibles en el período %',
      v_days, v_saldo, v_period.period_code;
  END IF;

  -- Artículo 154, según la Ley 27.802: las vacaciones se pueden fraccionar
  -- siempre que ningún tramo sea menor a siete días corridos. Tomar el saldo
  -- entero siempre está permitido, porque ahí no hay fraccionamiento.
  v_minimo := COALESCE(v_rules.vacation_min_block, 7);
  v_resto := v_saldo - v_days;

  IF v_days < v_minimo AND v_days <> v_saldo THEN
    RAISE EXCEPTION 'Las vacaciones se fraccionan en tramos de al menos % días corridos. Pedí % días o el saldo completo de %.',
      v_minimo, v_minimo, v_saldo;
  END IF;

  IF v_resto > 0 AND v_resto < v_minimo THEN
    RAISE EXCEPTION 'Quedarían % días sueltos, menos que el tramo mínimo de %. Pedí % días, o %, o el saldo completo de %.',
      v_resto, v_minimo, v_saldo - v_minimo, v_saldo, v_saldo;
  END IF;

  INSERT INTO public.vacation_requests (
    company_id, employee_id, vacation_period_id, submitted_by_user_id,
    start_date, end_date, requested_days, status, resolution_note,
    resolved_by_user_id, resolved_at
  ) VALUES (
    p_acc.company_id, p_employee_id, v_period.id, p_acc.id,
    p_start, p_end, v_days,
    CASE WHEN p_assigned THEN 'approved' ELSE 'pending' END,
    CASE WHEN p_assigned THEN 'Asignadas por el empleador' END,
    CASE WHEN p_assigned THEN p_acc.id END,
    CASE WHEN p_assigned THEN CURRENT_TIMESTAMP END
  ) RETURNING * INTO v_req;

  RETURN v_req;
END;
$fn$;

-- ---------------------------------------------------------------------
-- 6. Descansos mínimos del artículo 198
-- ---------------------------------------------------------------------
--
-- Doce horas entre el fin de una jornada y el comienzo de la siguiente, y
-- treinta y cinco horas de descanso semanal. Se puede desactivar para las
-- actividades con un régimen propio de jornada.

ALTER TABLE public.business_rules
  ADD COLUMN IF NOT EXISTS enforce_rest_limits BOOLEAN NOT NULL DEFAULT TRUE;

-- Duración de un turno en horas, contemplando los que cruzan la medianoche.
-- Ojo con la aritmética de TIME: en PostgreSQL da la vuelta en 24 horas, así
-- que TIME '06:00' + INTERVAL '24 hours' vuelve a ser 06:00. Por eso la
-- cuenta se hace en segundos y se suma el día entero a mano cuando el turno
-- cruza la medianoche.
CREATE OR REPLACE FUNCTION public.shift_duration_hours(p_starts TIME, p_ends TIME)
RETURNS NUMERIC
LANGUAGE sql IMMUTABLE
SET search_path = ''
AS $fn$
  SELECT ROUND(
    (
      EXTRACT(EPOCH FROM p_ends) - EXTRACT(EPOCH FROM p_starts)
      + CASE WHEN p_ends > p_starts THEN 0 ELSE 86400 END
    )::NUMERIC / 3600.0, 2)
$fn$;

-- Revisa un turno contra los descansos mínimos. Devuelve NULL si cumple, o
-- el motivo del incumplimiento.
CREATE OR REPLACE FUNCTION public.rest_problem(p_company_id BIGINT, p_shift_type_id BIGINT)
RETURNS TEXT
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  v_turno public.shift_types;
  v_horas NUMERIC;
  v_pausa NUMERIC;
  v_semanal NUMERIC;
  v_francos INTEGER;
  v_exige BOOLEAN;
BEGIN
  SELECT COALESCE(weekly_days_off, 1), COALESCE(enforce_rest_limits, TRUE)
    INTO v_francos, v_exige
    FROM public.business_rules WHERE company_id = p_company_id;
  IF NOT COALESCE(v_exige, TRUE) THEN RETURN NULL; END IF;

  SELECT * INTO v_turno FROM public.shift_types WHERE id = p_shift_type_id;
  IF v_turno.id IS NULL THEN RETURN NULL; END IF;

  v_horas := public.shift_duration_hours(v_turno.starts_at, v_turno.ends_at);

  -- Pausa entre jornadas: lo que queda del día una vez cumplido el turno.
  v_pausa := 24 - v_horas;
  IF v_pausa < 12 THEN
    RETURN format(
      'El turno %s dura %s horas, así que entre una jornada y la siguiente quedan %s. El artículo 198 de la Ley 20.744 exige 12 horas.',
      v_turno.name, trim(to_char(v_horas, 'FM999990.99')), trim(to_char(v_pausa, 'FM999990.99')));
  END IF;

  -- Descanso semanal: los francos completos más el resto del último día.
  v_semanal := v_francos * 24 + v_pausa;
  IF v_semanal < 35 THEN
    RETURN format(
      'Con %s franco(s) por semana y el turno %s de %s horas, el descanso semanal queda en %s horas. El artículo 198 exige 35.',
      v_francos, v_turno.name, trim(to_char(v_horas, 'FM999990.99')),
      trim(to_char(v_semanal, 'FM999990.99')));
  END IF;

  RETURN NULL;
END;
$fn$;

-- Se verifica al asignar el horario, que es donde el turno se vuelve real
-- para una persona concreta.
CREATE OR REPLACE FUNCTION private.check_schedule_rest()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  v_problema TEXT;
BEGIN
  IF NEW.shift_type_id IS NULL THEN RETURN NEW; END IF;
  v_problema := public.rest_problem(NEW.company_id, NEW.shift_type_id);
  IF v_problema IS NOT NULL THEN
    RAISE EXCEPTION '%', v_problema;
  END IF;
  RETURN NEW;
END;
$fn$;

DROP TRIGGER IF EXISTS work_schedules_check_rest ON public.work_schedules;
CREATE TRIGGER work_schedules_check_rest
  BEFORE INSERT OR UPDATE ON public.work_schedules
  FOR EACH ROW EXECUTE FUNCTION private.check_schedule_rest();

-- ---------------------------------------------------------------------
-- 7. Feriado trabajado: recargo del 100 % (artículo 166)
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.holidays_worked(p_from DATE, p_to DATE)
RETURNS TABLE (
  employee_id BIGINT,
  employee_name VARCHAR,
  work_date DATE,
  holiday_name VARCHAR,
  clock_in_at TIMESTAMPTZ,
  clock_out_at TIMESTAMPTZ
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = ''
AS $fn$
BEGIN
  IF NOT private.is_staff() THEN
    RAISE EXCEPTION 'Solo la empresa o un encargado pueden consultar los feriados trabajados';
  END IF;
  RETURN QUERY
  SELECT a.employee_id, e.full_name, a.work_date, h.name, a.clock_in_at, a.clock_out_at
    FROM public.attendance_records a
    JOIN public.employees e ON e.id = a.employee_id
    JOIN public.public_holidays h
      ON h.holiday_date = a.work_date
     AND h.non_working
     AND (h.company_id IS NULL OR h.company_id = a.company_id)
   WHERE a.work_date BETWEEN p_from AND p_to
     AND a.clock_in_at IS NOT NULL
     AND a.employee_id IN (SELECT unnest(private.scoped_employee_ids()))
   ORDER BY a.work_date DESC, e.full_name;
END;
$fn$;

-- ---------------------------------------------------------------------
-- 8. Vacaciones proporcionales al egreso (artículo 156)
-- ---------------------------------------------------------------------
--
-- Al extinguirse el contrato, el trabajador tiene derecho a la indemnización
-- equivalente al descanso proporcional a la fracción del año trabajada.

CREATE OR REPLACE FUNCTION public.vacation_on_termination(
  p_employee_id BIGINT, p_end_date DATE DEFAULT NULL)
RETURNS TABLE (
  employee_id BIGINT,
  termination_date DATE,
  full_entitlement INTEGER,
  days_worked INTEGER,
  days_in_year INTEGER,
  proportional_days NUMERIC,
  already_taken INTEGER,
  pending_days NUMERIC
)
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  v_emp public.employees;
  v_fin DATE;
  v_anio INTEGER;
  v_desde DATE;
  v_dias INTEGER;
  v_total INTEGER;
  v_entitlement INTEGER;
  v_proporcional NUMERIC;
  v_tomados INTEGER;
BEGIN
  SELECT * INTO v_emp FROM public.employees WHERE id = p_employee_id;
  IF v_emp.id IS NULL THEN RETURN; END IF;
  IF v_emp.id IS DISTINCT FROM private.current_employee_id()
     AND NOT private.in_scope(p_employee_id) THEN
    RAISE EXCEPTION 'No podés consultar los datos de ese empleado';
  END IF;

  v_fin := COALESCE(p_end_date, private.today());
  v_anio := EXTRACT(YEAR FROM v_fin)::INTEGER;
  v_desde := GREATEST(v_emp.hire_date, make_date(v_anio, 1, 1));
  IF v_desde > v_fin THEN RETURN; END IF;

  v_dias := (v_fin - v_desde) + 1;
  v_total := (make_date(v_anio, 12, 31) - make_date(v_anio, 1, 1)) + 1;

  -- Los días que le habrían correspondido por el año entero, según su
  -- antigüedad y los tramos de la organización.
  v_entitlement := public.vacation_entitlement_days(p_employee_id, v_anio);

  v_proporcional := ROUND(v_entitlement::NUMERIC * v_dias / v_total, 2);

  SELECT COALESCE(SUM(r.requested_days), 0) INTO v_tomados
    FROM public.vacation_requests r
    JOIN public.vacation_periods p ON p.id = r.vacation_period_id
   WHERE r.employee_id = p_employee_id
     AND r.status = 'approved'
     AND p.period_code = v_anio::TEXT;

  RETURN QUERY SELECT
    p_employee_id, v_fin, v_entitlement, v_dias, v_total,
    v_proporcional, v_tomados,
    GREATEST(v_proporcional - v_tomados, 0);
END;
$fn$;

-- ---------------------------------------------------------------------
-- 9. Permisos
-- ---------------------------------------------------------------------

GRANT EXECUTE ON FUNCTION public.cuil_valido(TEXT) TO authenticated, anon;
GRANT EXECUTE ON FUNCTION private.vacation_employer_notice() TO authenticated;
GRANT EXECUTE ON FUNCTION public.vacation_outside_season(DATE, DATE) TO authenticated;
GRANT EXECUTE ON FUNCTION public.shift_duration_hours(TIME, TIME) TO authenticated;
GRANT EXECUTE ON FUNCTION public.rest_problem(BIGINT, BIGINT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.holidays_worked(DATE, DATE) TO authenticated;
GRANT EXECUTE ON FUNCTION public.vacation_on_termination(BIGINT, DATE) TO authenticated;

-- ---------------------------------------------------------------------
-- 10. Aviso: datos que no cumplen las validaciones nuevas
-- ---------------------------------------------------------------------

DO $aviso$
DECLARE
  v_cuil INTEGER;
  v_cuit INTEGER;
  v_admin INTEGER;
  v_turnos INTEGER;
  r RECORD;
BEGIN
  SELECT count(*) INTO v_cuil FROM public.employees WHERE NOT public.cuil_valido(cuil);
  SELECT count(*) INTO v_cuit FROM public.companies
   WHERE tax_id IS NOT NULL AND NOT public.cuil_valido(tax_id);
  SELECT count(*) INTO v_admin FROM public.system_admins
   WHERE cuil IS NOT NULL AND NOT public.cuil_valido(cuil);

  SELECT count(*) INTO v_turnos
    FROM public.shift_types s
   WHERE s.is_active
     AND public.rest_problem(s.company_id, s.id) IS NOT NULL;

  RAISE NOTICE '--------------------------------------------------------';
  IF v_cuil = 0 AND v_cuit = 0 AND v_admin = 0 AND v_turnos = 0 THEN
    RAISE NOTICE 'Los datos existentes cumplen todas las validaciones nuevas.';
  ELSE
    RAISE NOTICE 'Hay datos cargados que no cumplen las validaciones nuevas.';
    RAISE NOTICE 'Las validaciones ya rigen para todo lo que se cargue de ahora';
    RAISE NOTICE 'en adelante; lo que sigue es lo que quedó de antes.';
    RAISE NOTICE '';
    IF v_cuil > 0 THEN
      RAISE NOTICE '  % empleado(s) con un CUIL de dígito verificador inválido:', v_cuil;
      FOR r IN SELECT e.employee_number, e.full_name, e.cuil
                 FROM public.employees e
                WHERE NOT public.cuil_valido(e.cuil) ORDER BY e.employee_number LIMIT 20
      LOOP
        RAISE NOTICE '    legajo % · % · %', r.employee_number, r.full_name, r.cuil;
      END LOOP;
      RAISE NOTICE '    Esas personas no van a poder ingresar hasta que se corrija.';
    END IF;
    IF v_cuit > 0 THEN
      RAISE NOTICE '  % empresa(s) con un CUIT inválido.', v_cuit;
    END IF;
    IF v_admin > 0 THEN
      RAISE NOTICE '  % administrador(es) con un CUIL inválido.', v_admin;
    END IF;
    IF v_turnos > 0 THEN
      RAISE NOTICE '  % tipo(s) de turno que no respetan los descansos mínimos:', v_turnos;
      FOR r IN SELECT s.company_id, s.name, public.rest_problem(s.company_id, s.id) AS motivo
                 FROM public.shift_types s
                WHERE s.is_active AND public.rest_problem(s.company_id, s.id) IS NOT NULL
                LIMIT 10
      LOOP
        RAISE NOTICE '    %', r.motivo;
      END LOOP;
      RAISE NOTICE '    No se van a poder asignar horarios con esos turnos.';
      RAISE NOTICE '    Si la actividad tiene un régimen de jornada propio:';
      RAISE NOTICE '    UPDATE public.business_rules SET enforce_rest_limits = FALSE WHERE company_id = <id>;';
    END IF;
    RAISE NOTICE '';
    RAISE NOTICE 'Cuando esté todo corregido, podés exigirlo también para atrás:';
    RAISE NOTICE '  ALTER TABLE public.employees VALIDATE CONSTRAINT employees_cuil_digito_check;';
    RAISE NOTICE '  ALTER TABLE public.companies VALIDATE CONSTRAINT companies_tax_id_digito_check;';
    RAISE NOTICE '  ALTER TABLE public.system_admins VALIDATE CONSTRAINT system_admins_cuil_digito_check;';
  END IF;
  RAISE NOTICE '--------------------------------------------------------';
END
$aviso$;

COMMIT;
