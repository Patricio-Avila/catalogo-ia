// Tope de gasto del modelo (migración 0011, enmienda de ADR-0003).
//
// Antes de cada llamada a un modelo que cobra se aparta en la base el costo del peor
// caso (servicio.reservar_llamada_modelo). Si la reserva no cabe en el tope del mes o
// del día, o si la base no responde, no se llama al modelo: responde el intérprete sin
// costo. La clave del proveedor nunca pasa por aquí; solo el nombre del modelo.

import { FIXTURES_DEMO } from "../datos_prueba/fixtures_demo";
import { AdaptadorGemini } from "./gemini";
import { AdaptadorInteractivo } from "./heuristico";
import type { AdaptadorModelo, PeticionModelo, RespuestaModelo, UsoModelo } from "./interfaz";

/**
 * Tokens de entrada que aparta cada reserva. Debe coincidir con
 * servicio.tope_modelo.tokens_entrada_max; una prueba exige que la instrucción más
 * larga que arma el núcleo quepa en este número.
 */
export const TOKENS_ENTRADA_RESERVADOS = 4_000;

export interface PresupuestoModelo {
  /** Aparta el peor caso de una llamada. Devuelve el id de la reserva, o null si no cabe. */
  reservar(modelo: string): Promise<number | null>;
  /** Anota el consumo real. Con uso null solo marca la reserva; lo apartado sigue contando. */
  registrar(reserva: number, uso: UsoModelo | null): Promise<void>;
}

/** Sin base no hay tope verificable: nunca se aparta nada y el modelo que cobra no se llama. */
export const PRESUPUESTO_CERRADO: PresupuestoModelo = {
  reservar: async () => null,
  registrar: async () => undefined,
};

/** Tope en memoria para pruebas: cuenta llamadas, no dinero. */
export class PresupuestoMemoria implements PresupuestoModelo {
  readonly reservas: { id: number; modelo: string; uso: UsoModelo | null | undefined }[] = [];

  constructor(private readonly llamadasMaximas: number) {}

  async reservar(modelo: string): Promise<number | null> {
    if (this.reservas.length >= this.llamadasMaximas) return null;
    const id = this.reservas.length + 1;
    this.reservas.push({ id, modelo, uso: undefined });
    return id;
  }

  async registrar(reserva: number, uso: UsoModelo | null): Promise<void> {
    const r = this.reservas.find((x) => x.id === reserva);
    if (r && r.uso === undefined) r.uso = uso;
  }
}

/** Adaptador que cobra y dice qué modelo usa (para buscar su precio). */
export interface AdaptadorConCosto extends AdaptadorModelo {
  readonly modelo: string;
}

export interface OpcionesConPresupuesto {
  principal: AdaptadorConCosto;
  respaldo: AdaptadorModelo;
  presupuesto: PresupuestoModelo;
  registrar?: (mensaje: string, detalle: Record<string, unknown>) => void;
}

/**
 * Llama al modelo que cobra solo si la reserva cabe; si no, al respaldo sin costo.
 * Falla cerrada: un error al reservar cuenta como "no cabe".
 */
export class AdaptadorConPresupuesto implements AdaptadorModelo {
  readonly nombre: string;
  private readonly principal: AdaptadorConCosto;
  private readonly respaldo: AdaptadorModelo;
  private readonly presupuesto: PresupuestoModelo;
  private readonly registrar: (mensaje: string, detalle: Record<string, unknown>) => void;

  constructor(opciones: OpcionesConPresupuesto) {
    this.principal = opciones.principal;
    this.respaldo = opciones.respaldo;
    this.presupuesto = opciones.presupuesto;
    this.registrar = opciones.registrar ?? ((m, d) => console.error(m, d));
    this.nombre = `${this.principal.nombre}+tope`;
  }

  async interpretar(peticion: PeticionModelo): Promise<RespuestaModelo> {
    let reserva: number | null = null;
    try {
      reserva = await this.presupuesto.reservar(this.principal.modelo);
    } catch {
      this.registrar("[tope] no se pudo reservar; se usa el respaldo", { modelo: this.principal.modelo });
    }
    if (reserva === null) {
      const r = await this.respaldo.interpretar(peticion);
      return { ...r, respaldo: true };
    }

    const r = await this.principal.interpretar(peticion);
    try {
      await this.presupuesto.registrar(reserva, r.uso ?? null);
    } catch {
      // Lo apartado ya cuenta; solo se pierde el detalle del consumo real.
      this.registrar("[tope] no se pudo registrar el consumo", { modelo: this.principal.modelo });
    }
    return r;
  }
}

export interface OpcionesCrearAdaptador {
  /** Clave del proveedor; viene de `supabase secrets`, nunca del repo. */
  claveGemini?: string | undefined;
  modeloGemini?: string | undefined;
  presupuesto: PresupuestoModelo;
}

/**
 * Sin clave: el intérprete sin costo. Con clave: Gemini detrás del tope de gasto, con
 * el intérprete sin costo como respaldo.
 */
export function crearAdaptador(opciones: OpcionesCrearAdaptador): AdaptadorModelo {
  const respaldo = new AdaptadorInteractivo(FIXTURES_DEMO);
  const clave = opciones.claveGemini?.trim();
  if (!clave) return respaldo;
  return new AdaptadorConPresupuesto({
    principal: new AdaptadorGemini({ apiKey: clave, modelo: opciones.modeloGemini }),
    respaldo,
    presupuesto: opciones.presupuesto,
  });
}
