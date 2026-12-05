# ADR-0008: Marcas reales en belleza y laboratorios ficticios en farmacia

- Estado: aceptada, 2026-12-04, por Patricio Avila por el equipo. Pedida el 2026-11-28. Cambia la regla de nombres de `CLAUDE.md` §7.4 ("nombres sintéticos, sin marcas reales; marca es Marca A a Marca H") para belleza y farmacia. El punto 6 del ADR-0004 (farmacia sin marcas reales) sigue vigente.
- Decisores: el equipo (Patricio Avila, Valeria Hernández, Alejandro Gómez).
- Ámbito: nombre y marca de los productos que genera `supabase/seed.sql` y el aviso de cada vertical.

## Contexto

Al probar la demo, el equipo encontró que "Marca A" a "Marca H" y nombres como "Crema para piel seca 50 ml" no se parecen a ningún catálogo real y restan credibilidad a la simulación. La demo solo muestra belleza y farmacia; llantas está oculta en la web.

Hay datos abiertos de productos de belleza con marca y nombre: Open Beauty Facts, bajo la Open Database License (ODbL). Ya se usó una muestra para la tarea C7 (`eval/resultados/obf-muestra.json`). Esa muestra mostró que sus fichas no sirven como catálogo completo. La cobertura de atributos es muy baja: contenido 27 %, tipo de piel 4 % y SPF 1 %. Con eso no se cumplen las metas de cobertura del objetivo 2 ni se tiene la verdad del generador.

## Decisión

1. **Belleza: marca y línea reales, atributos simulados.**
   - Se usan 88 plantillas (tipo de producto, marca, línea y código de barras) de 50 marcas.
   - Se curaron a mano entre unas 3,000 fichas de México, España y Estados Unidos, descargadas el 2026-12-04 con `eval/candidatos_obf.ts`.
   - Cada plantilla nombra solo el tipo de producto que indica su ficha de origen: una línea de limpiadores solo da nombre a geles limpiadores.
   - Presentación, precio y atributos siguen saliendo del generador. Ejemplo: "La Roche-Posay Anthelios protector solar FPS 50 para piel grasa 50 ml".
2. **Farmacia: nombre genérico y laboratorio ficticio.**
   - El nombre sigue siendo el de la sustancia, la concentración y la presentación ("Paracetamol 500 mg tableta, 20 piezas").
   - La marca pasa a ser uno de ocho laboratorios ficticios.
   - No se inventan nombres comerciales: no podemos verificar que no coincidan con una marca registrada. En farmacia, atribuir a una marca real una presentación o un estado de receta que no tiene es un riesgo.
3. **Llantas no cambia** y conserva "Marca A" a "Marca H".
4. **Elección sin azar y al final.**
   - Marca y nombre se eligen sin llamar a `random()` y se ponen después de generar atributos, coberturas y descripciones.
   - Ponerlos durante la generación movía las coberturas. El largo de las filas cambia el orden físico en que las actualizaciones recorren la tabla temporal, y con él la fila a la que le toca cada número de la semilla.
   - Así quedan iguales que antes los ids, atributos, precios, coberturas, la verdad del generador, los pares trampa y las descripciones, salvo el nombre con el que empiezan.
   - Una prueba temporal en CI lo comprobó contra la huella del generador anterior.
   - El banco de evaluación no cambia.
5. **Aviso en pantalla** (migración 0012). Belleza y farmacia dicen que el catálogo es simulado. El aviso de belleza da además la atribución que pide la ODbL. La ficha de cada producto repite el aviso.
6. **Licencia.**
   - El bloque de plantillas de `seed.sql` es una base de datos derivada de Open Beauty Facts y se distribuye bajo ODbL v1.0.
   - El resto del repositorio sigue bajo MIT.
   - Ver `LICENCIA_OBF.md`.

## Alternativas consideradas

- **Cargar las fichas reales completas como productos.** Su cobertura de atributos no llega a las metas del objetivo 2 y no deja verdad para medir faltantes.
- **Escribir marcas reales a mano, sin fuente.** No hay trazabilidad de qué línea existe ni para qué tipo de producto.
- **Marcas reales en farmacia.** Descartada por el punto 6 del ADR-0004 y por el riesgo descrito en el punto 2.
- **Marcas ficticias en belleza.** Es justo lo que el equipo pidió cambiar.

## Consecuencias

- **Combinaciones que no existen.** En belleza, una marca real aparece con presentaciones y atributos que esa marca quizá no vende. Lo cubre el aviso de la vertical y de cada ficha. No hay afiliación con las marcas, que pertenecen a sus titulares.
- **La demo pública cambia solo al recargar el catálogo de la nube.** La recarga reemplaza los 100,020 productos y además hay que aplicar la 0012. Es un paso aparte que se aprueba por separado.
- **Instrucción del modelo más larga.** El diccionario de belleza ahora lista 50 marcas. La prueba de Vitest que exige que la petición más larga quepa en la reserva de 4,000 tokens corre con esas 50 marcas.
- **Lista de cambios.** El cambio entra como el número 11 de la lista de cambios (ADR-0007) y lo declara el documento 2. La delimitación "catálogo sintético" del tercer avance sigue siendo cierta para los atributos; lo que cambia son los nombres.
