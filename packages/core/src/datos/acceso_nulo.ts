// Acceso a datos sin base: sirve los diccionarios de prueba y no devuelve
// productos. Para generar el OpenAPI y para pruebas de la API que no necesitan
// resultados reales.

import { CacheMemoria, type CacheInterpretaciones } from "../cache/clave";
import { PRESUPUESTO_CERRADO, type PresupuestoModelo } from "../modelo/presupuesto";
import type { Diccionario, Vertical } from "../contrato/diccionario";
import type { Dominio, ObjetoFiltros } from "../contrato/filtros";
import type { Faceta, ResultadoBusqueda } from "../contrato/respuestas";
import { DICCIONARIOS } from "../datos_prueba/diccionarios";
import { VERTICALES_PRUEBA } from "../datos_prueba/verticales";
import type { AccesoDatos } from "./acceso";

export class AccesoNulo implements AccesoDatos {
  readonly nombre = "nulo";
  readonly cache: CacheInterpretaciones = new CacheMemoria();
  /** Sin base no hay tope verificable: el modelo que cobra no se llama. */
  readonly presupuesto: PresupuestoModelo = PRESUPUESTO_CERRADO;
  /** Registro de llamadas, para que las pruebas verifiquen qué se consultó. */
  readonly llamadas: { metodo: "buscar" | "facetas" | "diccionario" | "verticales"; objeto?: ObjetoFiltros }[] = [];

  async obtenerVerticales(): Promise<Vertical[]> {
    this.llamadas.push({ metodo: "verticales" });
    return VERTICALES_PRUEBA;
  }

  async obtenerDiccionario(dominio: Dominio): Promise<Diccionario> {
    this.llamadas.push({ metodo: "diccionario" });
    return DICCIONARIOS[dominio];
  }

  async buscar(objeto: ObjetoFiltros): Promise<ResultadoBusqueda> {
    this.llamadas.push({ metodo: "buscar", objeto });
    return { resultados: [], total: 0, faltantes: 0 };
  }

  async facetas(objeto: ObjetoFiltros): Promise<Faceta[]> {
    this.llamadas.push({ metodo: "facetas", objeto });
    return [];
  }

  async cerrar(): Promise<void> {}
}
