-- =====================================================================
-- Verificación funcional de la actualización v7
-- =====================================================================
-- Requiere el schema, las actualizaciones v4 a v7 y los datos de prueba.
-- Corre entero dentro de una transacción que termina en ROLLBACK: no deja
-- datos ni toca el calendario de feriados que ya tengas cargado.
--
--   psql -d <base> -f prueba_v7_validaciones.sql
-- =====================================================================

BEGIN;

CREATE OR REPLACE FUNCTION pg_temp.verificar(p_titulo TEXT, p_ok BOOLEAN, p_detalle TEXT DEFAULT NULL)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
  IF p_ok THEN
    RAISE NOTICE 'OK     %', rpad(p_titulo, 54);
  ELSE
    RAISE NOTICE 'FALLA  % -> %', rpad(p_titulo, 54), COALESCE(p_detalle, 'sin detalle');
  END IF;
END $$;

CREATE OR REPLACE FUNCTION pg_temp.probar(p_titulo TEXT, p_sql TEXT, p_debe_fallar BOOLEAN)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
  BEGIN
    EXECUTE p_sql;
    PERFORM pg_temp.verificar(p_titulo, NOT p_debe_fallar, 'se permitió y debía rechazarse');
  EXCEPTION WHEN OTHERS THEN
    PERFORM pg_temp.verificar(p_titulo, p_debe_fallar, left(SQLERRM, 60));
  END;
END $$;

-- ---------------------------------------------------------------------
-- 1. Dígito verificador del CUIL
-- ---------------------------------------------------------------------
DO $$
BEGIN
  RAISE NOTICE '--- 1. Dígito verificador ---';
  PERFORM pg_temp.verificar('CUIL válido de persona', public.cuil_valido('20301112220'));
  PERFORM pg_temp.verificar('CUIT válido de empresa', public.cuil_valido('30712345671'));
  PERFORM pg_temp.verificar('CUIL válido con prefijo 27', public.cuil_valido('27284559016'));
  PERFORM pg_temp.verificar('un dígito cambiado se rechaza', NOT public.cuil_valido('20301112221'));
  PERFORM pg_temp.verificar('diez dígitos se rechaza', NOT public.cuil_valido('2030111222'));
  PERFORM pg_temp.verificar('con guiones se rechaza', NOT public.cuil_valido('20-30111222-0'));
  PERFORM pg_temp.verificar('texto vacío se rechaza', NOT public.cuil_valido(''));
  PERFORM pg_temp.verificar('nulo se rechaza', NOT public.cuil_valido(NULL));
END $$;

DO $$
DECLARE v_id BIGINT;
BEGIN
  SELECT id INTO v_id FROM public.employees ORDER BY id LIMIT 1;
  IF v_id IS NULL THEN RETURN; END IF;
  PERFORM pg_temp.probar('no se puede guardar un empleado con CUIL inválido',
    format('UPDATE public.employees SET cuil = %L WHERE id = %s', '20301112221', v_id), TRUE);
  PERFORM pg_temp.probar('sí se puede con un CUIL válido',
    format('UPDATE public.employees SET cuil = %L WHERE id = %s', '20356781237', v_id), FALSE);
END $$;

-- ---------------------------------------------------------------------
-- 2. Un feriado no es una ausencia
-- ---------------------------------------------------------------------
DO $$
DECLARE
  v_emp BIGINT; v_company BIGINT; v_admin UUID; v_fecha DATE;
BEGIN
  RAISE NOTICE '--- 2. El feriado no cuenta como ausencia ---';
  SELECT id, company_id INTO v_emp, v_company FROM public.employees ORDER BY id LIMIT 1;
  IF v_emp IS NULL THEN RAISE NOTICE 'OMITIDO  no hay empleados'; RETURN; END IF;

  v_fecha := private.today() + 200;
  PERFORM pg_temp.verificar('antes de cargar el feriado, el día no está justificado',
    NOT private.is_justified_day(v_emp, v_fecha));

  INSERT INTO public.public_holidays (company_id, holiday_date, name, kind, non_working, source)
  VALUES (NULL, v_fecha, 'Feriado de prueba', 'inamovible', TRUE, 'manual');

  PERFORM pg_temp.verificar('con el feriado cargado, el día queda justificado',
    private.is_justified_day(v_emp, v_fecha));

  UPDATE public.public_holidays SET non_working = FALSE WHERE holiday_date = v_fecha;
  PERFORM pg_temp.verificar('un día no laborable no justifica la ausencia',
    NOT private.is_justified_day(v_emp, v_fecha));
END $$;

-- ---------------------------------------------------------------------
-- 3. Mínimo de un franco por semana
-- ---------------------------------------------------------------------
DO $$
BEGIN
  RAISE NOTICE '--- 3. Francos por semana ---';
  PERFORM pg_temp.probar('no se pueden configurar cero francos',
    'UPDATE public.business_rules SET weekly_days_off = 0', TRUE);
  PERFORM pg_temp.probar('uno sí se puede',
    'UPDATE public.business_rules SET weekly_days_off = 1', FALSE);
  PERFORM pg_temp.probar('dos también',
    'UPDATE public.business_rules SET weekly_days_off = 2', FALSE);
END $$;

-- ---------------------------------------------------------------------
-- 4. Vacaciones en tramos de siete días (artículo 154)
-- ---------------------------------------------------------------------
DO $$
DECLARE
  v_emp BIGINT; v_auth_e UUID; hoy DATE; v_saldo INTEGER; v_empresa BIGINT; v_anio INTEGER;
BEGIN
  RAISE NOTICE '--- 4. Fraccionamiento de las vacaciones ---';
  SELECT company_id INTO v_empresa FROM public.user_accounts WHERE role = 'company' LIMIT 1;
  SELECT ua.auth_user_id, ua.employee_id INTO v_auth_e, v_emp
    FROM public.user_accounts ua
   WHERE ua.role = 'employee' AND ua.employee_id IS NOT NULL
     AND ua.company_id = v_empresa
   ORDER BY ua.id LIMIT 1;
  IF v_emp IS NULL THEN
    RAISE NOTICE 'OMITIDO  no hay ninguna cuenta de empleado en esta organización';
    RETURN;
  END IF;

  hoy := private.today();
  DELETE FROM public.vacation_requests;
  DELETE FROM public.vacation_periods;
  UPDATE public.employees
     SET birth_date = '1985-01-01', hire_date = '2015-01-05', cuil = '20356781237'
   WHERE id = v_emp;
  UPDATE public.business_rules
     SET vacation_extra_notice = 0, vacation_min_block = 7, weekly_days_off = 2;

  PERFORM set_config('request.jwt.claim.sub', v_auth_e::text, false);

  -- Todas las solicitudes se imputan al mismo período: si no, al cruzar el
  -- 31 de diciembre cada una tomaría un saldo distinto y la prueba no
  -- mediría lo que dice medir.
  v_anio := EXTRACT(YEAR FROM hoy + 20)::INTEGER;

  PERFORM pg_temp.probar('un tramo de 5 días se rechaza',
    format('SELECT public.submit_vacation_request(%L,%L,%s)', hoy + 20, hoy + 24, v_anio), TRUE);
  PERFORM pg_temp.probar('un tramo de 7 días se acepta',
    format('SELECT public.submit_vacation_request(%L,%L,%s)', hoy + 20, hoy + 26, v_anio), FALSE);

  SELECT p.entitled_days - COALESCE(SUM(r.requested_days), 0) INTO v_saldo
    FROM public.vacation_periods p
    LEFT JOIN public.vacation_requests r
      ON r.vacation_period_id = p.id AND r.status IN ('pending','approved')
   WHERE p.employee_id = v_emp AND p.period_code = v_anio::TEXT
   GROUP BY p.entitled_days;
  RAISE NOTICE '       saldo restante en el período %: % días', v_anio, v_saldo;

  -- Dejar menos de siete días sueltos tiene que rechazarse
  PERFORM pg_temp.probar('no se puede dejar un resto menor al tramo mínimo',
    format('SELECT public.submit_vacation_request(%L,%L,%s)',
           hoy + 60, hoy + 60 + (v_saldo - 3) - 1, v_anio), TRUE);

  -- Pedir el saldo completo siempre se puede
  PERFORM pg_temp.probar('el saldo completo se acepta aunque no sea múltiplo',
    format('SELECT public.submit_vacation_request(%L,%L,%s)',
           hoy + 90, hoy + 90 + v_saldo - 1, v_anio), FALSE);
END $$;

-- ---------------------------------------------------------------------
-- 5. Aviso del empleador y época de otorgamiento (artículo 154)
-- ---------------------------------------------------------------------
DO $$
DECLARE v_emp BIGINT; v_auth_c UUID; hoy DATE; v_empresa BIGINT;
BEGIN
  RAISE NOTICE '--- 5. Aviso de treinta días y época ---';
  SELECT auth_user_id, company_id INTO v_auth_c, v_empresa
    FROM public.user_accounts WHERE role = 'company' LIMIT 1;
  SELECT ua.employee_id INTO v_emp FROM public.user_accounts ua
   WHERE ua.role = 'employee' AND ua.employee_id IS NOT NULL AND ua.company_id = v_empresa
   ORDER BY ua.id LIMIT 1;
  IF v_emp IS NULL THEN RAISE NOTICE 'OMITIDO  no hay cuenta de empleado'; RETURN; END IF;

  hoy := private.today();
  DELETE FROM public.vacation_requests;
  DELETE FROM public.vacation_periods;
  PERFORM set_config('request.jwt.claim.sub', v_auth_c::text, false);

  PERFORM pg_temp.probar('la empresa no puede asignar con 20 días de aviso',
    format('SELECT public.assign_vacation(%s,%L,%L)', v_emp, hoy + 20, hoy + 26), TRUE);
  PERFORM pg_temp.probar('con 30 días sí puede',
    format('SELECT public.assign_vacation(%s,%L,%L)', v_emp, hoy + 30, hoy + 36), FALSE);

  PERFORM pg_temp.verificar('julio queda fuera de la época de otorgamiento',
    public.vacation_outside_season('2027-07-05', '2027-07-11'));
  PERFORM pg_temp.verificar('enero está dentro de la época',
    NOT public.vacation_outside_season('2027-01-11', '2027-01-17'));
  PERFORM pg_temp.verificar('noviembre está dentro de la época',
    NOT public.vacation_outside_season('2027-11-08', '2027-11-14'));
END $$;

-- ---------------------------------------------------------------------
-- 6. Descansos mínimos del artículo 198
-- ---------------------------------------------------------------------
DO $$
DECLARE
  v_empresa BIGINT; v_turno BIGINT; v_largo BIGINT; v_problema TEXT;
BEGIN
  RAISE NOTICE '--- 6. Descansos de 12 y 35 horas ---';
  SELECT company_id INTO v_empresa FROM public.business_rules LIMIT 1;
  UPDATE public.business_rules
     SET weekly_days_off = 2, enforce_rest_limits = TRUE WHERE company_id = v_empresa;

  PERFORM pg_temp.verificar('turno de 06:00 a 14:00 dura 8 horas',
    public.shift_duration_hours('06:00', '14:00') = 8);
  PERFORM pg_temp.verificar('turno nocturno de 22:00 a 06:00 dura 8 horas',
    public.shift_duration_hours('22:00', '06:00') = 8);

  INSERT INTO public.shift_types (company_id, code, name, starts_at, ends_at)
  VALUES (v_empresa, 'prueba-ok', 'Turno de prueba', '08:00', '16:00')
  RETURNING id INTO v_turno;
  PERFORM pg_temp.verificar('un turno de 8 horas no tiene problema',
    public.rest_problem(v_empresa, v_turno) IS NULL);

  INSERT INTO public.shift_types (company_id, code, name, starts_at, ends_at)
  VALUES (v_empresa, 'prueba-largo', 'Turno larguísimo', '06:00', '20:00')
  RETURNING id INTO v_largo;
  v_problema := public.rest_problem(v_empresa, v_largo);
  PERFORM pg_temp.verificar('un turno de 14 horas deja menos de 12 de pausa',
    v_problema IS NOT NULL, COALESCE(v_problema, 'no detectó problema'));

  -- Con un solo franco y un turno de 8 horas el descanso semanal alcanza
  UPDATE public.business_rules SET weekly_days_off = 1 WHERE company_id = v_empresa;
  PERFORM pg_temp.verificar('con 1 franco y turno de 8 horas el descanso semanal alcanza',
    public.rest_problem(v_empresa, v_turno) IS NULL);

  -- Se puede desactivar para las actividades con régimen propio
  UPDATE public.business_rules SET enforce_rest_limits = FALSE WHERE company_id = v_empresa;
  PERFORM pg_temp.verificar('desactivando la exigencia, el turno largo deja de dar problema',
    public.rest_problem(v_empresa, v_largo) IS NULL);
  UPDATE public.business_rules
     SET enforce_rest_limits = TRUE, weekly_days_off = 2 WHERE company_id = v_empresa;
END $$;

-- El horario no se puede asignar con un turno que incumple
DO $$
DECLARE
  v_empresa BIGINT; v_largo BIGINT; v_emp BIGINT; v_lunes DATE;
BEGIN
  SELECT company_id INTO v_empresa FROM public.business_rules LIMIT 1;
  SELECT id INTO v_largo FROM public.shift_types
   WHERE company_id = v_empresa AND code = 'prueba-largo';
  SELECT id INTO v_emp FROM public.employees WHERE company_id = v_empresa ORDER BY id LIMIT 1;
  IF v_largo IS NULL OR v_emp IS NULL THEN RETURN; END IF;
  v_lunes := date_trunc('week', private.today() + 60)::DATE;

  PERFORM pg_temp.probar('no se asigna un horario con un turno que incumple',
    format('INSERT INTO public.work_schedules (company_id, employee_id, shift_type_id, week_start_date, status, shift_name, starts_at, ends_at) VALUES (%s, %s, %s, %L, %L, %L, %L, %L)',
           v_empresa, v_emp, v_largo, v_lunes, 'confirmed', 'Turno larguísimo', '06:00', '20:00'), TRUE);
END $$;

-- ---------------------------------------------------------------------
-- 7. Feriado trabajado (artículo 166)
-- ---------------------------------------------------------------------
DO $$
DECLARE
  v_empresa BIGINT; v_emp BIGINT; v_fecha DATE; v_total INTEGER;
BEGIN
  RAISE NOTICE '--- 7. Feriados trabajados ---';
  PERFORM set_config('request.jwt.claim.sub',
    (SELECT auth_user_id::text FROM public.user_accounts WHERE role = 'company' LIMIT 1), false);
  SELECT company_id INTO v_empresa FROM public.user_accounts WHERE role = 'company' LIMIT 1;
  SELECT id INTO v_emp FROM public.employees WHERE company_id = v_empresa ORDER BY id LIMIT 1;
  IF v_emp IS NULL THEN RAISE NOTICE 'OMITIDO  no hay empleados'; RETURN; END IF;

  v_fecha := private.today() - 30;
  INSERT INTO public.public_holidays (company_id, holiday_date, name, kind, non_working, source)
  VALUES (NULL, v_fecha, 'Feriado trabajado de prueba', 'inamovible', TRUE, 'manual')
  ON CONFLICT DO NOTHING;

  INSERT INTO public.attendance_records
    (company_id, employee_id, work_date, clock_in_at, clock_out_at, status)
  VALUES (v_empresa, v_emp, v_fecha,
          (v_fecha + TIME '08:00') AT TIME ZONE 'America/Argentina/Buenos_Aires',
          (v_fecha + TIME '16:00') AT TIME ZONE 'America/Argentina/Buenos_Aires',
          'present')
  ON CONFLICT (company_id, employee_id, work_date) DO UPDATE
    SET clock_in_at = EXCLUDED.clock_in_at, clock_out_at = EXCLUDED.clock_out_at;

  SELECT count(*) INTO v_total
    FROM public.holidays_worked(v_fecha - 1, v_fecha + 1)
   WHERE employee_id = v_emp;
  PERFORM pg_temp.verificar('el fichaje en feriado aparece en el listado',
    v_total = 1, format('devolvió %s filas', v_total));
END $$;

-- ---------------------------------------------------------------------
-- 8. Vacaciones proporcionales al egreso (artículo 156)
-- ---------------------------------------------------------------------
DO $$
DECLARE
  v_emp BIGINT; r RECORD; v_anio INTEGER;
BEGIN
  RAISE NOTICE '--- 8. Proporcional al egreso ---';
  PERFORM set_config('request.jwt.claim.sub',
    (SELECT auth_user_id::text FROM public.user_accounts WHERE role = 'company' LIMIT 1), false);
  SELECT id INTO v_emp FROM public.employees
   WHERE company_id = (SELECT company_id FROM public.user_accounts WHERE role='company' LIMIT 1)
   ORDER BY id LIMIT 1;
  IF v_emp IS NULL THEN RAISE NOTICE 'OMITIDO  no hay empleados'; RETURN; END IF;

  v_anio := EXTRACT(YEAR FROM private.today())::INTEGER;
  DELETE FROM public.vacation_requests;
  DELETE FROM public.vacation_periods;
  UPDATE public.employees
     SET hire_date = '2015-01-05', birth_date = '1985-01-01' WHERE id = v_emp;

  -- Egreso a mitad de año: le corresponde aproximadamente la mitad
  SELECT * INTO r FROM public.vacation_on_termination(v_emp, make_date(v_anio, 6, 30));
  RAISE NOTICE '       egreso 30/06: le corresponderían % días por el año, trabajó % de % -> % proporcionales',
    r.full_entitlement, r.days_worked, r.days_in_year, r.proportional_days;
  PERFORM pg_temp.verificar('el proporcional de medio año ronda la mitad',
    r.proportional_days BETWEEN r.full_entitlement * 0.45 AND r.full_entitlement * 0.55,
    format('%s sobre %s', r.proportional_days, r.full_entitlement));

  -- Egreso el 31 de diciembre: le corresponde el total
  SELECT * INTO r FROM public.vacation_on_termination(v_emp, make_date(v_anio, 12, 31));
  PERFORM pg_temp.verificar('el proporcional del año entero es el total',
    r.proportional_days = r.full_entitlement,
    format('%s sobre %s', r.proportional_days, r.full_entitlement));
END $$;

ROLLBACK;
