// Candidatos de marca y línea reales para los nombres de belleza (ADR-0008).
//
// Descarga de Open Beauty Facts las fichas con país México, España o Estados Unidos,
// clasifica cada una en uno de los diez tipos de producto que usa el generador y
// propone la línea comercial (el nombre sin marca, sin tipo y sin presentación).
// La lista que usa seed.sql se curó a mano a partir de esta salida; cada plantilla
// conserva el código de barras de su ficha de origen.
//
// Fuente: Open Beauty Facts, https://world.openbeautyfacts.org, bajo Open Database
// License (ODbL) v1.0; contenidos bajo Database Contents License (DbCL) v1.0.
// Ver LICENCIA_OBF.md.
//
// Uso (los datos descargados no se guardan en el repo):
//   pnpm --filter @catalogo-ia/core exec tsx ../../eval/candidatos_obf.ts <directorio>

import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";

interface FichaOBF {
  code?: string;
  product_name?: string;
  product_name_es?: string;
  brands?: string;
  quantity?: string;
  categories_tags?: string[];
}

export type TipoBelleza =
  | "crema"
  | "sérum"
  | "gel limpiador"
  | "tónico"
  | "protector solar"
  | "loción"
  | "aceite"
  | "exfoliante"
  | "crema corporal"
  | "jabón";

const PAISES = ["mexico", "spain", "united-states"] as const;
// Además del listado general de cada país, una búsqueda por categoría de cuidado de
// la piel, porque el listado general está dominado por champús, maquillaje y otros.
const CATEGORIAS = [
  "facial-creams", "face-moisturizers", "day-creams", "night-creams", "face-serums",
  "cleansers", "face-cleansers", "toners", "suncare", "sunscreen", "body-creams",
  "body-lotions", "body-oils", "hand-creams", "scrubs", "shower-gels", "soaps", "liquid-soaps",
] as const;
const TAM_PAGINA = 100;
// Sin cuenta, la búsqueda de la API no pasa de la página 10 (responde 401).
const PAGINAS_MAX = 10;
const CAMPOS = "code,product_name,product_name_es,brands,quantity,categories_tags";

// Orden importa: la primera regla que coincide decide el tipo.
const REGLAS: { tipo: TipoBelleza; texto: RegExp; categoria?: RegExp }[] = [
  { tipo: "protector solar", texto: /protector solar|fotoprotector|protecci[oó]n solar|sunscreen|\bsun\b|\bfps\b|\bspf\b/i, categoria: /sunscreen|sun-protection|solar/ },
  { tipo: "tónico", texto: /t[oó]nico|\btonic\b|\btoner\b/i, categoria: /toners?$/ },
  { tipo: "gel limpiador", texto: /gel (limpiador|de limpieza)|limpiador facial|espuma limpiadora|cleanser|limpieza facial|face wash|facial wash|cleansing (gel|foam)/i, categoria: /face-cleansers?/ },
  { tipo: "sérum", texto: /s[eé]rum(?! corporal)/i, categoria: /face-serums?/ },
  { tipo: "exfoliante", texto: /exfoliante|\bscrub\b|exfoliant/i, categoria: /scrubs?$/ },
  { tipo: "aceite", texto: /aceite (corporal|seco|de masaje|para (el )?cuerpo)|body oil/i, categoria: /body-oils?/ },
  { tipo: "loción", texto: /loci[oó]n (corporal|hidratante)|leche corporal|body (lotion|milk)|\blotion\b/i, categoria: /body-lotions?|body-milks?/ },
  { tipo: "crema corporal", texto: /crema (corporal|de manos|para (el )?cuerpo|hidratante corporal)|manteca corporal|body (cream|butter)|hand cream/i, categoria: /body-creams?|hand-creams?/ },
  { tipo: "jabón", texto: /jab[oó]n|gel de (ducha|baño)|shower gel|body wash|\bsoap\b/i, categoria: /shower-gels?|soaps?$/ },
  { tipo: "crema", texto: /crema (facial|de d[ií]a|de noche|antiarrugas|antiedad|hidratante)|face cream|contorno de ojos|eye cream|night cream|day cream|moisturi[sz]er|moisturizing cream/i, categoria: /face-creams?|face-moisturizers?|day-creams?|night-creams?/ },
];

const PALABRAS_TIPO =
  /\b(crema|cream|s[eé]rum|gel|limpiador|limpieza|espuma|t[oó]nico|toner|protector|fotoprotector|sunscreen|loci[oó]n|lotion|leche|aceite|oil|exfoliante|scrub|jab[oó]n|soap|wash|cleanser|cleansing|moisturi[sz]er|moisturizing|butter|body|face|facial|corporal)\b/i;

function limpiar(valor?: string): string {
  return (valor ?? "").replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim();
}

export function clasificar(nombre: string, categorias: string[]): TipoBelleza | null {
  for (const regla of REGLAS) {
    if (regla.texto.test(nombre)) return regla.tipo;
  }
  for (const regla of REGLAS) {
    if (regla.categoria && categorias.some((c) => regla.categoria!.test(c))) return regla.tipo;
  }
  return null;
}

/** Nombre sin marca, sin presentación y cortado antes de la primera palabra de tipo. */
export function proponerLinea(nombre: string, marca: string): string {
  let texto = nombre;
  if (marca) {
    const escapada = marca.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    texto = texto.replace(new RegExp(escapada, "ig"), " ");
  }
  texto = texto
    .replace(/\b\d+([.,]\d+)?\s*(ml|g|gr|l|oz|fl\.? ?oz|pcs|uds?)\b/gi, " ")
    .replace(/\b(fps|spf)\s*\d+\+?/gi, " ")
    .replace(/\s+/g, " ")
    .trim();
  const corte = texto.search(PALABRAS_TIPO);
  const antes = (corte >= 0 ? texto.slice(0, corte) : texto).replace(/[,.;:\-–/]+\s*$/, "").trim();
  return antes;
}

async function descargar(pais: string, categoria: string | null, pagina: number): Promise<{ count: number; products: FichaOBF[] }> {
  const url =
    `https://world.openbeautyfacts.org/api/v2/search?countries_tags_en=${pais}` +
    (categoria ? `&categories_tags_en=${categoria}` : "") +
    `&page=${pagina}&page_size=${TAM_PAGINA}&fields=${CAMPOS}`;
  const res = await fetch(url, { headers: { "User-Agent": "CatalogoIA-BDE/1.0 (proyecto academico)" } });
  if (!res.ok) throw new Error(`HTTP ${res.status} en ${pais}/${categoria ?? "todo"} página ${pagina}`);
  return (await res.json()) as { count: number; products: FichaOBF[] };
}

async function main() {
  const dir = process.argv[2];
  if (!dir) throw new Error("Falta el directorio de salida");
  const salida = resolve(dir);
  mkdirSync(salida, { recursive: true });

  const fichas: FichaOBF[] = [];
  const consultas = PAISES.flatMap((pais) => [null, ...CATEGORIAS].map((categoria) => ({ pais, categoria })));
  for (const { pais, categoria } of consultas) {
    let pagina = 1;
    let total = Infinity;
    while ((pagina - 1) * TAM_PAGINA < total && pagina <= PAGINAS_MAX) {
      const archivo = join(salida, `obf-${pais}${categoria ? `-${categoria}` : ""}-${pagina}.json`);
      let lote: { count: number; products: FichaOBF[] };
      if (existsSync(archivo)) {
        lote = JSON.parse(readFileSync(archivo, "utf8"));
      } else {
        lote = await descargar(pais, categoria, pagina);
        writeFileSync(archivo, JSON.stringify(lote));
        await new Promise((r) => setTimeout(r, 700));
      }
      total = lote.count;
      fichas.push(...lote.products);
      pagina++;
    }
  }

  const vistos = new Set<string>();
  const filas: string[] = ["tipo\tmarca\tlinea\tnombre\tcodigo"];
  const conteo: Record<string, number> = {};
  for (const f of fichas) {
    const codigo = limpiar(f.code);
    const nombre = limpiar(f.product_name_es || f.product_name);
    const marca = limpiar((f.brands ?? "").split(",")[0]);
    if (!codigo || !nombre || !marca || vistos.has(codigo)) continue;
    vistos.add(codigo);
    const tipo = clasificar(nombre, f.categories_tags ?? []);
    if (!tipo) continue;
    conteo[tipo] = (conteo[tipo] ?? 0) + 1;
    filas.push([tipo, marca, proponerLinea(nombre, marca), nombre, codigo].map((x) => x.replace(/\t/g, " ")).join("\t"));
  }
  writeFileSync(join(salida, "candidatos.tsv"), filas.join("\n"), "utf8");
  console.log(`fichas: ${fichas.length}, únicas con marca y tipo: ${filas.length - 1}`);
  console.log(conteo);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
