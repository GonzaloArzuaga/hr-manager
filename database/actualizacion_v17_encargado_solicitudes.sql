-- =====================================================================
-- HR Manager · actualización v17: el Encargado usa sus propios módulos
-- =====================================================================
--
-- Requiere la actualización v16 aplicada.
--
-- El Encargado tiene legajo y, desde la v16, el grupo Mis Datos con sus
-- propios horarios, francos, vacaciones y sueldos. Pero las funciones que
-- registran una solicitud o un fichaje propio exigían que el rol de la cuenta
-- fuera 'employee', y el suyo es 'manager': no podía solicitar francos ni
-- vacaciones ni fichar.
--
-- El control pasa a ser tener legajo, que es lo que realmente distingue al
-- personal de la cuenta Empresa y del administrador del sistema.
--
--   · submit_days_off_request   la solicitud de francos
--   · submit_vacation_request   la solicitud de vacaciones
--   · clock_in                  el fichaje de entrada
--   · check_attendance_record   el permiso de fichaje propio de la empresa,
--                               que ahora se mide sobre el legajo del
--                               registro y no sobre el rol de la cuenta
--   · notify_vacation           avisaba «Te asignaron vacaciones» al propio
--                               Encargado en lugar de notificar a la Empresa
--
-- No cambia quién resuelve esas solicitudes: la v16 ya dejó la resolución de
-- las de un encargado en manos de la cuenta Empresa.
-- =====================================================================

BEGIN;

CREATE OR REPLACE FUNCTION public.submit_days_off_request(
  p_dates DATE[],
  p_reason TEXT,
  p_category VARCHAR DEFAULT 'ordinary'
)
RETURNS public.days_off_requests
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  v_acc public.user_accounts;
  v_rules public.business_rules;
  v_req public.days_off_requests;
  v_date DATE;
  v_notice INTEGER;
  v_week_count INTEGER;
  v_new_in_week INTEGER;
BEGIN
  v_acc := private.current_account();
  -- Lo puede hacer cualquier cuenta con legajo: el Empleado y también el
  -- Encargado, que presenta sus propias solicitudes desde Mis Datos. La cuenta
  -- Empresa y el administrador del sistema no tienen legajo asociado.
  IF v_acc.id IS NULL OR v_acc.employee_id IS NULL THEN
    RAISE EXCEPTION 'Solo el personal con legajo puede solicitar francos';
  END IF;
  IF p_dates IS NULL OR array_length(p_dates, 1) IS NULL THEN
    RAISE EXCEPTION 'Indicá al menos una fecha';
  END IF;
  IF p_reason IS NULL OR btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'Indicá el motivo de la solicitud';
  END IF;

  SELECT * INTO v_rules FROM public.business_rules WHERE company_id = v_acc.company_id;
  -- Nunca menos de un día: el franco se pide desde mañana en adelante.
  v_notice := GREATEST(COALESCE(v_rules.days_off_notice, 1), 1);

  FOREACH v_date IN ARRAY p_dates LOOP
    IF v_date - private.today() < v_notice THEN
      RAISE EXCEPTION 'La fecha % no respeta el aviso previo de % día(s). La primera fecha posible es %.',
        to_char(v_date, 'DD/MM/YYYY'), v_notice,
        to_char(private.today() + v_notice, 'DD/MM/YYYY');
    END IF;

    IF EXISTS (
      SELECT 1 FROM public.days_off_request_dates d
      JOIN public.days_off_requests r ON r.id = d.request_id
      WHERE r.employee_id = v_acc.employee_id AND r.status IN ('pending', 'approved')
        AND d.requested_date = v_date
    ) THEN
      RAISE EXCEPTION 'Ya tenés un franco solicitado o aprobado para el %', to_char(v_date, 'DD/MM/YYYY');
    END IF;

    SELECT count(*) INTO v_week_count
    FROM public.days_off_request_dates d
    JOIN public.days_off_requests r ON r.id = d.request_id
    WHERE r.employee_id = v_acc.employee_id
      AND r.status IN ('pending', 'approved')
      AND date_trunc('week', d.requested_date) = date_trunc('week', v_date);

    SELECT count(*) INTO v_new_in_week
    FROM unnest(p_dates) x
    WHERE date_trunc('week', x) = date_trunc('week', v_date);

    IF v_week_count + v_new_in_week > v_rules.weekly_days_off THEN
      RAISE EXCEPTION 'La semana del % supera el máximo de % francos por semana',
        to_char(v_date, 'DD/MM/YYYY'), v_rules.weekly_days_off;
    END IF;
  END LOOP;

  -- Toda solicitud nace pendiente: ya no existe la aprobación automática.
  INSERT INTO public.days_off_requests (
    company_id, employee_id, submitted_by_user_id, request_type, category, reason, status
  ) VALUES (
    v_acc.company_id, v_acc.employee_id, v_acc.id,
    CASE WHEN array_length(p_dates, 1) = 1 THEN 'individual' ELSE 'grouped' END,
    p_category, p_reason, 'pending'
  ) RETURNING * INTO v_req;

  INSERT INTO public.days_off_request_dates (company_id, request_id, requested_date, notice_days)
  SELECT v_acc.company_id, v_req.id, d, (d - private.today())::SMALLINT
  FROM unnest(p_dates) AS d;

  RETURN v_req;
END;
$fn$;

CREATE OR REPLACE FUNCTION public.submit_vacation_request(p_start DATE, p_end DATE, p_period_year INTEGER DEFAULT NULL)
RETURNS public.vacation_requests
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  v_acc public.user_accounts := private.current_account();
BEGIN
  -- Lo puede hacer cualquier cuenta con legajo: el Empleado y también el
  -- Encargado, que presenta sus propias solicitudes desde Mis Datos. La cuenta
  -- Empresa y el administrador del sistema no tienen legajo asociado.
  IF v_acc.id IS NULL OR v_acc.employee_id IS NULL THEN
    RAISE EXCEPTION 'Solo el personal con legajo puede solicitar vacaciones';
  END IF;
  RETURN private.register_vacation(v_acc, v_acc.employee_id, p_start, p_end, p_period_year, FALSE);
END;
$fn$;

CREATE OR REPLACE FUNCTION public.clock_in()
RETURNS public.attendance_records
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_acc public.user_accounts := private.current_account();
  v_sched public.work_schedules;
  v_now_local TIME := (now() AT TIME ZONE 'America/Argentina/Buenos_Aires')::TIME;
  v_rec public.attendance_records;
BEGIN
  -- Lo puede hacer cualquier cuenta con legajo: el Empleado y también el
  -- Encargado, que presenta sus propias solicitudes desde Mis Datos. La cuenta
  -- Empresa y el administrador del sistema no tienen legajo asociado.
  IF v_acc.id IS NULL OR v_acc.employee_id IS NULL THEN
    RAISE EXCEPTION 'Solo el personal con legajo puede fichar';
  END IF;

  SELECT * INTO v_sched FROM public.work_schedules
  WHERE employee_id = v_acc.employee_id
    AND week_start_date = date_trunc('week', private.today())::DATE
    AND status = 'confirmed';

  INSERT INTO public.attendance_records (company_id, employee_id, work_schedule_id, work_date, clock_in_at, status)
  VALUES (
    v_acc.company_id, v_acc.employee_id, v_sched.id, private.today(), CURRENT_TIMESTAMP,
    CASE WHEN v_sched.id IS NOT NULL AND v_now_local > v_sched.starts_at_snapshot + INTERVAL '10 minutes' THEN 'late' ELSE 'present' END
  ) RETURNING * INTO v_rec;

  RETURN v_rec;
EXCEPTION WHEN unique_violation THEN
  RAISE EXCEPTION 'Ya registraste tu entrada de hoy';
END;
$$;

CREATE OR REPLACE FUNCTION private.check_attendance_record()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_acc public.user_accounts := private.current_account();
BEGIN
  -- Quien ficha su propia asistencia solo puede hacerlo si la empresa lo
  -- permite. Vale para el Empleado y para el Encargado sobre su propio
  -- legajo; registrar la asistencia de otro es gestión y no depende de eso.
  IF v_acc.id IS NOT NULL AND v_acc.employee_id IS NOT NULL
     AND NEW.employee_id = v_acc.employee_id AND NOT COALESCE(
       (SELECT b.employee_self_clock_in FROM public.business_rules b WHERE b.company_id = NEW.company_id),
       TRUE) THEN
    RAISE EXCEPTION 'Tu empresa no tiene habilitado el fichaje desde el panel del empleado. Pedile al empleador que lo registre.';
  END IF;

  -- Con vacaciones, franco o licencia no se computa tardanza
  IF NEW.status = 'late' AND private.is_justified_day(NEW.employee_id, NEW.work_date) THEN
    NEW.status := 'present';
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION private.notify_vacation()
RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_name TEXT := private.employee_name(NEW.employee_id);
  v_range TEXT := 'del ' || private.short_date(NEW.start_date) || ' al ' || private.short_date(NEW.end_date)
    || ' (' || NEW.requested_days || ' días)';
  v_by_staff BOOLEAN;
BEGIN
  -- Es una asignación cuando la carga alguien de gestión para otra persona.
  -- El Encargado tiene legajo y pide sus propias vacaciones desde Mis Datos:
  -- esa carga es una solicitud, no una asignación.
  SELECT role IN ('company', 'manager') AND employee_id IS DISTINCT FROM NEW.employee_id
    INTO v_by_staff
    FROM public.user_accounts WHERE id = NEW.submitted_by_user_id;

  IF TG_OP = 'INSERT' THEN
    IF v_by_staff THEN
      PERFORM private.notify_employee(NEW.company_id, NEW.employee_id, 'vacation_assigned',
        'Te asignaron vacaciones', 'Período ' || v_range || '.', '/empleado/vacaciones');
    ELSIF NEW.status = 'pending' THEN
      PERFORM private.notify_supervisors(NEW.company_id, NEW.employee_id, 'vacation_requested',
        'Nueva solicitud de vacaciones', v_name || ' pidió vacaciones ' || v_range || '.',
        '/empleador/vacaciones');
    ELSIF NEW.status = 'approved' THEN
      PERFORM private.notify_supervisors(NEW.company_id, NEW.employee_id, 'vacation_auto_approved',
        'Vacaciones aprobadas automáticamente', v_name || ' se tomará vacaciones ' || v_range || '.',
        '/empleador/vacaciones');
    END IF;
  ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
    IF OLD.status = 'pending' AND NEW.status IN ('approved', 'rejected') THEN
      PERFORM private.notify_employee(NEW.company_id, NEW.employee_id,
        'vacation_' || NEW.status,
        CASE WHEN NEW.status = 'approved' THEN 'Tus vacaciones fueron aprobadas'
             ELSE 'Tu solicitud de vacaciones fue rechazada' END,
        'Período ' || v_range || '.' || COALESCE(' Motivo: ' || NULLIF(btrim(NEW.resolution_note), ''), ''),
        '/empleado/vacaciones');
    ELSIF NEW.status = 'cancelled' THEN
      PERFORM private.notify_supervisors(NEW.company_id, NEW.employee_id, 'vacation_cancelled',
        'Solicitud de vacaciones cancelada', v_name || ' canceló su pedido ' || v_range || '.',
        '/empleador/vacaciones');
    END IF;
  END IF;
  RETURN NULL;
END;
$$;

COMMIT;
