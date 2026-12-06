-- =====================================================================
-- HR Manager · actualización v12: tramo mínimo de vacaciones de 7 días
-- =====================================================================
--
-- Requiere la actualización v11 aplicada.
--
-- El artículo 154 (Ley 27.802) permite fraccionar las vacaciones siempre
-- que ningún tramo baje de siete días corridos. Hasta ahora la regla
-- aceptaba de 1 a 30; desde acá el piso es 7, igual que en Configuración y
-- en lib/api.js. Las empresas que tenían un valor menor pasan a 7.
-- =====================================================================

BEGIN;

UPDATE public.business_rules SET vacation_min_block = 7 WHERE vacation_min_block < 7;

ALTER TABLE public.business_rules
  DROP CONSTRAINT IF EXISTS business_rules_vacation_min_block_check;
ALTER TABLE public.business_rules
  ADD CONSTRAINT business_rules_vacation_min_block_check
  CHECK (vacation_min_block BETWEEN 7 AND 30);

COMMIT;
