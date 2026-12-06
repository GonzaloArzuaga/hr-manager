-- =====================================================================
-- HR Manager · actualización v10: orden de precios y límites de los planes
-- =====================================================================
--
-- Requiere la actualización v9 aplicada.
--
-- En el orden de sort_order (Operativo, Profesional, A medida), cada plan
-- tiene que superar al anterior en precio mensual y en máximo de empleados.
-- Solo el último plan puede quedar vacío (precio a convenir / sin límite).
-- Los valores son de al menos 1.
--
-- Se valida con un disparador sobre la tabla, así vale para cualquier
-- camino de escritura y no solo para admin_update_plan. Los mensajes son los
-- mismos que muestra la vista de Configuración (planRangeError).
-- =====================================================================

BEGIN;

-- Valida un valor del plan editado contra los planes anteriores y siguientes.
-- p_unit: 'precio' o 'empleados', para armar el mensaje.
CREATE OR REPLACE FUNCTION private.check_plan_range(
  p_value NUMERIC, p_previous NUMERIC, p_next NUMERIC, p_has_later BOOLEAN, p_unit TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_minimum NUMERIC := COALESCE(floor(p_previous) + 1, 1);
  v_maximum NUMERIC := ceil(p_next) - 1;
BEGIN
  IF p_value IS NULL THEN
    IF p_has_later THEN
      IF p_unit = 'precio' THEN
        RAISE EXCEPTION 'Este plan no puede quedar a convenir. El precio mínimo aceptado es de %', v_minimum;
      END IF;
      RAISE EXCEPTION 'Este plan no puede quedar sin límite. La cantidad mínima de empleados aceptada es de %', v_minimum;
    END IF;
    RETURN;
  END IF;
  IF p_value < v_minimum THEN
    IF p_unit = 'precio' THEN
      RAISE EXCEPTION 'El precio mínimo aceptado es de %', v_minimum;
    END IF;
    RAISE EXCEPTION 'La cantidad mínima de empleados aceptada es de %', v_minimum;
  END IF;
  IF p_next IS NOT NULL AND p_value > v_maximum THEN
    IF p_unit = 'precio' THEN
      RAISE EXCEPTION 'El precio máximo aceptado es de %', v_maximum;
    END IF;
    RAISE EXCEPTION 'La cantidad máxima de empleados aceptada es de %', v_maximum;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION private.check_plan_order()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_has_later BOOLEAN;
  v_prev_price NUMERIC;
  v_next_price NUMERIC;
  v_prev_employees NUMERIC;
  v_next_employees NUMERIC;
BEGIN
  SELECT max(monthly_price), max(max_employees) INTO v_prev_price, v_prev_employees
    FROM public.plans WHERE sort_order < NEW.sort_order;
  SELECT count(*) > 0, min(monthly_price), min(max_employees)
    INTO v_has_later, v_next_price, v_next_employees
    FROM public.plans WHERE sort_order > NEW.sort_order;

  PERFORM private.check_plan_range(NEW.monthly_price, v_prev_price, v_next_price, v_has_later, 'precio');
  PERFORM private.check_plan_range(NEW.max_employees::NUMERIC, v_prev_employees, v_next_employees, v_has_later, 'empleados');
  RETURN NULL;
END;
$$;

-- Versión anterior de esta misma actualización (solo comparaba precios)
DROP TRIGGER IF EXISTS plans_price_order ON public.plans;
DROP FUNCTION IF EXISTS private.check_plan_price_order();

DROP TRIGGER IF EXISTS plans_order ON public.plans;
CREATE TRIGGER plans_order
  AFTER INSERT OR UPDATE OF monthly_price, max_employees, sort_order ON public.plans
  FOR EACH ROW EXECUTE FUNCTION private.check_plan_order();

COMMIT;
