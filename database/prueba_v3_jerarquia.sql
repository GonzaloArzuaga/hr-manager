-- Verificación funcional de la jerarquía Empresa / Encargado / Empleado.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on

GRANT USAGE ON SCHEMA public TO authenticated, anon;
GRANT ALL ON ALL TABLES IN SCHEMA public TO authenticated;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO authenticated;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA public TO authenticated;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA private TO authenticated;

-- ---------------------------------------------------------------- datos base
INSERT INTO auth.users (id, email) VALUES
  ('11111111-1111-1111-1111-111111111111', 'empresa@acme.test'),
  ('22222222-2222-2222-2222-222222222222', 'encargado.norte@acme.test'),
  ('33333333-3333-3333-3333-333333333333', 'ana.norte@acme.test'),
  ('44444444-4444-4444-4444-444444444444', 'beto.sur@acme.test');

INSERT INTO public.plans (code, name, monthly_price, max_employees, sort_order, modules)
VALUES ('operativo', 'Operativo', 100, 50, 1, ARRAY['fichajes','sueldos','estadisticas'])
ON CONFLICT (code) DO NOTHING;

SELECT public.admin_create_company('ACME SA', 'empresa@acme.test', 'ACME SA') AS company_id \gset

INSERT INTO public.departments (company_id, name) VALUES (:company_id, 'Ventas');
INSERT INTO public.branches (company_id, name) VALUES (:company_id, 'Norte'), (:company_id, 'Sur');
INSERT INTO public.job_positions (company_id, name, is_manager)
  VALUES (:company_id, 'Encargado de sucursal', TRUE), (:company_id, 'Vendedor', FALSE);

SELECT public.admin_create_employee(:company_id, '22222222-2222-2222-2222-222222222222',
  'Carla Encargada', 'encargado.norte@acme.test', '27111111117', 'Ventas', 'Norte',
  'Encargado de sucursal', '1990-01-01', '2020-01-01');
SELECT public.admin_create_employee(:company_id, '33333333-3333-3333-3333-333333333333',
  'Ana Norte', 'ana.norte@acme.test', '27222222228', 'Ventas', 'Norte',
  'Vendedor', '1995-01-01', '2021-01-01');
SELECT public.admin_create_employee(:company_id, '44444444-4444-4444-4444-444444444444',
  'Beto Sur', 'beto.sur@acme.test', '20333333334', 'Ventas', 'Sur',
  'Vendedor', '1992-01-01', '2019-01-01');

UPDATE public.user_accounts SET must_change_password = FALSE;

\echo '--- 1. Roles asignados segun el puesto (esperado: company / manager / employee / employee)'
SELECT email || ' -> ' || role FROM public.user_accounts ORDER BY id;

-- --------------------------------------------------- 2. Alcance de la Empresa
\echo ''
\echo '--- 2. La Empresa ve a los 3 empleados (esperado: 3)'
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
SELECT count(*) FROM public.employees;
COMMIT;

-- -------------------------------------------- 3. Alcance del Encargado Norte
\echo ''
\echo '--- 3. El Encargado de Norte ve solo su sucursal (esperado: Ana Norte, Carla Encargada)'
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
SELECT string_agg(full_name, ', ' ORDER BY full_name) FROM public.employees;
COMMIT;

\echo ''
\echo '--- 4. El Encargado NO modifica las reglas de negocio (esperado: 0 filas afectadas)'
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
WITH u AS (UPDATE public.business_rules SET weekly_days_off = 3 RETURNING 1)
SELECT count(*) FROM u;
COMMIT;

\echo ''
\echo '--- 5. La Empresa SI modifica las reglas (esperado: 1)'
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
WITH u AS (UPDATE public.business_rules SET weekly_days_off = 2 RETURNING 1)
SELECT count(*) FROM u;
COMMIT;

\echo ''
\echo '--- 6. El Encargado NO crea puestos (esperado: error de RLS)'
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
SAVEPOINT s;
DO $$ BEGIN
  INSERT INTO public.job_positions (company_id, name)
    VALUES ((SELECT id FROM public.companies LIMIT 1), 'Cajero');
  RAISE NOTICE 'FALLO: el encargado pudo crear un puesto';
EXCEPTION WHEN insufficient_privilege THEN
  RAISE NOTICE 'OK: RLS bloqueo la creacion del puesto';
END $$;
ROLLBACK TO SAVEPOINT s;
COMMIT;

\echo ''
\echo '--- 7. El Encargado asigna un franco en su sucursal (esperado: OK)'
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
DO $$
DECLARE v_emp BIGINT;
BEGIN
  SELECT id INTO v_emp FROM public.employees WHERE full_name = 'Ana Norte';
  PERFORM public.assign_days_off(v_emp, ARRAY[(private.today() + 10)]::DATE[], 'Prueba');
  RAISE NOTICE 'OK: franco asignado en la propia sucursal';
END $$;
COMMIT;

\echo ''
\echo '--- 8. El Encargado NO asigna francos en otra sucursal (esperado: rechazo)'
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
SAVEPOINT s;
DO $$
DECLARE v_emp BIGINT;
BEGIN
  SELECT id INTO v_emp FROM public.employees WHERE company_id IS NOT NULL;
  SELECT e.id INTO v_emp FROM public.employees e WHERE TRUE LIMIT 1;
  PERFORM public.assign_days_off(
    (SELECT id FROM public.employees WHERE full_name = 'Beto Sur'),
    ARRAY[(private.today() + 10)]::DATE[], 'Prueba');
  RAISE NOTICE 'FALLO: el encargado asigno fuera de su sucursal';
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'OK: %', SQLERRM;
END $$;
ROLLBACK TO SAVEPOINT s;
COMMIT;

\echo ''
\echo '--- 9. El Encargado no ve los sueldos de otra sucursal'
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub = '11111111-1111-1111-1111-111111111111';
INSERT INTO public.payroll_periods (company_id, starts_on)
  VALUES ((SELECT id FROM public.companies LIMIT 1), '2026-11-01');
INSERT INTO public.payroll_records (company_id, employee_id, payroll_period_id, payment_type, net_amount, payment_date, created_by_user_id)
SELECT e.company_id, e.id, (SELECT id FROM public.payroll_periods LIMIT 1), 'salary', 100000, private.today(),
       (SELECT id FROM public.user_accounts WHERE role = 'company')
  FROM public.employees e;
COMMIT;
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub = '22222222-2222-2222-2222-222222222222';
\echo '    sueldos visibles para el Encargado Norte (esperado: 2)'
SELECT count(*) FROM public.payroll_records;
COMMIT;

\echo ''
\echo '--- 10. El Empleado solo ve su propio sueldo (esperado: 1)'
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub = '44444444-4444-4444-4444-444444444444';
SELECT count(*) FROM public.payroll_records;
COMMIT;

\echo ''
\echo '--- 11. Quitar el puesto de encargado degrada la cuenta (esperado: employee)'
UPDATE public.job_positions SET is_manager = FALSE WHERE name = 'Encargado de sucursal';
SELECT role FROM public.user_accounts WHERE email = 'encargado.norte@acme.test';

\echo ''
\echo '--- 12. Volver a habilitarlo la restituye (esperado: manager)'
UPDATE public.job_positions SET is_manager = TRUE WHERE name = 'Encargado de sucursal';
SELECT role FROM public.user_accounts WHERE email = 'encargado.norte@acme.test';

\echo ''
\echo '--- 13. La cuenta Empresa no cambia nombre visible ni foto (esperado: ACME SA / sin foto)'
UPDATE public.user_accounts SET display_name = 'Otro nombre', profile_photo_storage_key = 'x/y.jpg'
 WHERE role = 'company';
SELECT COALESCE(display_name, 'NULL') || ' / ' || COALESCE(profile_photo_storage_key, 'sin foto')
  FROM public.user_accounts WHERE role = 'company';

\echo ''
\echo '--- 14. El Encargado si cambia su nombre visible y su foto (esperado: Carla E. / a/b.jpg)'
UPDATE public.user_accounts SET display_name = 'Carla E.', profile_photo_storage_key = 'a/b.jpg'
 WHERE role = 'manager';
SELECT display_name || ' / ' || profile_photo_storage_key
  FROM public.user_accounts WHERE role = 'manager';

\echo ''
\echo '--- 15. Notificaciones: una solicitud llega a Empresa y Encargado de la sucursal'
BEGIN;
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claim.sub = '33333333-3333-3333-3333-333333333333';
SELECT public.submit_days_off_request(ARRAY[(private.today() + 30)]::DATE[], 'Tramite', 'ordinary') IS NOT NULL;
COMMIT;
\echo '    destinatarios (esperado: empresa@acme.test y encargado.norte@acme.test)'
SELECT string_agg(ua.email, ', ' ORDER BY ua.email)
  FROM public.notifications n JOIN public.user_accounts ua ON ua.id = n.recipient_account_id
 WHERE n.kind IN ('days_off_requested', 'days_off_auto_approved');
