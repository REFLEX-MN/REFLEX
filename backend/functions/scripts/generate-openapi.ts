import { mkdir, writeFile } from "fs/promises";
import { join } from "path";
import { buildApp } from "../src/app";

async function main() {
    const app = await buildApp({ skipBootstrapping: true });
    await app.ready();
    const output = app.swagger();
    const outDir = join(process.cwd(), "../../shared/contracts/openapi");
    await mkdir(outDir, { recursive: true });
    await writeFile(join(outDir, "backend-v1.json"), JSON.stringify(output, null, 2));
    await app.close();
}

main().catch((error) => {
    console.error(error);
    process.exit(1);
});
