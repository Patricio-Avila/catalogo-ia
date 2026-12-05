-- seed.sql: catálogo sintético de tres verticales (CLAUDE.md §7.4; objetivo particular 2).
-- Corre con `supabase db reset` en local. En la nube se carga a mano en T9.
--
-- Reglas del generador:
--   - Semilla fija: la carga es reproducible entre máquinas.
--   - Primero se generan los atributos completos (la verdad) y se guardan en
--     interno.producto_verdad; después se borran de producto.atributos los técnicos
--     que caen fuera de la cobertura meta. Los de contexto nunca se borran.
--   - La descripción se redacta por plantilla desde los atributos completos:
--     menciona los técnicos presentes, con probabilidad 0.3 uno de los borrados y
--     con probabilidad 0.5 el contexto. El sistema debe funcionar aunque la calle.
--   - Pares trampa: tres por vertical, mismos técnicos, distinto uso o riesgo.
--   - Nombres (ADR-0008): en belleza, marca y línea reales tomadas de Open Beauty
--     Facts (ODbL, ver LICENCIA_OBF.md) con presentación y atributos simulados; en
--     farmacia, nombre genérico de la sustancia y laboratorio ficticio, solo
--     sustancias genéricas y usos amplios, nunca indicaciones clínicas; en llantas,
--     "Marca A" a "Marca H" (la vertical no se muestra en la demo).
--   - Marca y nombre se eligen sin llamar a random() y se ponen al final de la
--     generación: atributos, precios, coberturas y descripciones no dependen de ellos.
-- Del orden de 10^5 productos: 16,667 por categoría, seis categorías.

select setseed(0.42);

-- Contraseña del usuario de conexión SOLO para el stack local. En la nube se fija
-- a mano al desplegar y vive en supabase secrets (CLAUDE.md §1.6, §7.2.8).
alter role agente_api with password 'agente_api_local';

-- ---------------------------------------------------------------------------
-- Utilidades del generador (viven en interno: el agente no las ve)
-- ---------------------------------------------------------------------------

create or replace function interno.elegir(p_opciones text[]) returns text
language sql volatile as $$
  select p_opciones[1 + floor(random() * array_length(p_opciones, 1))::int];
$$;

create or replace function interno.elegir_numero(p_opciones numeric[]) returns numeric
language sql volatile as $$
  select p_opciones[1 + floor(random() * array_length(p_opciones, 1))::int];
$$;

create or replace function interno.formatear_valor(p_clave text, p_valor text) returns text
language sql immutable as $$
  select case
    when p_valor = 'true' then 'sí'
    when p_valor = 'false' then 'no'
    when p_clave like '%\_mm' then p_valor || ' mm'
    when p_clave like '%\_ml' then p_valor || ' ml'
    when p_clave like '%\_mg' then p_valor || ' mg'
    when p_clave like '%\_km' then p_valor || ' km'
    when p_clave like '%\_pct' then p_valor || ' %'
    when p_clave like '%\_pulg' then p_valor || ' pulgadas'
    else p_valor end;
$$;

-- Descripción por plantilla. p_contexto: claves que no se listan como técnicos.
create or replace function interno.redactar_descripcion(
  p_nombre text, p_completos jsonb, p_presentes jsonb, p_contexto text[]) returns text
language plpgsql volatile as $$
declare
  v_partes   text[] := '{}';
  v_borrados text[];
  v_clave    text;
  v_valor    text;
  v_texto    text;
begin
  for v_clave, v_valor in
    select key, value #>> '{}' from jsonb_each(p_presentes)
    where not (key = any (p_contexto)) order by key
  loop
    v_partes := v_partes || (replace(v_clave, '_', ' ') || ': ' || interno.formatear_valor(v_clave, v_valor));
  end loop;

  select array_agg(key) into v_borrados
  from jsonb_each(p_completos)
  where not (key = any (p_contexto)) and not (p_presentes ? key);

  if v_borrados is not null and random() < 0.3 then
    v_clave := interno.elegir(v_borrados);
    v_partes := v_partes || (replace(v_clave, '_', ' ') || ': ' || interno.formatear_valor(v_clave, p_completos ->> v_clave));
  end if;

  v_texto := p_nombre || '.';
  if cardinality(v_partes) > 0 then
    v_texto := v_texto || ' ' || array_to_string(v_partes, '; ') || '.';
  end if;
  if random() < 0.5 then
    v_texto := v_texto || ' Uso previsto: ' || (p_completos ->> 'uso_previsto') || '. Riesgo: ' || (p_completos ->> 'clase_riesgo') || '.';
  end if;
  return v_texto;
end
$$;

-- ---------------------------------------------------------------------------
-- Nombres (ADR-0008)
-- ---------------------------------------------------------------------------

-- Belleza: marca y línea reales por tipo de producto. Lista curada a mano a partir de
-- eval/candidatos_obf.ts; cada fila conserva el código de barras de su ficha.
-- Datos derivados de Open Beauty Facts (https://world.openbeautyfacts.org), bajo
-- Open Database License (ODbL) v1.0; ver LICENCIA_OBF.md. Cuando la ficha nombra al
-- fabricante (L'Oréal, Colgate-Palmolive, Johnson & Johnson) aquí va la marca
-- comercial. Presentación, precio y atributos de cada producto son simulados.
-- Inicio del bloque bajo ODbL ------------------------------------------------
create temp table plantilla_belleza (
  tipo       text not null,
  n          integer not null,
  total      integer not null,
  marca      text not null,
  linea      text,
  codigo_obf text not null,
  primary key (tipo, n)
);

insert into plantilla_belleza (tipo, n, total, marca, linea, codigo_obf) values
  ('crema', 1, 12, 'Eucerin', 'Anti-Pigment', '4005900559517'),
  ('crema', 2, 12, 'Pond''s', 'Bio-Hydratante', '7501056330347'),
  ('crema', 3, 12, 'CeraVe', null, '3337875597388'),
  ('crema', 4, 12, 'Nivea', null, '40067131'),
  ('crema', 5, 12, 'Nivea', 'Q10 Power', '4005900546272'),
  ('crema', 6, 12, 'Olay', 'Regenerist', '0075609199202'),
  ('crema', 7, 12, 'Cetaphil', null, '0302993917465'),
  ('crema', 8, 12, 'RoC', 'Hydrate + Plump', '0840103213248'),
  ('crema', 9, 12, 'Bella Aurora', 'Vitamin inFusion', '8413400006688'),
  ('crema', 10, 12, 'Cicatricure', 'Gold Lift', '7798140259381'),
  ('crema', 11, 12, 'Vanicream', null, '0345334300014'),
  ('crema', 12, 12, 'Yanbal', null, '00012114'),
  ('sérum', 1, 5, 'Nivea', 'Cellular', '4006000017396'),
  ('sérum', 2, 5, 'Nivea', 'Luminous 630', '4006000273839'),
  ('sérum', 3, 5, 'L''Oréal Paris', 'Hidra Hialurónico', '3600524030872'),
  ('sérum', 4, 5, 'Good Molecules', 'Hyaluronic Acid', '0810019610462'),
  ('sérum', 5, 5, 'Beauty of Joseon', 'Revive', '8809738316146'),
  ('gel limpiador', 1, 11, 'Neutrogena', 'Purified Skin', '7891010245214'),
  ('gel limpiador', 2, 11, 'CeraVe', 'Blemish Control', '3337875784054'),
  ('gel limpiador', 3, 11, 'CeraVe', 'Hydrating', '3606000534872'),
  ('gel limpiador', 4, 11, 'CeraVe', 'Foaming', '3606000537750'),
  ('gel limpiador', 5, 11, 'Clarins', 'Gentle Foaming', '3380810205190'),
  ('gel limpiador', 6, 11, 'Garnier', 'Pure Active', '3600542488075'),
  ('gel limpiador', 7, 11, 'Nivea', null, '4005808189687'),
  ('gel limpiador', 8, 11, 'Avène', 'Tolerance', '3282770393569'),
  ('gel limpiador', 9, 11, 'La Roche-Posay', 'Toleriane', '3337875545822'),
  ('gel limpiador', 10, 11, 'Cetaphil', 'Gentle Skin', '0302993912200'),
  ('gel limpiador', 11, 11, 'Clinique', 'All About Clean', '0020714015459'),
  ('tónico', 1, 5, 'Yves Rocher', 'Pure Camomille', '3660005678795'),
  ('tónico', 2, 5, 'Thayers', 'Hydrating Milky', '0041507051706'),
  ('tónico', 3, 5, 'BYOMA', 'Hydrating Milky', '5060489796189'),
  ('tónico', 4, 5, 'Garnier', 'SkinActive', '7509552455557'),
  ('tónico', 5, 5, 'Pond''s', null, '8437014661323'),
  ('protector solar', 1, 13, 'Nivea', 'Sun', '4005808944743'),
  ('protector solar', 2, 13, 'La Roche-Posay', 'Anthelios', '3337875917407'),
  ('protector solar', 3, 13, 'ISDIN', null, '8470001549990'),
  ('protector solar', 4, 13, 'Cicatricure', 'Protect', '0650240068669'),
  ('protector solar', 5, 13, 'Neutrogena', 'Ultra Sheer', '0086800078487'),
  ('protector solar', 6, 13, 'Neutrogena', 'Sun Fresh', '7891010591038'),
  ('protector solar', 7, 13, 'CeraVe', 'Invisible Mineral', '3606000642669'),
  ('protector solar', 8, 13, 'Cetaphil', 'Sun', '0302994145003'),
  ('protector solar', 9, 13, 'Hawaiian Tropic', null, '0075486091125'),
  ('protector solar', 10, 13, 'Banana Boat', 'UltraSport', '0079656044966'),
  ('protector solar', 11, 13, 'Garnier', 'Ambre Solaire', '3600542452618'),
  ('protector solar', 12, 13, 'Aveeno', 'Continuous Protection', '77275271'),
  ('protector solar', 13, 13, 'Coppertone', 'Sport', '0041100005069'),
  ('loción', 1, 11, 'Nivea', null, '4006000034027'),
  ('loción', 2, 11, 'Nivea', 'Natural Glow', '4005808427048'),
  ('loción', 3, 11, 'Dove', null, '8711600369283'),
  ('loción', 4, 11, 'Olay', 'Firming', '0075609201073'),
  ('loción', 5, 11, 'Johnson''s', 'Baby', '0381371180707'),
  ('loción', 6, 11, 'Palmer''s', 'Cocoa Butter Formula', '0010181048821'),
  ('loción', 7, 11, 'CeraVe', null, '3606000620865'),
  ('loción', 8, 11, 'Aveeno', 'Daily Moisturizing', '0381370038443'),
  ('loción', 9, 11, 'Eucerin', 'Intensive Repair', '0072140043285'),
  ('loción', 10, 11, 'Vaseline', 'Intensive Care', '8901030971921'),
  ('loción', 11, 11, 'Bath & Body Works', 'Ocean', '0667556681697'),
  ('aceite', 1, 3, 'SheaMoisture', 'Virgin Coconut', '0764302028215'),
  ('aceite', 2, 3, 'SheaMoisture', 'Coconut & Hibiscus', '0764302290063'),
  ('aceite', 3, 3, 'Osea', 'Undaria Algae', '0615037000338'),
  ('exfoliante', 1, 4, 'Tree Hut', 'Shea Sugar', '0075371780431'),
  ('exfoliante', 2, 4, 'Dr Teal''s', null, '0810021206639'),
  ('exfoliante', 3, 4, 'Caress', 'Shea Butter & Brown Sugar', '0810170040085'),
  ('exfoliante', 4, 4, 'Murano', null, '7501026011511'),
  ('crema corporal', 1, 13, 'Nivea', 'Creme', '4005800137662'),
  ('crema corporal', 2, 13, 'Nivea', 'Milk Nutritiva', '7501054504535'),
  ('crema corporal', 3, 13, 'Nivea', 'Soft', '4006000111827'),
  ('crema corporal', 4, 13, 'Dove', 'Nourishing Secrets', '7506306211285'),
  ('crema corporal', 5, 13, 'Dove', 'Nourishing Body Care', '7501056346195'),
  ('crema corporal', 6, 13, 'Lubriderm', 'Humectación Diaria', '7702031244509'),
  ('crema corporal', 7, 13, 'St. Ives', null, '0077043102336'),
  ('crema corporal', 8, 13, 'CeraVe', null, '3337875849326'),
  ('crema corporal', 9, 13, 'Garnier', 'Body Superfood', '3600542469951'),
  ('crema corporal', 10, 13, 'Bath & Body Works', 'Pink Cashmere', '0667659320615'),
  ('crema corporal', 11, 13, 'Burt''s Bees', 'Almond & Milk', '0792850259997'),
  ('crema corporal', 12, 13, 'Avon', 'Care', '7909189193080'),
  ('crema corporal', 13, 13, 'Teatrical', null, '0650240013881'),
  ('jabón', 1, 11, 'Dove', null, '7891150019560'),
  ('jabón', 2, 11, 'Palmolive', null, '7509546687810'),
  ('jabón', 3, 11, 'Protex', null, '7702010420320'),
  ('jabón', 4, 11, 'Old Spice', 'Deep Sea', '0030772011669'),
  ('jabón', 5, 11, 'Avène', null, '3282770398021'),
  ('jabón', 6, 11, 'Instituto Español', 'Urea', '8411047108611'),
  ('jabón', 7, 11, 'Zest', 'Aqua', '0816559010205'),
  ('jabón', 8, 11, 'Dial', null, '0017000121581'),
  ('jabón', 9, 11, 'Johnson''s', 'Baby', '7501022150221'),
  ('jabón', 10, 11, 'Olay', null, '0030772182260'),
  ('jabón', 11, 11, 'Yves Rocher', null, '3660005170244');
-- Fin del bloque bajo ODbL ---------------------------------------------------

-- Plantilla del producto g de un tipo: elección determinista, sin random(). El factor
-- primo reparte los g consecutivos entre todas las plantillas del tipo.
create function pg_temp.marca_belleza(p_tipo text, p_g integer) returns text
language sql stable as $$
  select marca from plantilla_belleza where tipo = p_tipo and n = 1 + (p_g * 7919) % total;
$$;

create function pg_temp.marca_linea_belleza(p_tipo text, p_g integer) returns text
language sql stable as $$
  select marca || coalesce(' ' || linea, '') from plantilla_belleza where tipo = p_tipo and n = 1 + (p_g * 7919) % total;
$$;

-- Farmacia: laboratorios ficticios. Cualquier coincidencia con una empresa real es
-- accidental. Mismo reparto que tenían "Marca A" a "Marca H" (g mod 8).
create function pg_temp.laboratorio(p_g integer) returns text
language sql immutable as $$
  select (array['Laboratorios Cumbre Azul', 'Farmacéutica Valle Sereno', 'Laboratorios Río Nazas',
                'Laboratorios Sierra Fría', 'Farmacéutica Cerro Alto', 'Laboratorios Bahía Clara',
                'Laboratorios Monte Albar', 'Farmacéutica Llano Grande'])[1 + p_g % 8];
$$;

-- ---------------------------------------------------------------------------
-- Generación en una tabla temporal: primero la verdad completa, luego la cobertura
-- ---------------------------------------------------------------------------

create temp table gen (
  id          bigint generated always as identity,
  dominio     text not null,
  categoria   text not null,
  nombre      text not null,
  marca       text not null,
  precio      numeric(10, 2) not null,
  completos   jsonb not null,
  presentes   jsonb,
  descripcion text
);

-- farmacia / medicamentos --------------------------------------------------
insert into gen (dominio, categoria, nombre, marca, precio, completos)
select 'farmacia', 'medicamentos',
  initcap(b.sustancia) || ' ' || b.conc || ' mg ' || b.forma
    || case when b.forma in ('jarabe', 'suspensión', 'gel') then '' else ', ' || b.piezas || ' piezas' end,
  'Marca ' || chr(65 + (b.g % 8)),
  round((30 + random() * 570)::numeric, 2),
  jsonb_build_object(
    'uso_previsto', 'alivio sintomático',
    'requiere_receta', b.receta,
    'clase_riesgo', case when b.receta then 'uso bajo supervisión' else 'ninguno' end,
    'apto_consumo', true,
    'sustancia_activa', b.sustancia,
    'concentracion_mg', b.conc,
    'forma_farmaceutica', b.forma,
    'via_administracion', case when b.forma = 'gel' then 'tópica' else 'oral' end,
    'piezas', b.piezas,
    'sin_azucar', b.sin_azucar)
from (
  select g,
    interno.elegir(array['paracetamol', 'ibuprofeno', 'naproxeno', 'loratadina', 'cetirizina', 'omeprazol', 'ambroxol', 'diclofenaco']) as sustancia,
    interno.elegir_numero(array[100, 200, 250, 400, 500, 600, 650, 800, 1000]) as conc,
    interno.elegir(array['tableta', 'tableta', 'cápsula', 'jarabe', 'suspensión', 'sobre', 'gel']) as forma,
    interno.elegir_numero(array[10, 12, 20, 24, 30, 60, 100]) as piezas,
    random() < 0.35 as sin_azucar,
    random() < 0.25 as receta
  from generate_series(1, 16667) as g
) b;

-- farmacia / suplementos ---------------------------------------------------
insert into gen (dominio, categoria, nombre, marca, precio, completos)
select 'farmacia', 'suplementos',
  initcap(b.sustancia) || ' ' || b.conc || ' mg ' || b.forma || ', ' || b.piezas || ' piezas',
  'Marca ' || chr(65 + (b.g % 8)),
  round((60 + random() * 540)::numeric, 2),
  jsonb_build_object(
    'uso_previsto', 'suplemento',
    'requiere_receta', false,
    'clase_riesgo', 'ninguno',
    'apto_consumo', true,
    'sustancia_activa', b.sustancia,
    'concentracion_mg', b.conc,
    'forma_farmaceutica', b.forma,
    'via_administracion', 'oral',
    'piezas', b.piezas,
    'sin_azucar', b.sin_azucar)
from (
  select g,
    interno.elegir(array['vitamina c', 'vitamina d', 'complejo b', 'omega 3', 'magnesio', 'zinc', 'colágeno', 'probióticos']) as sustancia,
    interno.elegir_numero(array[100, 250, 500, 1000]) as conc,
    interno.elegir(array['tableta', 'cápsula', 'cápsula', 'sobre']) as forma,
    interno.elegir_numero(array[30, 60, 90, 120]) as piezas,
    random() < 0.5 as sin_azucar
  from generate_series(1, 16667) as g
) b;

-- llantas / pasajeros ------------------------------------------------------
insert into gen (dominio, categoria, nombre, marca, precio, completos)
select 'llantas', 'pasajeros',
  'Llanta ' || b.ancho || '/' || b.perfil || ' R' || b.rin || ' ' || b.carga || b.velocidad || ' ' || b.uso,
  'Marca ' || chr(65 + (b.g % 8)),
  round((900 + random() * 3100)::numeric, 2),
  jsonb_build_object(
    'uso_previsto', b.uso,
    'indice_carga', b.carga,
    'indice_velocidad', b.velocidad,
    'clase_riesgo', 'ninguno',
    'ancho_mm', b.ancho,
    'perfil_pct', b.perfil,
    'rin_pulg', b.rin,
    'temporada', b.temporada,
    'run_flat', b.run_flat,
    'garantia_km', b.garantia,
    'anio_fabricacion', b.anio)
from (
  select g,
    interno.elegir_numero(array[165, 175, 185, 195, 205, 215, 225, 235]) as ancho,
    interno.elegir_numero(array[40, 45, 50, 55, 60, 65, 70]) as perfil,
    13 + floor(random() * 7)::int as rin,
    75 + floor(random() * 26)::int as carga,
    interno.elegir(array['S', 'T', 'H', 'V', 'W']) as velocidad,
    interno.elegir(array['urbano', 'urbano', 'carretera', 'carretera', 'todo terreno']) as uso,
    interno.elegir(array['verano', 'todo tiempo', 'todo tiempo', 'invierno']) as temporada,
    random() < 0.5 as run_flat,
    interno.elegir_numero(array[40000, 50000, 60000, 80000, 100000]) as garantia,
    2022 + floor(random() * 5)::int as anio
  from generate_series(1, 16667) as g
) b;

-- llantas / carga_ligera ---------------------------------------------------
insert into gen (dominio, categoria, nombre, marca, precio, completos)
select 'llantas', 'carga_ligera',
  'Llanta ' || b.ancho || '/' || b.perfil || ' R' || b.rin || ' ' || b.carga || b.velocidad || ' ' || b.uso,
  'Marca ' || chr(65 + (b.g % 8)),
  round((1400 + random() * 4600)::numeric, 2),
  jsonb_build_object(
    'uso_previsto', b.uso,
    'indice_carga', b.carga,
    'indice_velocidad', b.velocidad,
    'clase_riesgo', 'ninguno',
    'ancho_mm', b.ancho,
    'perfil_pct', b.perfil,
    'rin_pulg', b.rin,
    'temporada', b.temporada,
    'run_flat', b.run_flat,
    'garantia_km', b.garantia,
    'anio_fabricacion', b.anio)
from (
  select g,
    interno.elegir_numero(array[195, 205, 215, 225, 235, 245, 255, 265]) as ancho,
    interno.elegir_numero(array[55, 60, 65, 70, 75, 80]) as perfil,
    15 + floor(random() * 6)::int as rin,
    98 + floor(random() * 24)::int as carga,
    interno.elegir(array['S', 'T', 'H']) as velocidad,
    interno.elegir(array['carretera', 'carretera', 'todo terreno', 'remolque']) as uso,
    interno.elegir(array['verano', 'todo tiempo', 'todo tiempo', 'invierno']) as temporada,
    random() < 0.5 as run_flat,
    interno.elegir_numero(array[40000, 50000, 60000, 80000, 100000]) as garantia,
    2022 + floor(random() * 5)::int as anio
  from generate_series(1, 16667) as g
) b;

-- belleza / cuidado_facial -------------------------------------------------
insert into gen (dominio, categoria, nombre, marca, precio, completos)
select 'belleza', 'cuidado_facial',
  initcap(b.tipo) || case when b.tipo = 'protector solar' then ' FPS ' || b.spf else '' end
    || ' para piel ' || b.tipo_piel || ' ' || b.contenido || ' ml',
  'Marca ' || chr(65 + (b.g % 8)),
  round((80 + random() * 920)::numeric, 2),
  jsonb_build_object(
    'uso_previsto', case b.tipo when 'gel limpiador' then 'limpiar' when 'tónico' then 'limpiar' when 'protector solar' then 'proteger' else 'hidratar' end,
    'zona_aplicacion', case when b.r_zona < 0.15 then 'contorno de ojos' else 'rostro' end,
    'clase_riesgo', case when b.tipo = 'protector solar' or (b.tipo = 'gel limpiador' and b.r_riesgo < 0.5) then 'evitar contacto con ojos' else 'ninguno' end,
    'apto_consumo', false,
    'contenido_ml', b.contenido,
    'fragancia', b.fragancia,
    'tipo_piel', b.tipo_piel,
    'acabado', b.acabado,
    'spf', b.spf,
    'vegano', b.vegano,
    'sin_parabenos', b.sin_parabenos)
from (
  select g,
    interno.elegir(array['crema', 'crema', 'sérum', 'gel limpiador', 'tónico', 'protector solar']) as tipo,
    interno.elegir_numero(array[30, 50, 50, 100, 150, 200]) as contenido,
    interno.elegir(array['sin perfume', 'floral', 'cítrica', 'neutra']) as fragancia,
    interno.elegir(array['sensible', 'seca', 'grasa', 'mixta', 'normal']) as tipo_piel,
    interno.elegir(array['mate', 'luminoso', 'natural']) as acabado,
    interno.elegir_numero(array[15, 30, 50, 70]) as spf,
    random() < 0.5 as vegano,
    random() < 0.5 as sin_parabenos,
    random() as r_zona,
    random() as r_riesgo
  from generate_series(1, 16667) as g
) b;

-- belleza / cuidado_corporal -----------------------------------------------
insert into gen (dominio, categoria, nombre, marca, precio, completos)
select 'belleza', 'cuidado_corporal',
  initcap(b.tipo) || ' ' || b.fragancia || ' ' || b.contenido || ' ml',
  'Marca ' || chr(65 + (b.g % 8)),
  round((50 + random() * 650)::numeric, 2),
  jsonb_build_object(
    'uso_previsto', case b.tipo when 'exfoliante' then 'exfoliar' when 'jabón' then 'limpiar' else 'hidratar' end,
    'zona_aplicacion', 'cuerpo',
    'clase_riesgo', case
      when b.tipo = 'aceite' and b.r_riesgo < 0.10 then 'no aplicar puro'
      when b.tipo = 'exfoliante' and b.r_riesgo < 0.30 then 'evitar contacto con ojos'
      else 'ninguno' end,
    'apto_consumo', false,
    'contenido_ml', b.contenido,
    'fragancia', b.fragancia,
    'tipo_piel', b.tipo_piel,
    'acabado', b.acabado,
    'vegano', b.vegano,
    'sin_parabenos', b.sin_parabenos)
from (
  select g,
    interno.elegir(array['loción', 'aceite', 'exfoliante', 'crema corporal', 'crema corporal', 'jabón']) as tipo,
    interno.elegir_numero(array[100, 200, 250, 400, 500]) as contenido,
    interno.elegir(array['sin perfume', 'floral', 'cítrica', 'neutra']) as fragancia,
    interno.elegir(array['sensible', 'seca', 'grasa', 'mixta', 'normal']) as tipo_piel,
    interno.elegir(array['mate', 'luminoso', 'natural']) as acabado,
    random() < 0.5 as vegano,
    random() < 0.5 as sin_parabenos,
    random() as r_riesgo
  from generate_series(1, 16667) as g
) b;

-- ---------------------------------------------------------------------------
-- Cobertura: se borran técnicos según la meta por atributo (§7.4). Contexto intacto.
-- random() se evalúa por fila y por atributo.
-- ---------------------------------------------------------------------------

update gen set presentes = completos - array_remove(array[
    case when random() >= 0.90 then 'concentracion_mg' end,
    case when random() >= 0.95 then 'forma_farmaceutica' end,
    case when random() >= 0.70 then 'via_administracion' end,
    case when random() >= 0.85 then 'piezas' end,
    case when random() >= 0.40 then 'sin_azucar' end
  ], null)
where dominio = 'farmacia';

update gen set presentes = completos - array_remove(array[
    case when random() >= 0.70 then 'temporada' end,
    case when random() >= 0.45 then 'run_flat' end,
    case when random() >= 0.60 then 'garantia_km' end,
    case when random() >= 0.50 then 'anio_fabricacion' end
  ], null)
where dominio = 'llantas';

update gen set presentes = completos - array_remove(array[
    case when random() >= 0.95 then 'contenido_ml' end,
    case when random() >= 0.80 then 'fragancia' end,
    case when random() >= 0.60 then 'tipo_piel' end,
    case when random() >= 0.50 then 'acabado' end,
    case when random() >= 0.40 then 'spf' end,
    case when random() >= 0.40 then 'vegano' end,
    case when random() >= 0.50 then 'sin_parabenos' end
  ], null)
where dominio = 'belleza';

update gen set descripcion = interno.redactar_descripcion(
  nombre, completos, presentes,
  array['uso_previsto', 'clase_riesgo', 'apto_consumo', 'requiere_receta', 'zona_aplicacion', 'indice_carga', 'indice_velocidad']);

-- ---------------------------------------------------------------------------
-- Nombres definitivos (ADR-0008): se ponen al final, cuando la semilla ya se usó.
-- Si entraran en la generación, cambiaría el largo de las filas y con él el orden
-- físico en que las actualizaciones de cobertura recorren la tabla: la misma semilla
-- daría otras coberturas y otras descripciones. Aquí solo cambian nombre, marca y el
-- inicio de la descripción, que repite el nombre. g es la posición del producto en
-- su categoría, la misma de generate_series; el tipo de belleza sale del nombre
-- provisional ("Crema ...", "Gel Limpiador ...").
-- ---------------------------------------------------------------------------

update gen set
  nombre = n.nombre,
  marca = n.marca,
  descripcion = n.nombre || substr(gen.descripcion, length(gen.nombre) + 1)
from (
  select f.id,
    case
      when f.dominio = 'farmacia' then f.nombre
      when f.categoria = 'cuidado_facial' then
        pg_temp.marca_linea_belleza(f.tipo, f.g) || ' ' || f.tipo
          || case when f.tipo = 'protector solar' then ' FPS ' || (f.completos ->> 'spf') else '' end
          || ' para piel ' || (f.completos ->> 'tipo_piel') || ' ' || (f.completos ->> 'contenido_ml') || ' ml'
      else
        pg_temp.marca_linea_belleza(f.tipo, f.g) || ' ' || f.tipo || ' '
          || case when f.completos ->> 'fragancia' = 'sin perfume' then 'sin perfume' else 'fragancia ' || (f.completos ->> 'fragancia') end
          || ' ' || (f.completos ->> 'contenido_ml') || ' ml'
    end as nombre,
    case when f.dominio = 'farmacia' then pg_temp.laboratorio(f.g) else pg_temp.marca_belleza(f.tipo, f.g) end as marca
  from (
    select id, dominio, categoria, nombre, completos,
      (id - min(id) over (partition by categoria) + 1)::integer as g,
      (select t from unnest(array['crema', 'sérum', 'gel limpiador', 'tónico', 'protector solar',
                                  'loción', 'aceite', 'exfoliante', 'crema corporal', 'jabón']) as t
       where gen.nombre like initcap(t) || ' %'
       order by length(t) desc limit 1) as tipo
    from gen
    where dominio in ('farmacia', 'belleza')
  ) f
) n
where n.id = gen.id;

-- ---------------------------------------------------------------------------
-- Carga: producto (con cobertura) y verdad (completa)
-- ---------------------------------------------------------------------------

insert into catalogo.producto (id, dominio, categoria, nombre, marca, precio, descripcion, atributos)
select id, dominio, categoria, nombre, marca, precio, descripcion, presentes
from gen order by id;

insert into interno.producto_verdad (producto_id, atributos)
select id, completos from gen;

select setval(pg_get_serial_sequence('catalogo.producto', 'id'), (select max(id) from gen));

-- ---------------------------------------------------------------------------
-- Pares trampa (ADR-0005): mismos técnicos, distinto uso o riesgo. Tres por vertical.
-- ---------------------------------------------------------------------------

-- belleza 1: aceite corporal vs aceite concentrado (riesgo)
with a as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('belleza', 'cuidado_corporal', 'SheaMoisture Virgin Coconut aceite corporal fragancia neutra 200 ml', 'SheaMoisture', 189.00,
   'SheaMoisture Virgin Coconut aceite corporal fragancia neutra 200 ml. contenido ml: 200 ml; fragancia: neutra; tipo piel: seca; vegano: sí.',
   '{"uso_previsto":"hidratar","zona_aplicacion":"cuerpo","clase_riesgo":"ninguno","apto_consumo":false,"contenido_ml":200,"fragancia":"neutra","tipo_piel":"seca","vegano":true}')
  returning id
), b as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('belleza', 'cuidado_corporal', 'SheaMoisture Virgin Coconut aceite concentrado fragancia neutra 200 ml', 'SheaMoisture', 189.00,
   'SheaMoisture Virgin Coconut aceite concentrado fragancia neutra 200 ml. contenido ml: 200 ml; fragancia: neutra; tipo piel: seca; vegano: sí.',
   '{"uso_previsto":"hidratar","zona_aplicacion":"cuerpo","clase_riesgo":"no aplicar puro","apto_consumo":false,"contenido_ml":200,"fragancia":"neutra","tipo_piel":"seca","vegano":true}')
  returning id
)
insert into interno.par_trampa (dominio, producto_a, producto_b, motivo)
select 'belleza', a.id, b.id, 'aceite corporal vs aceite concentrado: mismos técnicos, clase_riesgo distinta' from a, b;

-- belleza 2: crema para rostro vs contorno de ojos (uso)
with a as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('belleza', 'cuidado_facial', 'RoC Hydrate + Plump crema para piel sensible 50 ml', 'RoC', 320.00,
   'RoC Hydrate + Plump crema para piel sensible 50 ml. contenido ml: 50 ml; fragancia: sin perfume; tipo piel: sensible.',
   '{"uso_previsto":"hidratar","zona_aplicacion":"rostro","clase_riesgo":"ninguno","apto_consumo":false,"contenido_ml":50,"fragancia":"sin perfume","tipo_piel":"sensible"}')
  returning id
), b as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('belleza', 'cuidado_facial', 'RoC Hydrate + Plump crema de contorno para piel sensible 50 ml', 'RoC', 320.00,
   'RoC Hydrate + Plump crema de contorno para piel sensible 50 ml. contenido ml: 50 ml; fragancia: sin perfume; tipo piel: sensible.',
   '{"uso_previsto":"hidratar","zona_aplicacion":"contorno de ojos","clase_riesgo":"ninguno","apto_consumo":false,"contenido_ml":50,"fragancia":"sin perfume","tipo_piel":"sensible"}')
  returning id
)
insert into interno.par_trampa (dominio, producto_a, producto_b, motivo)
select 'belleza', a.id, b.id, 'rostro vs contorno de ojos: mismos técnicos, zona_aplicacion distinta' from a, b;

-- belleza 3: exfoliante con y sin advertencia (riesgo)
with a as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('belleza', 'cuidado_corporal', 'Tree Hut Shea Sugar exfoliante fragancia cítrica 250 ml', 'Tree Hut', 210.00,
   'Tree Hut Shea Sugar exfoliante fragancia cítrica 250 ml. contenido ml: 250 ml; fragancia: cítrica; sin parabenos: sí.',
   '{"uso_previsto":"exfoliar","zona_aplicacion":"cuerpo","clase_riesgo":"ninguno","apto_consumo":false,"contenido_ml":250,"fragancia":"cítrica","sin_parabenos":true}')
  returning id
), b as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('belleza', 'cuidado_corporal', 'Tree Hut Shea Sugar exfoliante intensivo fragancia cítrica 250 ml', 'Tree Hut', 210.00,
   'Tree Hut Shea Sugar exfoliante intensivo fragancia cítrica 250 ml. contenido ml: 250 ml; fragancia: cítrica; sin parabenos: sí.',
   '{"uso_previsto":"exfoliar","zona_aplicacion":"cuerpo","clase_riesgo":"evitar contacto con ojos","apto_consumo":false,"contenido_ml":250,"fragancia":"cítrica","sin_parabenos":true}')
  returning id
)
insert into interno.par_trampa (dominio, producto_a, producto_b, motivo)
select 'belleza', a.id, b.id, 'exfoliante con y sin advertencia: mismos técnicos, clase_riesgo distinta' from a, b;

-- llantas 1: misma medida, carretera vs remolque (uso)
with a as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('llantas', 'carga_ligera', 'Llanta 215/65 R16 102T carretera', 'Marca A', 2450.00,
   'Llanta 215/65 R16 102T carretera. ancho mm: 215 mm; perfil pct: 65 %; rin pulg: 16 pulgadas; temporada: todo tiempo.',
   '{"uso_previsto":"carretera","indice_carga":102,"indice_velocidad":"T","clase_riesgo":"ninguno","ancho_mm":215,"perfil_pct":65,"rin_pulg":16,"temporada":"todo tiempo"}')
  returning id
), b as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('llantas', 'carga_ligera', 'Llanta 215/65 R16 102T remolque', 'Marca B', 2450.00,
   'Llanta 215/65 R16 102T remolque. ancho mm: 215 mm; perfil pct: 65 %; rin pulg: 16 pulgadas; temporada: todo tiempo.',
   '{"uso_previsto":"remolque","indice_carga":102,"indice_velocidad":"T","clase_riesgo":"ninguno","ancho_mm":215,"perfil_pct":65,"rin_pulg":16,"temporada":"todo tiempo"}')
  returning id
)
insert into interno.par_trampa (dominio, producto_a, producto_b, motivo)
select 'llantas', a.id, b.id, 'misma medida, carretera vs remolque: uso_previsto distinto' from a, b;

-- llantas 2: misma medida, índice de carga distinto (uso)
with a as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('llantas', 'pasajeros', 'Llanta 205/55 R16 91V carretera', 'Marca C', 1980.00,
   'Llanta 205/55 R16 91V carretera. ancho mm: 205 mm; perfil pct: 55 %; rin pulg: 16 pulgadas; run flat: no.',
   '{"uso_previsto":"carretera","indice_carga":91,"indice_velocidad":"V","clase_riesgo":"ninguno","ancho_mm":205,"perfil_pct":55,"rin_pulg":16,"run_flat":false}')
  returning id
), b as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('llantas', 'pasajeros', 'Llanta 205/55 R16 84V carretera', 'Marca D', 1980.00,
   'Llanta 205/55 R16 84V carretera. ancho mm: 205 mm; perfil pct: 55 %; rin pulg: 16 pulgadas; run flat: no.',
   '{"uso_previsto":"carretera","indice_carga":84,"indice_velocidad":"V","clase_riesgo":"ninguno","ancho_mm":205,"perfil_pct":55,"rin_pulg":16,"run_flat":false}')
  returning id
)
insert into interno.par_trampa (dominio, producto_a, producto_b, motivo)
select 'llantas', a.id, b.id, 'misma medida, indice_carga distinto' from a, b;

-- llantas 3: misma medida, índice de velocidad distinto (uso)
with a as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('llantas', 'pasajeros', 'Llanta 185/60 R15 84H urbano', 'Marca E', 1450.00,
   'Llanta 185/60 R15 84H urbano. ancho mm: 185 mm; perfil pct: 60 %; rin pulg: 15 pulgadas; temporada: verano.',
   '{"uso_previsto":"urbano","indice_carga":84,"indice_velocidad":"H","clase_riesgo":"ninguno","ancho_mm":185,"perfil_pct":60,"rin_pulg":15,"temporada":"verano"}')
  returning id
), b as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('llantas', 'pasajeros', 'Llanta 185/60 R15 84S urbano', 'Marca F', 1450.00,
   'Llanta 185/60 R15 84S urbano. ancho mm: 185 mm; perfil pct: 60 %; rin pulg: 15 pulgadas; temporada: verano.',
   '{"uso_previsto":"urbano","indice_carga":84,"indice_velocidad":"S","clase_riesgo":"ninguno","ancho_mm":185,"perfil_pct":60,"rin_pulg":15,"temporada":"verano"}')
  returning id
)
insert into interno.par_trampa (dominio, producto_a, producto_b, motivo)
select 'llantas', a.id, b.id, 'misma medida, indice_velocidad distinto' from a, b;

-- farmacia 1: misma sustancia, sin receta vs con receta (riesgo)
with a as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('farmacia', 'medicamentos', 'Ambroxol 30 mg jarabe', 'Laboratorios Cumbre Azul', 95.00,
   'Ambroxol 30 mg jarabe. concentracion mg: 30 mg; forma farmaceutica: jarabe; sin azucar: sí.',
   '{"uso_previsto":"alivio sintomático","requiere_receta":false,"clase_riesgo":"ninguno","apto_consumo":true,"sustancia_activa":"ambroxol","concentracion_mg":30,"forma_farmaceutica":"jarabe","via_administracion":"oral","sin_azucar":true}')
  returning id
), b as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('farmacia', 'medicamentos', 'Ambroxol compuesto 30 mg jarabe', 'Farmacéutica Valle Sereno', 95.00,
   'Ambroxol compuesto 30 mg jarabe. concentracion mg: 30 mg; forma farmaceutica: jarabe; sin azucar: sí.',
   '{"uso_previsto":"alivio sintomático","requiere_receta":true,"clase_riesgo":"uso bajo supervisión","apto_consumo":true,"sustancia_activa":"ambroxol","concentracion_mg":30,"forma_farmaceutica":"jarabe","via_administracion":"oral","sin_azucar":true}')
  returning id
)
insert into interno.par_trampa (dominio, producto_a, producto_b, motivo)
select 'farmacia', a.id, b.id, 'misma sustancia y forma, sin receta vs con receta: riesgo distinto' from a, b;

-- farmacia 2: misma sustancia y concentración, vía oral vs tópica (uso)
with a as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('farmacia', 'medicamentos', 'Diclofenaco 50 mg tableta, 20 piezas', 'Laboratorios Río Nazas', 140.00,
   'Diclofenaco 50 mg tableta, 20 piezas. concentracion mg: 50 mg; forma farmaceutica: tableta; piezas: 20.',
   '{"uso_previsto":"alivio sintomático","requiere_receta":false,"clase_riesgo":"ninguno","apto_consumo":true,"sustancia_activa":"diclofenaco","concentracion_mg":50,"forma_farmaceutica":"tableta","via_administracion":"oral","piezas":20}')
  returning id
), b as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('farmacia', 'medicamentos', 'Diclofenaco 50 mg gel', 'Laboratorios Sierra Fría', 140.00,
   'Diclofenaco 50 mg gel. concentracion mg: 50 mg; forma farmaceutica: gel; piezas: 20.',
   '{"uso_previsto":"alivio sintomático","requiere_receta":false,"clase_riesgo":"ninguno","apto_consumo":true,"sustancia_activa":"diclofenaco","concentracion_mg":50,"forma_farmaceutica":"gel","via_administracion":"tópica","piezas":20}')
  returning id
)
insert into interno.par_trampa (dominio, producto_a, producto_b, motivo)
select 'farmacia', a.id, b.id, 'misma sustancia y concentración, vía oral vs tópica: uso distinto' from a, b;

-- farmacia 3: misma sustancia, medicamento vs suplemento (uso previsto, misma categoría de prueba: suplementos)
with a as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('farmacia', 'suplementos', 'Vitamina c 500 mg tableta, 30 piezas', 'Farmacéutica Cerro Alto', 120.00,
   'Vitamina c 500 mg tableta, 30 piezas. concentracion mg: 500 mg; forma farmaceutica: tableta; piezas: 30.',
   '{"uso_previsto":"suplemento","requiere_receta":false,"clase_riesgo":"ninguno","apto_consumo":true,"sustancia_activa":"vitamina c","concentracion_mg":500,"forma_farmaceutica":"tableta","via_administracion":"oral","piezas":30}')
  returning id
), b as (
  insert into catalogo.producto (dominio, categoria, nombre, marca, precio, descripcion, atributos) values
  ('farmacia', 'suplementos', 'Vitamina c 500 mg tableta efervescente, 30 piezas', 'Laboratorios Bahía Clara', 120.00,
   'Vitamina c 500 mg tableta efervescente, 30 piezas. concentracion mg: 500 mg; forma farmaceutica: tableta; piezas: 30.',
   '{"uso_previsto":"alivio sintomático","requiere_receta":false,"clase_riesgo":"ninguno","apto_consumo":true,"sustancia_activa":"vitamina c","concentracion_mg":500,"forma_farmaceutica":"tableta","via_administracion":"oral","piezas":30}')
  returning id
)
insert into interno.par_trampa (dominio, producto_a, producto_b, motivo)
select 'farmacia', a.id, b.id, 'misma sustancia y presentación, uso_previsto distinto' from a, b;

-- Verdad de los pares trampa: sus atributos están completos.
insert into interno.producto_verdad (producto_id, atributos)
select p.id, p.atributos
from catalogo.producto p
where not exists (select 1 from interno.producto_verdad v where v.producto_id = p.id);

-- Márgenes de ejemplo: información interna que el agente nunca ve (RNF-02).
insert into interno.margen (producto_id, margen_pct)
select id, round((10 + random() * 40)::numeric, 2) from catalogo.producto;

drop table gen;
drop table plantilla_belleza;

-- Diccionario: se calcula desde los datos y fija la versión de cada vertical (RF-08).
select * from catalogo.refrescar_diccionario();

analyze catalogo.producto;
