-- 0011: tope de gasto del modelo en la base (G4, plan de trabajo C4; 2026-12-03).
--
-- El límite que ya existía (LimiteMemoria) vive en la memoria de cada instancia de
-- la Edge Function: se reinicia con ella y no suma entre instancias. Antes de activar
-- Gemini en la demo pública hace falta un tope que no dependa de eso. Este tope es
-- en dinero: 100 MXN al mes y, como máximo, el 10 % de eso en un solo día, para que
-- un abuso de un día no agote el mes.
--
-- Cómo se cuenta:
-- - Antes de cada llamada al modelo, reservar_llamada_modelo() aparta el costo del
--   peor caso (tokens_entrada_max y tokens_salida_max al precio del modelo y al tipo
--   de cambio de la configuración). Si la suma del mes o la del día rebasaría el
--   tope, devuelve null y el núcleo no llama al modelo.
-- - Un candado de transacción (pg_advisory_xact_lock) serializa las reservas: dos
--   peticiones simultáneas no pueden pasar ambas con el último hueco.
-- - Después, registrar_consumo_modelo() anota los tokens que reportó el proveedor.
--   Lo apartado nunca se devuelve: cada llamada cuenta lo mayor entre lo reservado y
--   lo real. Una llamada que falla conserva su reserva. El contador solo sube.
-- - Falla cerrada: un modelo sin precio en precio_modelo, o una base que no responde,
--   significa que no se llama al modelo.
--
-- Precio de gemini-3.5-flash-lite (nivel de pago, estándar): 0.30 USD por millón de
-- tokens de entrada y 2.50 USD por millón de salida, que incluye los tokens de
-- razonamiento. Fuente: https://aistudio.google.com/docs/pricing, consultada el
-- 2026-12-03. El tipo de cambio (20 MXN/USD) está por encima del de referencia de
-- docs/inversion.md (18.50) a propósito, como margen.
--
-- La instrucción más larga que arma el núcleo, con 20 filtros vigentes y la entrada
-- máxima de 500 caracteres, mide unos 5,300 caracteres (medido el 2026-12-03 con los
-- diccionarios de la nube); 4,000 tokens de entrada la cubren con holgura. Una
-- prueba de Vitest exige que siga cabiendo. Si una llamada consume más, el exceso se
-- suma al registrarla.
--
-- Permisos: el agente no ve ninguna de las tres tablas (G3); solo ejecuta las dos
-- funciones SECURITY DEFINER, igual que la caché. Cambiar el tope o los precios es
-- tarea del administrador; ni las funciones pueden modificarlos.

create table servicio.precio_modelo (
  modelo                 text primary key check (modelo ~ '^[a-z0-9][a-z0-9.-]{2,63}$'),
  usd_por_millon_entrada numeric(10, 4) not null check (usd_por_millon_entrada > 0),
  usd_por_millon_salida  numeric(10, 4) not null check (usd_por_millon_salida > 0),
  fuente                 text not null,
  consultado_en          date not null
);
comment on table servicio.precio_modelo is 'Precio por millón de tokens de cada modelo permitido. Un modelo que no esté aquí no se llama (falla cerrada).';

insert into servicio.precio_modelo (modelo, usd_por_millon_entrada, usd_por_millon_salida, fuente, consultado_en)
values ('gemini-3.5-flash-lite', 0.30, 2.50,
        'https://aistudio.google.com/docs/pricing (nivel de pago, estándar; la salida incluye razonamiento)',
        date '2026-12-03');

create table servicio.tope_modelo (
  unica              boolean primary key default true check (unica),
  tope_mensual_mxn   numeric(10, 2) not null check (tope_mensual_mxn >= 0),
  fraccion_diaria    numeric(4, 3) not null check (fraccion_diaria > 0 and fraccion_diaria <= 1),
  mxn_por_usd        numeric(8, 2) not null check (mxn_por_usd > 0),
  tokens_entrada_max integer not null check (tokens_entrada_max > 0),
  tokens_salida_max  integer not null check (tokens_salida_max > 0)
);
comment on table servicio.tope_modelo is 'Configuración del tope de gasto del modelo. Una sola fila.';

insert into servicio.tope_modelo (tope_mensual_mxn, fraccion_diaria, mxn_por_usd, tokens_entrada_max, tokens_salida_max)
values (100, 0.10, 20, 4000, 512);

create table servicio.consumo_modelo (
  id             bigserial primary key,
  dia            date not null,
  modelo         text not null references servicio.precio_modelo (modelo),
  reservado_mxn  numeric(12, 6) not null check (reservado_mxn > 0),
  tokens_entrada integer check (tokens_entrada >= 0),
  tokens_salida  integer check (tokens_salida >= 0),
  costo_real_mxn numeric(12, 6) check (costo_real_mxn >= 0),
  creado_en      timestamptz not null default now(),
  registrado_en  timestamptz
);
create index consumo_modelo_dia_idx on servicio.consumo_modelo (dia);
comment on table servicio.consumo_modelo is 'Una fila por llamada al modelo. Cuenta lo mayor entre lo reservado y lo real; nunca baja.';

-- catalogo_duenio (dueño de las funciones) lee la configuración y escribe el consumo.
-- Los privilegios por omisión de servicio le darían también escritura sobre la
-- configuración; se le quita.
grant select on servicio.precio_modelo, servicio.tope_modelo to catalogo_duenio;
revoke insert, update, delete, truncate on servicio.precio_modelo, servicio.tope_modelo from catalogo_duenio;
grant select, insert, update on servicio.consumo_modelo to catalogo_duenio;
revoke delete, truncate on servicio.consumo_modelo from catalogo_duenio;
grant usage on sequence servicio.consumo_modelo_id_seq to catalogo_duenio;

-- Costo de una llamada en MXN para unos tokens dados.
create function servicio.costo_llamada_mxn(p_modelo text, p_entrada integer, p_salida integer) returns numeric
language sql stable
security definer
set search_path = servicio, pg_temp
as $$
  select (p_entrada * pr.usd_por_millon_entrada + p_salida * pr.usd_por_millon_salida) / 1000000.0 * t.mxn_por_usd
  from servicio.precio_modelo pr, servicio.tope_modelo t
  where pr.modelo = p_modelo and t.unica;
$$;

-- Aparta el costo del peor caso. Devuelve el id de la reserva, o null si no cabe en
-- el tope del mes o del día, o si el modelo no tiene precio. Días y meses en UTC.
create function servicio.reservar_llamada_modelo(p_modelo text) returns bigint
language plpgsql volatile
security definer
set search_path = servicio, pg_temp
as $$
declare
  v_tope  servicio.tope_modelo;
  v_costo numeric;
  v_hoy   date := (now() at time zone 'utc')::date;
  v_mes   numeric;
  v_dia   numeric;
  v_id    bigint;
begin
  perform pg_advisory_xact_lock(hashtext('servicio.consumo_modelo'));

  select * into v_tope from servicio.tope_modelo where unica;
  if not found then
    return null;
  end if;

  v_costo := servicio.costo_llamada_mxn(p_modelo, v_tope.tokens_entrada_max, v_tope.tokens_salida_max);
  if v_costo is null or v_costo <= 0 then
    return null;
  end if;

  select coalesce(sum(greatest(c.reservado_mxn, coalesce(c.costo_real_mxn, 0))), 0),
         coalesce(sum(greatest(c.reservado_mxn, coalesce(c.costo_real_mxn, 0))) filter (where c.dia = v_hoy), 0)
    into v_mes, v_dia
  from servicio.consumo_modelo c
  where c.dia >= date_trunc('month', v_hoy::timestamp)::date;

  if v_mes + v_costo > v_tope.tope_mensual_mxn
     or v_dia + v_costo > v_tope.tope_mensual_mxn * v_tope.fraccion_diaria then
    return null;
  end if;

  insert into servicio.consumo_modelo (dia, modelo, reservado_mxn)
  values (v_hoy, p_modelo, v_costo)
  returning id into v_id;
  return v_id;
end;
$$;

-- Anota el consumo real de una reserva, una sola vez. Con tokens nulos (el proveedor
-- no los reportó) solo marca la fila; lo reservado sigue contando.
create function servicio.registrar_consumo_modelo(p_reserva bigint, p_tokens_entrada integer, p_tokens_salida integer)
returns void
language sql volatile
security definer
set search_path = servicio, pg_temp
as $$
  update servicio.consumo_modelo c
  set tokens_entrada = case when p_tokens_entrada is null then null else greatest(p_tokens_entrada, 0) end,
      tokens_salida  = case when p_tokens_salida is null then null else greatest(p_tokens_salida, 0) end,
      costo_real_mxn = case
        when p_tokens_entrada is null or p_tokens_salida is null then null
        else servicio.costo_llamada_mxn(c.modelo, greatest(p_tokens_entrada, 0), greatest(p_tokens_salida, 0))
      end,
      registrado_en  = now()
  where c.id = p_reserva and c.registrado_en is null;
$$;

alter function servicio.costo_llamada_mxn(text, integer, integer) owner to catalogo_duenio;
alter function servicio.reservar_llamada_modelo(text) owner to catalogo_duenio;
alter function servicio.registrar_consumo_modelo(bigint, integer, integer) owner to catalogo_duenio;

revoke execute on function servicio.costo_llamada_mxn(text, integer, integer) from public;
revoke execute on function servicio.reservar_llamada_modelo(text) from public;
revoke execute on function servicio.registrar_consumo_modelo(bigint, integer, integer) from public;

grant execute on function servicio.reservar_llamada_modelo(text) to agente_lectura;
grant execute on function servicio.registrar_consumo_modelo(bigint, integer, integer) to agente_lectura;
