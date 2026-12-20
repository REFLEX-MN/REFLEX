#!/usr/bin/env node

import { cpSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const functionsDir = path.resolve(__dirname, "..");
const projectRoot = path.resolve(functionsDir, "../..");
const sharedContractsDir = path.resolve(projectRoot, "shared/contracts");
const vendorDir = path.resolve(functionsDir, "vendor/contracts");

mkdirSync(vendorDir, { recursive: true });
rmSync(path.join(vendorDir, "dist"), { recursive: true, force: true });
cpSync(path.join(sharedContractsDir, "dist"), path.join(vendorDir, "dist"), { recursive: true });

const sharedPackage = JSON.parse(readFileSync(path.join(sharedContractsDir, "package.json"), "utf8"));
const vendorPackage = {
    name: "@reflex/contracts",
    version: sharedPackage.version || "0.1.0",
    private: true,
    main: "dist/index.js",
    types: "dist/index.d.ts",
    dependencies: sharedPackage.dependencies || {},
};

writeFileSync(path.join(vendorDir, "package.json"), `${JSON.stringify(vendorPackage, null, 2)}\n`);
console.log(`Synced vendor contracts to ${vendorDir}`);
