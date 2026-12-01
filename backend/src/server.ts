import "dotenv/config";
import { PrismaClient } from "@prisma/client";
import { createApp } from "./app.js";
import { loadConfig } from "./config.js";

const config = loadConfig();
const prisma = new PrismaClient();
const app = createApp({ prisma, config });

const server = app.listen(config.port, () => {
  console.log(
    JSON.stringify({
      ts: new Date().toISOString(),
      level: "info",
      msg: "server_started",
      port: config.port,
      version: config.version,
      failMode: config.failMode
    })
  );
});

// Graceful shutdown: Kubernetes sends SIGTERM, then waits terminationGracePeriodSeconds.
function shutdown(signal: string) {
  console.log(JSON.stringify({ ts: new Date().toISOString(), level: "info", msg: "shutdown", signal }));
  server.close(async () => {
    await prisma.$disconnect();
    process.exit(0);
  });
  setTimeout(() => process.exit(1), 10_000).unref();
}

process.on("SIGTERM", () => shutdown("SIGTERM"));
process.on("SIGINT", () => shutdown("SIGINT"));
