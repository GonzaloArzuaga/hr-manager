-- =====================================================================
-- HR Manager · actualización v13: tramos legales de vacaciones fijos
-- =====================================================================
--
-- Requiere la actualización v12 aplicada.
--
-- El artículo 150 de la Ley 20.744 fija cuatro tramos de antigüedad que toda
-- empresa debe tener:
--
--   hasta 5 años (0-60 meses)           14 días como mínimo
--   más de 5 y hasta 10 (60-120)        21 días
--   más de 10 y hasta 20 (120-240)      28 días
--   más de 20 años (240 en adelante)    35 días
--
-- Desde acá esos tramos no se eliminan, sus límites no cambian y sus días
-- solo pueden subir. La empresa puede agregar tramos propios después de los
-- 240 meses (con 35 días como mínimo); el tramo de 240 se cierra donde
-- empieza el primero de ellos.
--
-- Las empresas existentes se ajustan: cada tramo legal toma los días que la
-- empresa ya daba en esa antigüedad, nunca menos que el mínimo legal, y se
-- conservan los tramos propios que empezaban después de los 240 meses.
-- =====================================================================

BEGIN;

CREATE TEMP TABLE tramos_nuevos ON COMMIT DROP AS
WITH legal(m_from, min_days) AS (
  VALUES (0, 14), (60, 21), (120, 28), (240, 35)
),
tramos AS (
  SELECT c.id AS company_id, l.m_from,
         GREATEST(l.min_days, COALESCE((
           SELECT r.entitlement_days
             FROM public.vacation_entitlement_ranges r
            WHERE r.company_id = c.id
              AND r.seniority_months_from <= l.m_from
              AND (r.seniority_months_to IS NULL OR r.seniority_months_to > l.m_from)
            ORDER BY r.seniority_months_from DESC
            LIMIT 1), 0)) AS days
    FROM public.companies c CROSS JOIN legal l
  UNION ALL
  SELECT r.company_id, r.seniority_months_from, GREATEST(35, r.entitlement_days)
    FROM public.vacation_entitlement_ranges r
   WHERE r.seniority_months_from > 240
)
SELECT company_id, m_from,
       LEAD(m_from) OVER (PARTITION BY company_id ORDER BY m_from) AS m_to,
       days
  FROM tramos;

DELETE FROM public.vacation_entitlement_ranges;
INSERT INTO public.vacation_entitlement_ranges
  (company_id, seniority_months_from, seniority_months_to, entitlement_days)
SELECT company_id, m_from, m_to, days FROM tramos_nuevos;

CREATE OR REPLACE FUNCTION private.check_vacation_range()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $fn$
DECLARE
  v_to  INTEGER;
  v_min INTEGER;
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

  RETURN NEW;
END;
$fn$;

DROP TRIGGER IF EXISTS vacation_ranges_legal ON public.vacation_entitlement_ranges;
CREATE TRIGGER vacation_ranges_legal
  BEFORE INSERT OR UPDATE OR DELETE ON public.vacation_entitlement_ranges
  FOR EACH ROW EXECUTE FUNCTION private.check_vacation_range();

COMMIT;
