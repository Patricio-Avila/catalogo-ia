// Configuración de verticales de prueba: espejo de lo que inserta la migración
// 20261102160200_atributo_meta_y_trigger.sql en catalogo.vertical y catalogo.categoria,
// con los avisos que fijan 20261128120000_ficha_producto_y_aviso.sql y
// 20261204120000_aviso_catalogo_simulado.sql.

import type { Vertical } from "../contrato/diccionario";

export const VERTICALES_PRUEBA: Vertical[] = [
  {
    dominio: "farmacia",
    nombre: "Farmacia",
    texto_ayuda: "Busca por sustancia, concentración, forma farmacéutica, presentación o precio.",
    aviso:
      "Este catálogo solo permite buscar productos. No recomienda productos, no sugiere cambios entre ellos ni da indicaciones de uso. Consulta a un profesional de la salud. Catálogo simulado: laboratorios, precios y presentaciones son ficticios.",
    atributos_destacados: ["sustancia_activa", "concentracion_mg", "forma_farmaceutica", "piezas"],
    version_diccionario: "prueba-1",
    categorias: [
      { categoria: "medicamentos", nombre: "Medicamentos" },
      { categoria: "suplementos", nombre: "Suplementos" },
    ],
  },
  {
    dominio: "llantas",
    nombre: "Llantas",
    texto_ayuda: "Busca por medida (por ejemplo 205/55 R16), índices de carga y velocidad, temporada o precio.",
    aviso: null,
    atributos_destacados: ["ancho_mm", "perfil_pct", "rin_pulg", "indice_carga", "indice_velocidad"],
    version_diccionario: "prueba-1",
    categorias: [
      { categoria: "pasajeros", nombre: "Pasajeros" },
      { categoria: "carga_ligera", nombre: "Carga ligera" },
    ],
  },
  {
    dominio: "belleza",
    nombre: "Belleza y cuidado de la piel",
    texto_ayuda: "Busca por tipo de piel, fragancia, contenido, SPF o precio.",
    aviso:
      "Catálogo simulado con fines académicos. Las marcas y líneas son reales y provienen de Open Beauty Facts (licencia ODbL); presentación, precio y atributos son ficticios y no describen productos que esas marcas vendan.",
    atributos_destacados: ["tipo_piel", "fragancia", "contenido_ml", "spf"],
    version_diccionario: "prueba-1",
    categorias: [
      { categoria: "cuidado_facial", nombre: "Cuidado facial" },
      { categoria: "cuidado_corporal", nombre: "Cuidado corporal" },
    ],
  },
];
