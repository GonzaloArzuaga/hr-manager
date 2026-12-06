-- Prueba de actualizacion_v13_tramos_legales.sql. No deja cambios: termina en ROLLBACK.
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

DO $prueba$
DECLARE
  c BIGINT := (SELECT min(id) FROM public.companies);
BEGIN
  -- Toda empresa tiene los cuatro tramos legales con al menos los días mínimos
  ASSERT NOT EXISTS (
    SELECT 1
      FROM public.companies co
     CROSS JOIN (VALUES (0, 60, 14), (60, 120, 21), (120, 240, 28), (240, NULL, 35)) AS m(f, t, min_days)
     WHERE NOT EXISTS (
       SELECT 1 FROM public.vacation_entitlement_ranges r
        WHERE r.company_id = co.id
          AND r.seniority_months_from = m.f
          AND (m.t IS NULL OR r.seniority_months_to = m.t)
          AND r.entitlement_days >= m.min_days)
  ), 'falta un tramo legal';

  PERFORM pg_temp.espera_error(format($$DELETE FROM public.vacation_entitlement_ranges WHERE company_id = %s AND seniority_months_from = 60$$, c),
    'Los tramos del artículo 150 de la Ley 20.744 no se pueden eliminar.');
  PERFORM pg_temp.espera_error(format($$UPDATE public.vacation_entitlement_ranges SET entitlement_days = 20 WHERE company_id = %s AND seniority_months_from = 60$$, c),
    'Este tramo debe tener al menos 21 días corridos (artículo 150 de la Ley 20.744).');
  PERFORM pg_temp.espera_error(format($$UPDATE public.vacation_entitlement_ranges SET seniority_months_to = 72 WHERE company_id = %s AND seniority_months_from = 0$$, c),
    'El tramo del artículo 150 que empieza a los 0 meses termina a los 60 meses.');
  PERFORM pg_temp.espera_error(format($$UPDATE public.vacation_entitlement_ranges SET seniority_months_from = 30 WHERE company_id = %s AND seniority_months_from = 0$$, c),
    'El inicio de un tramo del artículo 150 de la Ley 20.744 no se puede cambiar.');

  -- Más días que el mínimo: pasa
  UPDATE public.vacation_entitlement_ranges SET entitlement_days = 16
   WHERE company_id = c AND seniority_months_from = 0;

  -- Tramo propio después de los 20 años
  DELETE FROM public.vacation_entitlement_ranges WHERE company_id = c AND seniority_months_from > 240;
  UPDATE public.vacation_entitlement_ranges SET seniority_months_to = 300
   WHERE company_id = c AND seniority_months_from = 240;
  PERFORM pg_temp.espera_error(format($$INSERT INTO public.vacation_entitlement_ranges (company_id, seniority_months_from, seniority_months_to, entitlement_days) VALUES (%s, 300, NULL, 30)$$, c),
    'Este tramo debe tener al menos 35 días corridos (artículo 150 de la Ley 20.744).');
  INSERT INTO public.vacation_entitlement_ranges (company_id, seniority_months_from, seniority_months_to, entitlement_days)
  VALUES (c, 300, NULL, 40);
  DELETE FROM public.vacation_entitlement_ranges WHERE company_id = c AND seniority_months_from = 300;

  RAISE NOTICE 'Prueba v13: todo OK';
END
$prueba$;

ROLLBACK;
