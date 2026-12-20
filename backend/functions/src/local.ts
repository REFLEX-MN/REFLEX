import { buildApp } from "./app";

async function main() {
    const app = await buildApp();
    await app.listen({ port: 8787, host: "0.0.0.0" });
}

main().catch((error) => {
    console.error(error);
    process.exit(1);
});
