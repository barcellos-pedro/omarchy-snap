import fs from "node:fs"
import path from "node:path"
import { fileURLToPath } from "node:url"

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const ROOT_DIR = path.resolve(__dirname, "..")

// Load a Qt QML `.pragma library` ES5 module in the current Node realm so
// returned objects and arrays share host prototypes for strict assertions.
export function loadPragmaLib(filename) {
  const fullPath = path.join(ROOT_DIR, filename)
  const raw = fs.readFileSync(fullPath, "utf8")
  const source = raw.replace(/^\s*\.pragma\s+library\s*\r?\n/, "")

  const exportedNames = new Set()
  const declRe = /^(?:var|function)\s+([A-Za-z_$][A-Za-z0-9_$]*)/gm
  let m
  while ((m = declRe.exec(source)) !== null) {
    exportedNames.add(m[1])
  }

  const returnProps = Array.from(exportedNames)
    .map((name) => `${name}: typeof ${name} !== "undefined" ? ${name} : undefined`)
    .join(",\n  ")

  const factory = new Function(`${source}\nreturn {\n  ${returnProps}\n};\n`)
  return factory()
}
