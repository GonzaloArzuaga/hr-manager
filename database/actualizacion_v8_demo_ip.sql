-- =====================================================================
-- HR Manager · actualización v8: una solicitud de demostración por IP
-- =====================================================================
--
-- Requiere la actualización v7 aplicada.
--
-- El formulario «Agendar Demo Guiada» de /price acepta una solicitud por
-- dirección IP cada 24 horas. Reenviar con el mismo email sigue permitido:
-- actualiza la solicitud pendiente en lugar de crear otra.
--
-- La IP sale de los encabezados que el gateway de Supabase le pasa a
-- PostgREST. Si no llega (por ejemplo, desde el SQL Editor), no se limita.
-- =====================================================================

BEGIN;

ALTER TABLE public.demo_requests ADD COLUMN IF NOT EXISTS request_ip TEXT
  CHECK (char_length(request_ip) <= 64);
CREATE INDEX IF NOT EXISTS demo_requests_ip_idx ON public.demo_requests (request_ip, created_at DESC);

CREATE OR REPLACE FUNCTION public.request_demo(
  p_email TEXT, p_plan_code TEXT DEFAULT NULL, p_contact_name TEXT DEFAULT NULL,
  p_company_name TEXT DEFAULT NULL, p_message TEXT DEFAULT NULL
)
RETURNS TEXT
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_email TEXT := lower(btrim(COALESCE(p_email, '')));
  v_plan TEXT := NULLIF(btrim(COALESCE(p_plan_code, '')), '');
  v_headers JSON := NULLIF(current_setting('request.headers', true), '')::JSON;
  v_ip TEXT;
  v_existing BIGINT;
BEGIN
  -- cf-connecting-ip lo pone Cloudflare y el cliente no puede falsificarlo;
  -- x-forwarded-for queda como respaldo.
  v_ip := left(NULLIF(btrim(COALESCE(
            v_headers ->> 'cf-connecting-ip',
            v_headers ->> 'x-real-ip',
            split_part(v_headers ->> 'x-forwarded-for', ',', 1)
          )), ''), 64);

  IF v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' OR char_length(v_email) > 254 THEN
    RAISE EXCEPTION 'Ingresá un correo electrónico válido';
  END IF;
  IF v_plan IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.plans WHERE code = v_plan) THEN
    v_plan := NULL;
  END IF;
  IF (SELECT count(*) FROM public.demo_requests WHERE created_at > now() - INTERVAL '1 hour') >= 60 THEN
    RAISE EXCEPTION 'Recibimos muchas solicitudes en este momento. Probá de nuevo en un rato.';
  END IF;

  -- Serializa los envíos simultáneos de una misma IP para que no pasen dos
  IF v_ip IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtext('request_demo:' || v_ip));
  END IF;

  SELECT id INTO v_existing
    FROM public.demo_requests
   WHERE lower(email) = v_email AND status = 'pending' AND created_at > now() - INTERVAL '1 day'
   ORDER BY created_at DESC LIMIT 1;

  IF v_existing IS NOT NULL THEN
    UPDATE public.demo_requests
       SET plan_code = COALESCE(v_plan, plan_code),
           contact_name = COALESCE(NULLIF(left(btrim(p_contact_name), 120), ''), contact_name),
           company_name = COALESCE(NULLIF(left(btrim(p_company_name), 160), ''), company_name),
           message = COALESCE(NULLIF(left(btrim(p_message), 1000), ''), message)
     WHERE id = v_existing;
    RETURN 'updated';
  END IF;

  IF v_ip IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.demo_requests
     WHERE request_ip = v_ip AND created_at > now() - INTERVAL '1 day'
  ) THEN
    RAISE EXCEPTION 'Ya recibimos una solicitud de demostración desde esta conexión. Un especialista se va a comunicar en las próximas horas.';
  END IF;

  INSERT INTO public.demo_requests (email, plan_code, contact_name, company_name, message, request_ip)
  VALUES (v_email, v_plan,
          NULLIF(left(btrim(COALESCE(p_contact_name, '')), 120), ''),
          NULLIF(left(btrim(COALESCE(p_company_name, '')), 160), ''),
          NULLIF(left(btrim(COALESCE(p_message, '')), 1000), ''),
          v_ip);
  RETURN 'created';
END;
$$;

REVOKE EXECUTE ON FUNCTION public.request_demo(TEXT, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_demo(TEXT, TEXT, TEXT, TEXT, TEXT) TO anon, authenticated;

COMMIT;
