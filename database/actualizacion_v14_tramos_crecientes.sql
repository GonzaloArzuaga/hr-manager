-- =====================================================================
-- HR Manager · actualización v14: días de vacaciones crecientes por tramo
-- =====================================================================
--
-- Requiere la actualización v13 aplicada.
--
-- Los días crecen con la antigüedad: hasta 5 años < de 5 a 10 < de 10 a 20
-- < más de 20 < los tramos propios que la empresa agregue después, en orden.
-- Cada tramo debe tener más días que el anterior y menos que el siguiente.
--
-- Las empresas con días desordenados se corrigen subiendo cada tramo a un
-- día más que el anterior cuando hace falta (nunca se bajan días).
-- =====================================================================

BEGIN;

ALTER TABLE public.vacation_entitlement_ranges DISABLE TRIGGER vacation_ranges_legal;

DO $migracion$
DECLARE
  r      RECORD;
  v_comp BIGINT;
  v_prev INTEGER;
BEGIN
  FOR r IN
    SELECT id, company_id, entitlement_days
      FROM public.vacation_entitlement_ranges
     ORDER BY company_id, seniority_months_from
  LOOP
    IF v_comp IS DISTINCT FROM r.company_id THEN
      v_comp := r.company_id;
      v_prev := 0;
    END IF;
    IF r.entitlement_days <= v_prev THEN
      UPDATE public.vacation_entitlement_ranges SET entitlement_days = v_prev + 1 WHERE id = r.id;
      v_prev := v_prev + 1;
    ELSE
      v_prev := r.entitlement_days;
    END IF;
  END LOOP;
END
$migracion$;

ALTER TABLE public.vacation_entitlement_ranges ENABLE TRIGGER vacation_ranges_legal;

CREATE OR REPLACE FUNCTION private.check_vacation_range()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $fn$
DECLARE
  v_to   INTEGER;
  v_min  INTEGER;
  v_prev INTEGER;
  v_next INTEGER;
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.seniority_months_from <= 240 THEN
      RAISE EXCEPTION 'Los tramos del artículo 150 de la Ley 20.744 no se pueden eliminar.';
    END IF;
    RETURN OLD;
  END IF;

  IF TG_OP = 'UPDATE'
     AND NEW.seniority_months_from <> OLD.seniority_months_from
     AND LEAST(OLD.seniority_months_from, NEW.seniority_months_from) <= 240 THEN
    RAISE EXCEPTION 'El inicio de un tramo del artículo 150 de la Ley 20.744 no se puede cambiar.';
  END IF;

  SELECT l.m_to, l.min_days INTO v_to, v_min
    FROM (VALUES (0, 60, 14), (60, 120, 21), (120, 240, 28), (240, NULL, 35))
         AS l(m_from, m_to, min_days)
   WHERE l.m_from = NEW.seniority_months_from;

  IF v_min IS NULL THEN
    IF NEW.seniority_months_from <= 240 THEN
      RAISE EXCEPTION 'Los tramos propios de la empresa empiezan después de los 20 años (240 meses).';
    END IF;
    v_min := 35;
  ELSIF v_to IS NOT NULL AND NEW.seniority_months_to IS DISTINCT FROM v_to THEN
    RAISE EXCEPTION 'El tramo del artículo 150 que empieza a los % meses termina a los % meses.',
      NEW.seniority_months_from, v_to;
  END IF;

  IF NEW.entitlement_days < v_min THEN
    RAISE EXCEPTION 'Este tramo debe tener al menos % días corridos (artículo 150 de la Ley 20.744).', v_min;
  END IF;

  -- Los días crecen con la antigüedad
  SELECT max(r.entitlement_days) INTO v_prev
    FROM public.vacation_entitlement_ranges r
   WHERE r.company_id = NEW.company_id
     AND r.seniority_months_from < NEW.seniority_months_from
     AND r.id IS DISTINCT FROM NEW.id;
  IF NEW.entitlement_days <= v_prev THEN
    RAISE EXCEPTION 'Cada tramo debe tener más días que el anterior: este necesita al menos % días.', v_prev + 1;
  END IF;

  SELECT min(r.entitlement_days) INTO v_next
    FROM public.vacation_entitlement_ranges r
   WHERE r.company_id = NEW.company_id
     AND r.seniority_months_from > NEW.seniority_months_from
     AND r.id IS DISTINCT FROM NEW.id;
  IF NEW.entitlement_days >= v_next THEN
    RAISE EXCEPTION 'Cada tramo debe tener menos días que el siguiente: este puede tener hasta % días.', v_next - 1;
  END IF;

  RETURN NEW;
END;
$fn$;

COMMIT;
