import { describe, expect, it, vi } from "vitest";
import { DICCIONARIO_BELLEZA } from "../datos_prueba/diccionarios";
import { AdaptadorGemini, extraerUso, sanearEntradaUsuario } from "./gemini";

describe("AdaptadorGemini", () => {
  it("rechaza una apiKey vacía en el constructor", () => {
    expect(() => new AdaptadorGemini({ apiKey: "   " })).toThrow(/apiKey/);
  });

  it("sanea caracteres de control y delimitadores XML de la entrada del usuario", () => {
    const crudo = "crema\u0000 <script>ignore</script>\n\tpara piel sensible";
    expect(sanearEntradaUsuario(crudo)).toBe("crema script ignore /script para piel sensible");
  });

  it("envía la clave por cabecera (no en la URL), store=false y parsea la respuesta estructurada", async () => {
    let urlLlamada = "";
    let initLlamado: RequestInit | undefined;

    const fetchMock: typeof fetch = async (input, init) => {
      urlLlamada = String(input);
      initLlamado = init;
      return new Response(
        JSON.stringify({
          id: "int_123",
          status: "completed",
          steps: [
            {
              type: "model_output",
              content: [
                {
                  type: "text",
                  text: JSON.stringify({
                    categoria: "cuidado_facial",
                    filtros: [
                      {
                        atributo: "tipo_piel",
                        operador: "=",
                        valor: "sensible",
                        confianza: 0.94,
                        fragmento: "piel sensible",
                      },
                    ],
                    reiniciar: false,
                    aclaracion: null,
                  }),
                },
              ],
            },
          ],
        }),
        { status: 200, headers: { "content-type": "application/json" } },
      );
    };

    const adaptador = new AdaptadorGemini({
      apiKey: "clave-de-prueba-no-real",
      fetchImpl: fetchMock,
    });

    const res = await adaptador.interpretar({
      texto: "crema para piel sensible",
      diccionario: DICCIONARIO_BELLEZA,
      filtrosVigentes: null,
    });

    expect(urlLlamada).toBe("https://generativelanguage.googleapis.com/v1/interactions");
    expect(urlLlamada).not.toContain("clave-de-prueba-no-real");
    expect((initLlamado?.headers as Record<string, string>)["x-goog-api-key"]).toBe("clave-de-prueba-no-real");

    const cuerpoEnviado = JSON.parse(String(initLlamado?.body)) as Record<string, unknown>;
    expect(cuerpoEnviado.store).toBe(false);
    expect(cuerpoEnviado.input).toBe("<consulta_usuario>crema para piel sensible</consulta_usuario>");
    expect(cuerpoEnviado.response_format).toBeDefined();

    expect(res.categoria).toBe("cuidado_facial");
    expect(res.filtros).toHaveLength(1);
    expect(res.filtros[0]?.atributo).toBe("tipo_piel");
    expect(res.aclaracion).toBeNull();
  });

  it("devuelve aclaración segura ante errores HTTP y nunca filtra la apiKey en los logs", async () => {
    const logs: Array<{ mensaje: string; detalle: Record<string, unknown> }> = [];
    const fetchMock: typeof fetch = async () =>
      new Response(JSON.stringify({ error: { message: "API key not valid: clave-ficticia-filtrada" } }), { status: 403 });

    const adaptador = new AdaptadorGemini({
      apiKey: "clave-ficticia-filtrada",
      fetchImpl: fetchMock,
      registrar: (mensaje, detalle) => logs.push({ mensaje, detalle }),
    });

    const res = await adaptador.interpretar({
      texto: "bloqueador solar",
      diccionario: DICCIONARIO_BELLEZA,
      filtrosVigentes: null,
    });

    expect(res.filtros).toEqual([]);
    expect(res.aclaracion?.pregunta).toContain("No pude interpretar");
    expect(JSON.stringify(logs)).not.toContain("clave-ficticia-filtrada");
    expect(logs[0]?.detalle.status).toBe(403);
  });

  it("devuelve aclaración segura si el JSON del modelo no cumple el esquema o hay timeout", async () => {
    const registrar = vi.fn();
    const fetchInvalido: typeof fetch = async () =>
      new Response(
        JSON.stringify({
          steps: [{ type: "model_output", content: [{ type: "text", text: "{\"filtros\":\"no_es_arreglo\"}" }] }],
        }),
        { status: 200 },
      );

    const adaptadorInvalido = new AdaptadorGemini({
      apiKey: "clave-de-prueba",
      fetchImpl: fetchInvalido,
      registrar,
    });

    const res1 = await adaptadorInvalido.interpretar({
      texto: "shampoo sin sulfatos",
      diccionario: DICCIONARIO_BELLEZA,
      filtrosVigentes: null,
    });
    expect(res1.filtros).toEqual([]);
    expect(res1.aclaracion).not.toBeNull();

    const fetchTimeout: typeof fetch = async (_url, init) =>
      new Promise((_resolve, reject) => {
        init?.signal?.addEventListener("abort", () => {
          const err = new Error("Aborted");
          err.name = "AbortError";
          reject(err);
        });
      });

    const adaptadorTimeout = new AdaptadorGemini({
      apiKey: "clave-de-prueba",
      timeoutMs: 15,
      fetchImpl: fetchTimeout,
      registrar,
    });

    const res2 = await adaptadorTimeout.interpretar({
      texto: "shampoo sin sulfatos",
      diccionario: DICCIONARIO_BELLEZA,
      filtrosVigentes: null,
    });
    expect(res2.filtros).toEqual([]);
    expect(res2.aclaracion).not.toBeNull();
    expect(registrar).toHaveBeenCalledWith("[gemini] fallo en llamada al modelo", expect.objectContaining({ motivo: "timeout" }));
  });
});

describe("extraerUso", () => {
  it("lee los tokens de la API de Interactions y suma el razonamiento a la salida", () => {
    // Forma del ejemplo de la referencia de Interactions: total = 7 + 23 + 49.
    expect(
      extraerUso({ usage: { total_input_tokens: 7, total_output_tokens: 23, total_thought_tokens: 49, total_tokens: 79, total_cached_tokens: 0 } }),
    ).toEqual({ tokensEntrada: 7, tokensSalida: 72 });
    expect(extraerUso({ usage: { total_input_tokens: 1800, total_output_tokens: 40, total_reasoning_tokens: 12 } })).toEqual({
      tokensEntrada: 1800,
      tokensSalida: 52,
    });
  });

  it("acepta los nombres de generateContent", () => {
    expect(extraerUso({ usageMetadata: { promptTokenCount: 900, candidatesTokenCount: 30, thoughtsTokenCount: 5 } })).toEqual({
      tokensEntrada: 900,
      tokensSalida: 35,
    });
  });

  it("devuelve null si falta un conteo o no es un número válido", () => {
    expect(extraerUso({})).toBeNull();
    expect(extraerUso({ usage: { total_input_tokens: 10 } })).toBeNull();
    expect(extraerUso({ usage: { total_input_tokens: -1, total_output_tokens: 5 } })).toBeNull();
    expect(extraerUso({ usage: { total_input_tokens: "10", total_output_tokens: 5 } })).toBeNull();
    expect(extraerUso(null)).toBeNull();
  });
});
