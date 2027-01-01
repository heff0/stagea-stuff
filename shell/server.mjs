// Graceful QUIET shutdown wrapper for the Astro standalone Node server.
// Imports the compiled entry with autostart disabled, owns the HTTP server,
// and drains in-flight requests on SIGTERM/SIGINT before exiting.
process.env.ASTRO_NODE_AUTOSTART = "disabled";

const { startServer } = await import("./dist/server/entry.mjs");
const instance = startServer();
const httpServer = instance.server.server;

const sockets = new Set();
httpServer.on("connection", (socket) => {
  sockets.add(socket);
  socket.on("close", () => sockets.delete(socket));
});

let shuttingDown = false;
function shutdown(signal) {
  if (shuttingDown) return;
  shuttingDown = true;
  console.log(`[Shutdown] Intercepted ${signal}. Draining connections...`);
  const forceTimer = setTimeout(() => {
    console.warn("[Shutdown] Grace timeout reached; destroying remaining sockets.");
    for (const socket of sockets) socket.destroy();
    process.exit(1);
  }, 10000);
  forceTimer.unref();
  httpServer.close(() => {
    clearTimeout(forceTimer);
    console.log("[Shutdown] All connections drained. Exiting cleanly.");
    process.exit(0);
  });
  if (typeof httpServer.closeIdleConnections === "function") httpServer.closeIdleConnections();
}

process.on("SIGTERM", () => shutdown("SIGTERM"));
process.on("SIGINT", () => shutdown("SIGINT"));

instance.done.catch((error) => {
  console.error("[Server] Fatal server error:", error);
  process.exit(1);
});
