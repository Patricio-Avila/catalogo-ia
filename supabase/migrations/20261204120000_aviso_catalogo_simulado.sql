-- 0012: aviso de catálogo simulado en belleza y farmacia (ADR-0008; 2026-12-04).
--
-- Desde ADR-0008 los productos de belleza llevan marca y línea reales, tomadas de
-- Open Beauty Facts, con presentación, precio y atributos simulados; los de farmacia
-- llevan laboratorios ficticios. El aviso lo dice en pantalla y en cada ficha, para
-- que nadie lea un atributo simulado como dato de la marca. Además cumple la
-- atribución que pide la licencia ODbL a quien muestra datos derivados de la base.
--
-- Es dato de configuración: debe existir también en la nube, donde el seed no corre.
-- Llantas no cambia (sigue con "Marca A" a "Marca H" y no se muestra en la demo).
-- El espejo del núcleo está en packages/core/src/datos_prueba/verticales.ts. La
-- prueba 03_diccionario.test.sql exige que ningún aviso use vocabulario prohibido.

update catalogo.vertical
set aviso = 'Catálogo simulado con fines académicos. Las marcas y líneas son reales y provienen de Open Beauty Facts (licencia ODbL); presentación, precio y atributos son ficticios y no describen productos que esas marcas vendan.',
    actualizado_en = now()
where dominio = 'belleza';

update catalogo.vertical
set aviso = 'Este catálogo solo permite buscar productos. No recomienda productos, no sugiere cambios entre ellos ni da indicaciones de uso. Consulta a un profesional de la salud. Catálogo simulado: laboratorios, precios y presentaciones son ficticios.',
    actualizado_en = now()
where dominio = 'farmacia';
