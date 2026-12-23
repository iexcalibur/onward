// Copies Lobster CLI's page scripts (MIT) out of the Friday browser into Swift, unchanged.
//   node scripts/import-lobster.mjs <friday-browser folder>
import { writeFileSync } from "node:fs";
import { pathToFileURL } from "node:url";
const { FridayPageScripts: s } = await import(pathToFileURL(process.argv[2] + "/src/zen/friday/FridayPageScripts.sys.mjs"));
let out = "// Made by scripts/import-lobster.mjs from Lobster CLI, MIT License, Copyright (c) 2025-2026 iexcalibur. Do not edit by hand.\n\n/// The extraction layer Friday uses: each script reads the page it runs in and changes nothing the person sees.\nenum LobsterScripts {\n";
for (const k of ["markdown", "compact", "semantic", "forms"]) out += `    static let ${k} = ###"""\n${s[k]}\n"""###\n`;
writeFileSync(new URL("../Sources/Onward/LobsterScripts.swift", import.meta.url), out + "}\n");
