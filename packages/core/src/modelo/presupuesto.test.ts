// Tope de gasto del modelo: el modelo que cobra solo se llama con reserva; sin ella
// responde el intérprete sin costo. La clave nunca aparece en respuestas ni registros.

import { readdirSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { crearApp } from "../api/app";
import { CacheMemoria } from "../cache/clave";
import type { ObjetoFiltros } from "../contrato/filtros";
import { AccesoNulo } from "../datos/acceso_nulo";
import { DICCIONARIOS, DICCIONARIO_BELLEZA } from "../datos_prueba/diccionarios";
import { FIXTURES_DEMO } from "../datos_prueba/fixtures_demo";
import { interpretarPeticion } from "../interpretar";
import { AdaptadorGemini, MAX_TOKENS_SALIDA_GEMINI, MODELO_GEMINI_POR_OMISION } from "./gemini";
import { AdaptadorInteractivo } from "./heuristico";
import {
  AdaptadorConPresupuesto,
  crearAdaptador,
  PRESUPUESTO_CERRADO,
  PresupuestoMemoria,
  TOKENS_ENTRADA_RESERVADOS,
  type PresupuestoModelo,
} from "./presupuesto";

const CLAVE = "clave-de-prueba-no-real-0123456789";
const TEXTO = "crema vegana sin parabenos";

function respuestaGemini(uso: Record<string, number> | null = { total_input_tokens: 1800, total_output_tokens: 60 }) {
  return new Response(
    JSON.stringify({
      steps: [
        {
          type: "model_output",
          content: [
            {
              type: "text",
              text: JSON.stringify({
                categoria: null,
                filtros: [{ atributo: "vegano", operador: "=", valor: true, confianza: 0.95 }],
              }),
            },
          ],
        },
      ],
      ...(uso ? { usage: uso } : {}),
    }),
    { status: 200, headers: { "content-type": "application/json" } },
  );
}

function gemini(fetchImpl: typeof fetch, registros: unknown[] = []) {
  return new AdaptadorGemini({ apiKey: CLAVE, fetchImpl, registrar: (m, d) => registros.push([m, d]) });
}

function conContador(respuesta: () => Response = () => respuestaGemini()) {
  const estado = { llamadas: 0 };
  const fetchImpl: typeof fetch = async () => {
    estado.llamadas += 1;
    return respuesta();
  };
  return { estado, fetchImpl };
}

const peticion = { texto: TEXTO, diccionario: DICCIONARIO_BELLEZA, filtrosVigentes: null };

describe("AdaptadorConPresupuesto", () => {
  it("con reserva llama al modelo y registra los tokens que reportó", async () => {
    const { estado, fetchImpl } = conContador();
    const presupuesto = new PresupuestoMemoria(5);
    const adaptador = new AdaptadorConPresupuesto({ principal: gemini(fetchImpl), respaldo: new AdaptadorInteractivo(FIXTURES_DEMO), presupuesto });

    const r = await adaptador.interpretar(peticion);

    expect(estado.llamadas).toBe(1);
    expect(r.respaldo).toBeUndefined();
    expect(r.filtros[0]).toMatchObject({ atributo: "vegano", valor: true });
    expect(presupuesto.reservas).toEqual([{ id: 1, modelo: MODELO_GEMINI_POR_OMISION, uso: { tokensEntrada: 1800, tokensSalida: 60 } }]);
  });

  it("sin reserva no llama al modelo: responde el intérprete sin costo", async () => {
    const { estado, fetchImpl } = conContador();
    const adaptador = new AdaptadorConPresupuesto({
      principal: gemini(fetchImpl),
      respaldo: new AdaptadorInteractivo(FIXTURES_DEMO),
      presupuesto: new PresupuestoMemoria(0),
      registrar: () => undefined,
    });

    const r = await adaptador.interpretar(peticion);

    expect(estado.llamadas).toBe(0);
    expect(r.respaldo).toBe(true);
  });

  it("falla cerrada: si reservar lanza, no llama al modelo", async () => {
    const { estado, fetchImpl } = conContador();
    const roto: PresupuestoModelo = {
      reservar: async () => {
        throw new Error("base caída");
      },
      registrar: async () => undefined,
    };
    const registros: unknown[] = [];
    const adaptador = new AdaptadorConPresupuesto({
      principal: gemini(fetchImpl),
      respaldo: new AdaptadorInteractivo(FIXTURES_DEMO),
      presupuesto: roto,
      registrar: (m, d) => registros.push([m, d]),
    });

    const r = await adaptador.interpretar(peticion);

    expect(estado.llamadas).toBe(0);
    expect(r.respaldo).toBe(true);
    expect(registros).toHaveLength(1);
  });

  it("una falla al registrar no tira la respuesta; lo reservado ya cuenta", async () => {
    const { estado, fetchImpl } = conContador();
    const registrarRoto: PresupuestoModelo = {
      reservar: async () => 7,
      registrar: async () => {
        throw new Error("base caída");
      },
    };
    const adaptador = new AdaptadorConPresupuesto({
      principal: gemini(fetchImpl),
      respaldo: new AdaptadorInteractivo(FIXTURES_DEMO),
      presupuesto: registrarRoto,
      registrar: () => undefined,
    });

    const r = await adaptador.interpretar(peticion);

    expect(estado.llamadas).toBe(1);
    expect(r.filtros).toHaveLength(1);
  });

  it("si el proveedor no reporta tokens, registra la reserva sin uso", async () => {
    const { fetchImpl } = conContador(() => respuestaGemini(null));
    const presupuesto = new PresupuestoMemoria(5);
    const adaptador = new AdaptadorConPresupuesto({ principal: gemini(fetchImpl), respaldo: new AdaptadorInteractivo(FIXTURES_DEMO), presupuesto });

    await adaptador.interpretar(peticion);

    expect(presupuesto.reservas[0]?.uso).toBeNull();
  });

  it("lo que responde el respaldo no se guarda en caché: la frase vuelve al modelo cuando hay tope", async () => {
    const { estado, fetchImpl } = conContador();
    const cache = new CacheMemoria();
    const sinTope = new AdaptadorConPresupuesto({
      principal: gemini(fetchImpl),
      respaldo: new AdaptadorInteractivo(FIXTURES_DEMO),
      presupuesto: new PresupuestoMemoria(0),
      registrar: () => undefined,
    });
    const primera = await interpretarPeticion({ texto: TEXTO, diccionario: DICCIONARIO_BELLEZA, filtrosVigentes: null, adaptador: sinTope, cache });
    // El respaldo sí produjo filtros; de no ser por la marca, se habrían guardado.
    expect(primera.objeto.filtros.length).toBeGreaterThan(0);

    const conTope = new AdaptadorConPresupuesto({
      principal: gemini(fetchImpl),
      respaldo: new AdaptadorInteractivo(FIXTURES_DEMO),
      presupuesto: new PresupuestoMemoria(1),
    });
    const segunda = await interpretarPeticion({ texto: TEXTO, diccionario: DICCIONARIO_BELLEZA, filtrosVigentes: null, adaptador: conTope, cache });

    expect(segunda.desde_cache).toBe(false);
    expect(estado.llamadas).toBe(1);
  });
});

describe("crearAdaptador", () => {
  it("sin clave usa el intérprete sin costo", () => {
    expect(crearAdaptador({ claveGemini: undefined, presupuesto: PRESUPUESTO_CERRADO }).nombre).toBe(new AdaptadorInteractivo(FIXTURES_DEMO).nombre);
    expect(crearAdaptador({ claveGemini: "   ", presupuesto: PRESUPUESTO_CERRADO }).nombre).toBe(new AdaptadorInteractivo(FIXTURES_DEMO).nombre);
  });

  it("con clave pone a Gemini detrás del tope", () => {
    expect(crearAdaptador({ claveGemini: CLAVE, presupuesto: PRESUPUESTO_CERRADO }).nombre).toBe(`gemini:${MODELO_GEMINI_POR_OMISION}+tope`);
  });

  it("sin base (presupuesto cerrado) nunca llama al modelo que cobra", async () => {
    const original = globalThis.fetch;
    let llamadas = 0;
    globalThis.fetch = (async () => {
      llamadas += 1;
      return respuestaGemini();
    }) as typeof fetch;
    try {
      const adaptador = crearAdaptador({ claveGemini: CLAVE, presupuesto: PRESUPUESTO_CERRADO });
      const r = await adaptador.interpretar(peticion);
      expect(r.respaldo).toBe(true);
      expect(llamadas).toBe(0);
    } finally {
      globalThis.fetch = original;
    }
  });
});

describe("la clave del proveedor nunca sale", () => {
  const respuestasProveedor: [string, () => Response][] = [
    ["éxito", () => respuestaGemini()],
    ["error que repite la clave", () => new Response(`clave inválida: ${CLAVE}`, { status: 400 })],
    ["JSON que repite la clave", () => new Response(JSON.stringify({ steps: [{ type: "model_output", content: [{ type: "text", text: CLAVE }] }] }), { status: 200 })],
  ];

  for (const [caso, respuesta] of respuestasProveedor) {
    it(`ni en respuestas de la API ni en registros (${caso})`, async () => {
      const registros: unknown[] = [];
      const { fetchImpl } = conContador(respuesta);
      const adaptador = new AdaptadorConPresupuesto({
        principal: gemini(fetchImpl, registros),
        respaldo: new AdaptadorInteractivo(FIXTURES_DEMO),
        presupuesto: new PresupuestoMemoria(5),
        registrar: (m, d) => registros.push([m, d]),
      });
      const app = crearApp({ acceso: new AccesoNulo(), adaptador, origenes: [], registrar: (m, d) => registros.push([m, d]) });

      const salud = await app.request("/salud");
      const buscar = await app.request("/buscar", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ dominio: "belleza", texto: `${TEXTO} ${CLAVE.slice(0, 6)}`, filtros_vigentes: null }),
      });
      expect(buscar.status).toBe(200);
      const cuerpos = [await salud.text(), await buscar.text()];

      for (const cuerpo of cuerpos) expect(cuerpo).not.toContain(CLAVE);
      expect(JSON.stringify(registros)).not.toContain(CLAVE);
    });
  }
});

describe("la reserva cubre la llamada más grande", () => {
  it("la migración 0011 aparta los mismos tokens que usa el núcleo y tiene precio del modelo por omisión", () => {
    const dir = fileURLToPath(new URL("../../../../supabase/migrations/", import.meta.url));
    const archivo = readdirSync(dir).find((f) => f.endsWith("_tope_gasto_modelo.sql"));
    expect(archivo).toBeDefined();
    const sql = readFileSync(`${dir}${archivo}`, "utf8");

    const tope = /insert into servicio\.tope_modelo[^;]*values \(([^)]*)\);/.exec(sql);
    expect(tope).not.toBeNull();
    const [mensual, , , entrada, salida] = tope![1]!.split(",").map((v) => Number(v.trim()));
    expect(mensual).toBe(100);
    expect(entrada).toBe(TOKENS_ENTRADA_RESERVADOS);
    expect(salida).toBe(MAX_TOKENS_SALIDA_GEMINI);
    expect(sql).toMatch(new RegExp(`insert into servicio\\.precio_modelo[^;]*'${MODELO_GEMINI_POR_OMISION.replace(/\./g, "\\.")}'`));
  });

  it("la petición más larga a Gemini (500 caracteres y 20 filtros vigentes) cabe en la reserva", async () => {
    for (const diccionario of Object.values(DICCIONARIOS)) {
      let cuerpo = "";
      const fetchImpl: typeof fetch = async (_url, init) => {
        cuerpo = String(init?.body ?? "");
        return respuestaGemini();
      };
      const entradas = diccionario.entradas;
      const vigentes: ObjetoFiltros = {
        dominio: diccionario.dominio,
        categoria: diccionario.categorias[0] ?? null,
        incluir_sin_dato: false,
        filtros: Array.from({ length: 20 }, (_, i) => {
          const e = entradas[i % entradas.length]!;
          return { atributo: e.atributo, operador: "=", valor: e.valores?.[0] ?? e.maximo ?? "x".repeat(40) };
        }),
      };
      await gemini(fetchImpl).interpretar({ texto: "ñ".repeat(600), diccionario, filtrosVigentes: vigentes });

      // Cota conservadora: 2 caracteres por token sobre el cuerpo completo, que además
      // de la instrucción incluye el esquema de salida y las llaves del JSON.
      expect(cuerpo.length).toBeGreaterThan(0);
      expect(Math.ceil(cuerpo.length / 2)).toBeLessThanOrEqual(TOKENS_ENTRADA_RESERVADOS);
    }
  });
});
