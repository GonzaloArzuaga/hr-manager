-- =====================================================================
-- HR Manager · actualización v11: monto neto máximo de un pago
-- =====================================================================
--
-- Requiere la actualización v10 aplicada.
--
-- Un pago registrado en Sueldos puede tener un monto neto de hasta
-- 100.000.000. La vista de Sueldos y lib/api.js aplican el mismo tope; acá
-- queda la barrera real, porque los pagos se insertan directo en la tabla.
--
-- Se agrega como NOT VALID: rige para todo pago nuevo o modificado, pero no
-- rechaza la migración si ya hay pagos cargados por encima del tope. Abajo
-- se informa cuántos son.
-- =====================================================================

BEGIN;

ALTER TABLE public.payroll_records DROP CONSTRAINT IF EXISTS payroll_records_net_amount_max;
ALTER TABLE public.payroll_records
  ADD CONSTRAINT payroll_records_net_amount_max
  CHECK (net_amount IS NULL OR net_amount <= 100000000) NOT VALID;

DO $aviso$
DECLARE
  v_altos INTEGER;
BEGIN
  SELECT count(*) INTO v_altos FROM public.payroll_records WHERE net_amount > 100000000;
  IF v_altos > 0 THEN
    RAISE NOTICE 'Hay % pagos con un monto neto mayor a 100.000.000. Revisalos y, cuando estén corregidos:', v_altos;
    RAISE NOTICE '  ALTER TABLE public.payroll_records VALIDATE CONSTRAINT payroll_records_net_amount_max;';
  END IF;
END
$aviso$;

COMMIT;
