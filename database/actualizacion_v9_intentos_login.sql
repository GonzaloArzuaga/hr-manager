-- =====================================================================
-- HR Manager · actualización v9: máximo 3 intentos de ingreso
-- =====================================================================
--
-- Requiere la actualización v8 aplicada y volver a desplegar la función
-- login-cuil (supabase functions deploy login-cuil --no-verify-jwt).
--
-- Tres intentos fallidos con el mismo CUIL bloquean ese CUIL 15 minutos.
-- Un ingreso correcto borra los intentos. Se cuentan también los CUIL que no
-- existen, para que el bloqueo no revele cuáles están dados de alta.
--
-- Solo la función login-cuil (clave de servicio) usa estas funciones.
-- =====================================================================

BEGIN;

CREATE TABLE IF NOT EXISTS public.login_attempts (
  id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  identifier TEXT NOT NULL CHECK (identifier ~ '^\d{11}$'),
  request_ip TEXT CHECK (char_length(request_ip) <= 64),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS login_attempts_identifier_idx ON public.login_attempts (identifier, created_at DESC);

ALTER TABLE public.login_attempts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.login_attempts FROM anon, authenticated;

-- Registra un intento antes de verificar la contraseña. Devuelve cuántos
-- intentos quedan después de este y, si está bloqueado, los segundos que faltan.
CREATE OR REPLACE FUNCTION public.register_login_attempt(p_identifier TEXT, p_ip TEXT DEFAULT NULL)
RETURNS TABLE (allowed BOOLEAN, remaining INTEGER, retry_seconds INTEGER)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  c_max CONSTANT INTEGER := 3;
  c_window CONSTANT INTERVAL := INTERVAL '15 minutes';
  v_count INTEGER;
  v_oldest TIMESTAMPTZ;
BEGIN
  -- Serializa los intentos simultáneos sobre un mismo CUIL
  PERFORM pg_advisory_xact_lock(hashtext('login:' || p_identifier));

  DELETE FROM public.login_attempts WHERE created_at < now() - c_window;

  SELECT count(*), min(created_at) INTO v_count, v_oldest
    FROM public.login_attempts
   WHERE identifier = p_identifier AND created_at > now() - c_window;

  IF v_count >= c_max THEN
    RETURN QUERY SELECT FALSE, 0,
      GREATEST(1, ceil(extract(EPOCH FROM (v_oldest + c_window - now())))::INTEGER);
    RETURN;
  END IF;

  INSERT INTO public.login_attempts (identifier, request_ip) VALUES (p_identifier, left(p_ip, 64));
  RETURN QUERY SELECT TRUE, c_max - v_count - 1, 0;
END;
$$;

CREATE OR REPLACE FUNCTION public.clear_login_attempts(p_identifier TEXT)
RETURNS VOID
LANGUAGE sql SECURITY DEFINER
SET search_path = ''
AS $$
  DELETE FROM public.login_attempts WHERE identifier = p_identifier;
$$;

REVOKE EXECUTE ON FUNCTION public.register_login_attempt(TEXT, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.clear_login_attempts(TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.register_login_attempt(TEXT, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.clear_login_attempts(TEXT) TO service_role;

COMMIT;
