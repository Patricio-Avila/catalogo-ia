-- TEMPORAL (rama catalogo-realista): comprueba que cambiar nombres y marcas no movió
-- la secuencia de la semilla. Las huellas se calcularon el 2026-12-04 en la nube,
-- cargada con el generador anterior (PostgreSQL 17.11). Se quita antes de fusionar.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select no_plan();

select is(
  (select md5(string_agg(id || '|' || dominio || '|' || categoria || '|' || precio || '|' || atributos::text, ',' order by id))
   from catalogo.producto where id <= 100002),
  '26426d0bfa5520a7fe87ecfd87456dce',
  'ids, categorías, precios y atributos generados no cambian');

select is(
  (select md5(string_agg(producto_id || '|' || atributos::text, ',' order by producto_id))
   from interno.producto_verdad where producto_id <= 100002),
  'f162ffb7198f99251b222ed5c166481f',
  'la verdad del generador no cambia');

select * from finish();
rollback;
