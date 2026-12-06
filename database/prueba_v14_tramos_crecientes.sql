-- Prueba de actualizacion_v14_tramos_crecientes.sql. No deja cambios: termina en ROLLBACK.
-- Usa la primera empresa. Si algo falla, el SQL Editor muestra el ASSERT correspondiente.

BEGIN;

CREATE FUNCTION pg_temp.espera_error(p_sql TEXT, p_mensaje TEXT) RETURNS VOID
LANGUAGE plpgsql AS $$
DECLARE
  v_error TEXT;
BEGIN
  BEGIN
    EXECUTE p_sql;
  EXCEPTION WHEN raise_exception THEN
    GET STACKED DIAGNOSTICS v_error = MESSAGE_TEXT;
    ASSERT v_error = p_mensaje, format('%s → %s (esperado: %s)', p_sql, v_error, p_mensaje);
    RETURN;
  END;
  RAISE EXCEPTION 'No rechazó: %', p_sql USING ERRCODE = 'assert_failure';
END;
$$;

-- Punto de partida conocido: la escala legal exacta en la primera empresa
ALTER TABLE public.vacation_entitlement_ranges DISABLE TRIGGER vacation_ranges_legal;
DELETE FROM public.vacation_entitlement_ranges
 WHERE company_id = (SELECT min(id) FROM public.companies) AND seniority_months_from > 240;
UPDATE public.vacation_entitlement_ranges
   SET entitlement_days = CASE seniority_months_from WHEN 0 THEN 14 WHEN 60 THEN 21 WHEN 120 THEN 28 ELSE 35 END,
       seniority_months_to = CASE seniority_months_from WHEN 240 THEN 300 ELSE seniority_months_to END
 WHERE company_id = (SELECT min(id) FROM public.companies);
ALTER TABLE public.vacation_entitlement_ranges ENABLE TRIGGER vacation_ranges_legal;

DO $prueba$
DECLARE
  c BIGINT := (SELECT min(id) FROM public.companies);
BEGIN
  -- Ninguna empresa quedó con días desordenados
  ASSERT NOT EXISTS (
    SELECT 1 FROM (
      SELECT entitlement_days,
             lag(entitlement_days) OVER (PARTITION BY company_id ORDER BY seniority_months_from) AS anterior
        FROM public.vacation_entitlement_ranges) t
     WHERE t.entitlement_days <= t.anterior
  ), 'hay tramos con días desordenados';

  PERFORM pg_temp.espera_error(format($$UPDATE public.vacation_entitlement_ranges SET entitlement_days = 21 WHERE company_id = %s AND seniority_months_from = 0$$, c),
    'Cada tramo debe tener menos días que el siguiente: este puede tener hasta 20 días.');
  PERFORM pg_temp.espera_error(format($$UPDATE public.vacation_entitlement_ranges SET entitlement_days = 30 WHERE company_id = %s AND seniority_months_from = 60$$, c),
    'Cada tramo debe tener menos días que el siguiente: este puede tener hasta 27 días.');
  PERFORM pg_temp.espera_error(format($$INSERT INTO public.vacation_entitlement_ranges (company_id, seniority_months_from, seniority_months_to, entitlement_days) VALUES (%s, 300, NULL, 35)$$, c),
    'Cada tramo debe tener más días que el anterior: este necesita al menos 36 días.');

  -- Subir de atrás para adelante, como lo hace lib/api.js: pasa
  INSERT INTO public.vacation_entitlement_ranges (company_id, seniority_months_from, seniority_months_to, entitlement_days)
  VALUES (c, 300, NULL, 42);
  UPDATE public.vacation_entitlement_ranges SET entitlement_days = 40 WHERE company_id = c AND seniority_months_from = 240;
  UPDATE public.vacation_entitlement_ranges SET entitlement_days = 30 WHERE company_id = c AND seniority_months_from = 120;

  RAISE NOTICE 'Prueba v14: todo OK';
END
$prueba$;

ROLLBACK;
