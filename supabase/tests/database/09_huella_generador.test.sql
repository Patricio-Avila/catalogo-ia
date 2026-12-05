-- TEMPORAL (rama catalogo-realista): comprueba que cambiar nombres y marcas no movió
-- la secuencia de la semilla. Las huellas salen del generador de main (commit d20401a)
-- corrido el 2026-12-04 en PGlite 0.3 (PostgreSQL 17.5), que reproduce la salida de CI.
-- Se quita antes de fusionar.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select no_plan();

select is(
  (select md5(string_agg(id || '|' || dominio || '|' || categoria || '|' || precio || '|' || atributos::text, ',' order by id))
   from catalogo.producto where id <= 100002),
  'b4f072b8071eb22c0ccd76b400b6de1d',
  'ids, categorías, precios y atributos generados no cambian');

select is(
  (select md5(string_agg(producto_id || '|' || atributos::text, ',' order by producto_id))
   from interno.producto_verdad where producto_id <= 100002),
  '13ac2450c0f8c9e1910663924b316050',
  'la verdad del generador no cambia');

select is(
  (select md5(string_agg(substr(descripcion, length(nombre) + 1), ',' order by id))
   from catalogo.producto where id <= 100002),
  '0fb3bafe105f4cd77030dbc1f5b20382',
  'las descripciones solo cambian en el nombre');

select * from finish();
rollback;
