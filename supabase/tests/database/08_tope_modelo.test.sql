-- Tope de gasto del modelo (migración 0011): 100 MXN al mes, 10 % al día, reserva
-- del peor caso, falla cerrada y tablas invisibles para el agente (G3, G4).
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select no_plan();

create function pg_temp.como(p_rol text, p_sql text) returns void
language plpgsql as $$
begin
  execute format('set local role %I', p_rol);
  execute p_sql;
  execute 'reset role';
exception when others then
  execute 'reset role';
  raise;
end $$;

create function pg_temp.reservar_como_agente(p_modelo text) returns bigint
language plpgsql as $$
declare
  v_id bigint;
begin
  execute 'set local role agente_lectura';
  v_id := servicio.reservar_llamada_modelo(p_modelo);
  execute 'reset role';
  return v_id;
exception when others then
  execute 'reset role';
  raise;
end $$;

create function pg_temp.registrar_como_agente(p_reserva bigint, p_entrada integer, p_salida integer) returns void
language plpgsql as $$
begin
  execute 'set local role agente_lectura';
  perform servicio.registrar_consumo_modelo(p_reserva, p_entrada, p_salida);
  execute 'reset role';
exception when others then
  execute 'reset role';
  raise;
end $$;

-- Un día del mes en curso distinto de hoy (UTC), para probar el tope mensual sin tocar el diario.
create function pg_temp.otro_dia_del_mes() returns date
language sql as $$
  select case
    when extract(day from now() at time zone 'utc') = 1
      then (date_trunc('month', now() at time zone 'utc') + interval '1 day')::date
    else date_trunc('month', now() at time zone 'utc')::date
  end;
$$;

create function pg_temp.hoy() returns date
language sql as $$ select (now() at time zone 'utc')::date $$;

select has_table('servicio', 'precio_modelo', 'existe la tabla de precios');
select has_table('servicio', 'tope_modelo', 'existe la configuración del tope');
select has_table('servicio', 'consumo_modelo', 'existe la tabla de consumo');

-- Configuración inicial
select is((select tope_mensual_mxn from servicio.tope_modelo), 100.00::numeric, 'tope mensual de 100 MXN');
select is((select fraccion_diaria from servicio.tope_modelo), 0.100::numeric, 'tope diario del 10 % del mensual');
select is((select count(*) from servicio.precio_modelo where modelo = 'gemini-3.5-flash-lite'), 1::bigint, 'precio del modelo por omisión');

-- G3: el agente solo ejecuta las dos funciones; no ve ni cambia las tablas
select throws_ok($$ select pg_temp.como('agente_lectura', 'select * from servicio.consumo_modelo') $$, '42501', null, 'el agente no lee el consumo');
select throws_ok($$ select pg_temp.como('agente_lectura', 'delete from servicio.consumo_modelo') $$, '42501', null, 'el agente no borra el consumo');
select throws_ok($$ select pg_temp.como('agente_lectura', 'update servicio.consumo_modelo set reservado_mxn = 0.000001') $$, '42501', null, 'el agente no rebaja el consumo');
select throws_ok($$ select pg_temp.como('agente_lectura', 'insert into servicio.consumo_modelo (dia, modelo, reservado_mxn) values (current_date, ''gemini-3.5-flash-lite'', 1)') $$, '42501', null, 'el agente no inserta consumo directo');
select throws_ok($$ select pg_temp.como('agente_lectura', 'select * from servicio.tope_modelo') $$, '42501', null, 'el agente no lee la configuración');
select throws_ok($$ select pg_temp.como('agente_lectura', 'update servicio.tope_modelo set tope_mensual_mxn = 1000000') $$, '42501', null, 'el agente no sube el tope');
select throws_ok($$ select pg_temp.como('agente_lectura', 'update servicio.precio_modelo set usd_por_millon_entrada = 0.0001') $$, '42501', null, 'el agente no cambia precios');
select throws_ok($$ select pg_temp.como('agente_lectura', 'select servicio.costo_llamada_mxn(''gemini-3.5-flash-lite'', 1, 1)') $$, '42501', null, 'costo_llamada_mxn es interna');

-- Ni el dueño de las funciones puede cambiar la configuración ni borrar consumo
select throws_ok($$ select pg_temp.como('catalogo_duenio', 'update servicio.tope_modelo set tope_mensual_mxn = 1000000') $$, '42501', null, 'catalogo_duenio no cambia el tope');
select throws_ok($$ select pg_temp.como('catalogo_duenio', 'update servicio.precio_modelo set usd_por_millon_salida = 0.0001') $$, '42501', null, 'catalogo_duenio no cambia precios');
select throws_ok($$ select pg_temp.como('catalogo_duenio', 'delete from servicio.consumo_modelo') $$, '42501', null, 'catalogo_duenio no borra consumo');

select is(has_function_privilege('public', 'servicio.reservar_llamada_modelo(text)', 'execute'), false, 'PUBLIC no reserva');
select is(has_function_privilege('anon', 'servicio.reservar_llamada_modelo(text)', 'execute'), false, 'anon no reserva');
select is(has_function_privilege('authenticated', 'servicio.reservar_llamada_modelo(text)', 'execute'), false, 'authenticated no reserva');
select is(has_function_privilege('anon', 'servicio.registrar_consumo_modelo(bigint, integer, integer)', 'execute'), false, 'anon no registra');
select is(has_table_privilege('anon', 'servicio.consumo_modelo', 'select'), false, 'anon no lee el consumo');
select is(has_table_privilege('authenticated', 'servicio.tope_modelo', 'update'), false, 'authenticated no cambia el tope');
select is(has_function_privilege('agente_lectura', 'servicio.reservar_llamada_modelo(text)', 'execute'), true, 'el agente reserva');
select is(has_function_privilege('agente_lectura', 'servicio.registrar_consumo_modelo(bigint, integer, integer)', 'execute'), true, 'el agente registra');

-- Reserva del peor caso y falla cerrada
delete from servicio.consumo_modelo;
select isnt(pg_temp.reservar_como_agente('gemini-3.5-flash-lite'), null, 'el agente reserva por función');
select is((select reservado_mxn from servicio.consumo_modelo order by id desc limit 1), 0.049600::numeric,
  'aparta el peor caso: (4000 × 0.30 + 512 × 2.50) / 1e6 USD × 20 MXN/USD');
select is(pg_temp.reservar_como_agente('modelo-sin-precio'), null, 'un modelo sin precio no se llama (falla cerrada)');
select is((select count(*) from servicio.consumo_modelo), 1::bigint, 'la reserva negada no deja fila');

-- Tope diario: 10 MXN
select lives_ok($$ insert into servicio.consumo_modelo (dia, modelo, reservado_mxn) values (pg_temp.hoy(), 'gemini-3.5-flash-lite', 9.9008) $$, 'hoy van 9.9504 MXN');
select isnt(pg_temp.reservar_como_agente('gemini-3.5-flash-lite'), null, 'una reserva más llega justo a 10 MXN y cabe');
select is(pg_temp.reservar_como_agente('gemini-3.5-flash-lite'), null, 'rebasar el tope diario se niega');

-- Tope mensual: 100 MXN, aunque hoy no se haya gastado nada
delete from servicio.consumo_modelo;
select lives_ok($$ insert into servicio.consumo_modelo (dia, modelo, reservado_mxn) values (pg_temp.otro_dia_del_mes(), 'gemini-3.5-flash-lite', 99.9505) $$, 'en el mes van 99.9505 MXN');
select is(pg_temp.reservar_como_agente('gemini-3.5-flash-lite'), null, 'rebasar el tope mensual se niega');
select lives_ok($$ update servicio.consumo_modelo set reservado_mxn = 99.9504 $$, 'en el mes van 99.9504 MXN');
select isnt(pg_temp.reservar_como_agente('gemini-3.5-flash-lite'), null, 'llegar justo a 100 MXN cabe');
select is(pg_temp.reservar_como_agente('gemini-3.5-flash-lite'), null, 'con el mes lleno ya no cabe nada');

-- El mes anterior no cuenta
delete from servicio.consumo_modelo;
select lives_ok($$ insert into servicio.consumo_modelo (dia, modelo, reservado_mxn) values ((date_trunc('month', now() at time zone 'utc') - interval '1 day')::date, 'gemini-3.5-flash-lite', 100) $$, 'el mes anterior llegó al tope');
select isnt(pg_temp.reservar_como_agente('gemini-3.5-flash-lite'), null, 'el consumo del mes anterior no cuenta');

-- Registro del consumo real: una sola vez; cuenta lo mayor entre lo reservado y lo real
delete from servicio.consumo_modelo;
create temp table reserva_a as select pg_temp.reservar_como_agente('gemini-3.5-flash-lite') as id;
create temp table reserva_b as select pg_temp.reservar_como_agente('gemini-3.5-flash-lite') as id;
create temp table reserva_c as select pg_temp.reservar_como_agente('gemini-3.5-flash-lite') as id;

select lives_ok($$ select pg_temp.registrar_como_agente((select id from reserva_a), 1000, 50) $$, 'el agente registra por función');
select is((select costo_real_mxn from servicio.consumo_modelo where id = (select id from reserva_a)), 0.008500::numeric,
  'costo real: (1000 × 0.30 + 50 × 2.50) / 1e6 USD × 20 MXN/USD');
select lives_ok($$ select pg_temp.registrar_como_agente((select id from reserva_a), 10000000, 0) $$, 'registrar dos veces no falla');
select is((select costo_real_mxn from servicio.consumo_modelo where id = (select id from reserva_a)), 0.008500::numeric, 'una reserva se registra una sola vez');

select lives_ok($$ select pg_temp.registrar_como_agente((select id from reserva_b), 1000000, 0) $$, 'una llamada que costó más de lo apartado');
select lives_ok($$ select pg_temp.registrar_como_agente((select id from reserva_c), null, null) $$, 'una llamada sin tokens reportados');
select ok((select registrado_en is not null and costo_real_mxn is null and tokens_entrada is null
           from servicio.consumo_modelo where id = (select id from reserva_c)),
  'sin tokens se marca la reserva sin costo real');
select is((select sum(greatest(reservado_mxn, coalesce(costo_real_mxn, 0))) from servicio.consumo_modelo), 6.099200::numeric,
  'cuenta lo mayor: 0.0496 (real menor) + 6.0 (real mayor) + 0.0496 (sin real)');

-- El exceso registrado también frena: hoy van 6.0992; con 3.9008 más se llega a 10.0
select lives_ok($$ insert into servicio.consumo_modelo (dia, modelo, reservado_mxn) values (pg_temp.hoy(), 'gemini-3.5-flash-lite', 3.9008) $$, 'hoy van 10.0000 MXN');
select is(pg_temp.reservar_como_agente('gemini-3.5-flash-lite'), null, 'el costo real por encima de lo reservado cuenta para el tope');

-- Configuración ausente o en cero: falla cerrada
delete from servicio.consumo_modelo;
select lives_ok($$ update servicio.tope_modelo set tope_mensual_mxn = 0 $$, 'tope en cero');
select is(pg_temp.reservar_como_agente('gemini-3.5-flash-lite'), null, 'con tope cero no se llama al modelo');
select lives_ok($$ delete from servicio.tope_modelo $$, 'sin configuración');
select is(pg_temp.reservar_como_agente('gemini-3.5-flash-lite'), null, 'sin configuración no se llama al modelo');

select * from finish();
rollback;
