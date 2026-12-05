# Datos de Open Beauty Facts en este repositorio

El repositorio usa la licencia MIT (`LICENSE`), salvo dos partes que derivan de Open Beauty Facts.

## Qué partes

1. **El bloque de plantillas de `supabase/seed.sql`.**
   - Es la tabla temporal `plantilla_belleza`, desde "Inicio del bloque bajo ODbL" hasta "Fin del bloque bajo ODbL".
   - Tiene 88 filas con tipo de producto, marca, línea comercial y código de barras de la ficha de origen.
   - Se curó a mano el 2026-12-04 entre las fichas de México, España y Estados Unidos que descarga `eval/candidatos_obf.ts` (ADR-0008).
2. **`eval/resultados/obf-muestra.json`.** Es la muestra de la tarea C7; ver `eval/resultados/LICENCIA_OBF.md`.

## Licencia

En Open Beauty Facts, la base de datos se publica bajo la Open Database License (ODbL) v1.0 y el contenido de cada registro bajo la Database Contents License (DbCL) v1.0. Las dos partes son bases de datos derivadas, así que:

- se distribuyen bajo ODbL v1.0, no bajo MIT;
- quien las reutilice debe dar la atribución y conservar la misma licencia.

El catálogo que genera el seed y muestra la demo es una obra producida a partir de la primera parte. Por eso la vertical de belleza muestra la atribución en su aviso (migración 0012).

**Atribución:** datos de Open Beauty Facts (https://world.openbeautyfacts.org), disponibles bajo la Open Database License (https://opendatacommons.org/licenses/odbl/1-0/).

## Marcas

Las marcas y líneas pertenecen a sus titulares. No hay afiliación ni respaldo de ninguno de ellos.

En el catálogo generado, la presentación, el precio y los atributos de cada producto son simulados. No describen productos que esas marcas vendan.
