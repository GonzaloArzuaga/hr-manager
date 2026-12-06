-- Prueba de actualizacion_v10_orden_precios.sql. No deja cambios: termina en ROLLBACK.
-- Si algo falla, el SQL Editor muestra el error del ASSERT correspondiente.

BEGIN;

-- Punto de partida conocido: precio 20 < 40 < a convenir; empleados 20 < 100 < sin límite.
-- Se cargan de mayor a menor para no violar el orden en los pasos intermedios.
ALTER TABLE public.plans DISABLE TRIGGER plans_order;
UPDATE public.plans SET monthly_price = CASE code WHEN 'operativo' THEN 20 WHEN 'profesional' THEN 40 END,
                        max_employees = CASE code WHEN 'operativo' THEN 20 WHEN 'profesional' THEN 100 END;
ALTER TABLE public.plans ENABLE TRIGGER plans_order;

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
BEGIN
  -- Precio
  PERFORM pg_temp.espera_error($$UPDATE public.plans SET monthly_price = 45 WHERE code = 'operativo'$$,
    'El precio máximo aceptado es de 39');
  PERFORM pg_temp.espera_error($$UPDATE public.plans SET monthly_price = 0 WHERE code = 'operativo'$$,
    'El precio mínimo aceptado es de 1');
  PERFORM pg_temp.espera_error($$UPDATE public.plans SET monthly_price = 15 WHERE code = 'profesional'$$,
    'El precio mínimo aceptado es de 21');
  PERFORM pg_temp.espera_error($$UPDATE public.plans SET monthly_price = 30 WHERE code = 'a_medida'$$,
    'El precio mínimo aceptado es de 41');
  PERFORM pg_temp.espera_error($$UPDATE public.plans SET monthly_price = NULL WHERE code = 'profesional'$$,
    'Este plan no puede quedar a convenir. El precio mínimo aceptado es de 21');

  -- Máximo de empleados
  PERFORM pg_temp.espera_error($$UPDATE public.plans SET max_employees = 150 WHERE code = 'operativo'$$,
    'La cantidad máxima de empleados aceptada es de 99');
  PERFORM pg_temp.espera_error($$UPDATE public.plans SET max_employees = 10 WHERE code = 'profesional'$$,
    'La cantidad mínima de empleados aceptada es de 21');
  PERFORM pg_temp.espera_error($$UPDATE public.plans SET max_employees = 50 WHERE code = 'a_medida'$$,
    'La cantidad mínima de empleados aceptada es de 101');
  PERFORM pg_temp.espera_error($$UPDATE public.plans SET max_employees = NULL WHERE code = 'profesional'$$,
    'Este plan no puede quedar sin límite. La cantidad mínima de empleados aceptada es de 21');

  -- Cambios válidos: pasan
  UPDATE public.plans SET monthly_price = 39, max_employees = 99 WHERE code = 'operativo';
  UPDATE public.plans SET monthly_price = 500, max_employees = 1000 WHERE code = 'a_medida';
  UPDATE public.plans SET monthly_price = NULL, max_employees = NULL WHERE code = 'a_medida';

  RAISE NOTICE 'Prueba v10: todo OK';
END
$prueba$;

ROLLBACK;
