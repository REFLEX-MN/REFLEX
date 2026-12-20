import "fastify";

declare module "fastify" {
    interface FastifyRequest {
        viewer: import("./lib/auth").AuthenticatedViewer | null;
    }
}
