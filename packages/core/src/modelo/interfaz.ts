// Interfaz única del modelo (ADR-0002, punto 5). Cada proveedor es un adaptador:
// fixtures (pruebas y cliente sin modelo), LLM con JSON acotado, Jev.
// El adaptador recibe el texto, el diccionario de la vertical y los filtros
// vigentes; devuelve propuestas. Nunca toca la base. Todo lo que devuelve
// pasa por G1 antes de usarse.

import type { Diccionario } from "../contrato/diccionario";
import type { FiltroPropuesto, ObjetoFiltros } from "../contrato/filtros";

export interface PeticionModelo {
  texto: string;
  diccionario: Diccionario;
  filtrosVigentes: ObjetoFiltros | null;
}

export interface AclaracionPropuesta {
  pregunta: string;
  opciones: string[];
}

/** Tokens consumidos en una llamada, si el proveedor los reporta (tope de gasto). */
export interface UsoModelo {
  tokensEntrada: number;
  /** Incluye los tokens de razonamiento, que se cobran como salida. */
  tokensSalida: number;
}

export interface RespuestaModelo {
  /** Consumo real de la llamada; solo los adaptadores que cobran lo llenan. */
  uso?: UsoModelo;
  /**
   * true si respondió el intérprete sin costo porque el tope de gasto no alcanzó. No se
   * guarda en caché, para que la misma frase vuelva al modelo cuando haya tope.
   */
  respaldo?: boolean;
  /** Categoría que el texto hace evidente; null o ausente si no. */
  categoria?: string | null;
  filtros: FiltroPropuesto[];
  /** true si el usuario pidió empezar de nuevo (RF-04). */
  reiniciar?: boolean;
  /** Pregunta cerrada cuando el texto es ambiguo; las opciones salen del diccionario. */
  aclaracion?: AclaracionPropuesta | null;
}

export interface AdaptadorModelo {
  readonly nombre: string;
  interpretar(peticion: PeticionModelo): Promise<RespuestaModelo>;
}
