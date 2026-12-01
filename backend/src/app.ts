import crypto from "node:crypto";
import express from "express";
import cors from "cors";
import helmet from "helmet";
import { Prisma, PrismaClient } from "@prisma/client";
import { z } from "zod";
import type { AppConfig } from "./config.js";
import { createMetrics } from "./metrics.js";

type Deps = {
  prisma: PrismaClient;
  config: AppConfig;
};

/** Probe and scrape endpoints are excluded from request logs to keep them readable. */
const QUIET_PATHS = new Set(["/live", "/ready", "/metrics"]);

const cartItemSchema = z.object({
  productId: z.coerce.number().int().positive(),
  quantity: z.coerce.number().int().min(1).max(20)
});

const cartSchema = z.object({
  items: z.array(cartItemSchema).min(1).max(50)
});

const checkoutSchema = cartSchema.extend({
  customerName: z.string().trim().min(1).max(120),
  customerEmail: z.email().max(200)
});

const productSchema = z.object({
  sku: z.string().trim().min(1).max(40),
  name: z.string().trim().min(1).max(120),
  description: z.string().max(1000).optional(),
  category: z.string().trim().min(1).max(40).default("general"),
  imageUrl: z.url().optional(),
  price: z.coerce.number().positive(),
  stock: z.coerce.number().int().min(0)
});

class CheckoutError extends Error {
  constructor(
    readonly status: number,
    readonly reason: string,
    message: string
  ) {
    super(message);
  }
}

/** Collapse duplicate product lines so stock is checked once per product. */
function mergeItems(items: z.infer<typeof cartItemSchema>[]) {
  const merged = new Map<number, number>();
  for (const item of items) {
    merged.set(item.productId, (merged.get(item.productId) ?? 0) + item.quantity);
  }
  return [...merged].map(([productId, quantity]) => ({ productId, quantity }));
}

function validationError(res: express.Response, error: z.ZodError) {
  return res.status(400).json({
    error: "Invalid request",
    details: error.issues.map((issue) => ({ path: issue.path.join("."), message: issue.message }))
  });
}

export function createApp({ prisma, config }: Deps) {
  const app = express();
  const metrics = createMetrics(config.version);
  const Decimal = Prisma.Decimal;

  function priceCart(
    lines: { productId: number; quantity: number }[],
    products: { id: number; name: string; price: Prisma.Decimal; stock: number }[]
  ) {
    const byId = new Map(products.map((p) => [p.id, p]));
    const items = lines.map((line) => {
      const product = byId.get(line.productId);
      if (!product) {
        throw new CheckoutError(404, "product_not_found", `Product ${line.productId} not found`);
      }
      const unitPrice = new Decimal(product.price);
      return {
        productId: product.id,
        name: product.name,
        quantity: line.quantity,
        unitPrice,
        lineTotal: unitPrice.mul(line.quantity),
        inStock: product.stock >= line.quantity
      };
    });
    const subtotal = items.reduce((sum, item) => sum.add(item.lineTotal), new Decimal(0));
    const shipping = subtotal.gte(config.freeShippingThreshold)
      ? new Decimal(0)
      : new Decimal(config.flatShippingFee);
    return { items, subtotal, shipping, total: subtotal.add(shipping) };
  }

  app.disable("x-powered-by");
  app.use(helmet());
  app.use(cors({ origin: config.corsOrigin }));
  app.use(express.json({ limit: "100kb" }));

  // Request id, metrics and structured logs for every request.
  app.use((req, res, next) => {
    const requestId = req.header("x-request-id") ?? crypto.randomUUID();
    res.setHeader("x-request-id", requestId);
    const start = process.hrtime.bigint();

    res.on("finish", () => {
      const seconds = Number(process.hrtime.bigint() - start) / 1e9;
      // Use the matched route template (e.g. /api/products/:id) to bound label cardinality.
      // Requests answered by router middleware (e.g. failure injection) count as "/api/*".
      const route = req.route?.path
        ? `${req.baseUrl}${req.route.path}`
        : req.baseUrl
          ? `${req.baseUrl}/*`
          : "unmatched";
      const labels = { method: req.method, route, status_code: String(res.statusCode) };
      metrics.httpRequestsTotal.inc(labels);
      metrics.httpRequestDuration.observe(labels, seconds);

      if (!QUIET_PATHS.has(req.path)) {
        console.log(
          JSON.stringify({
            ts: new Date().toISOString(),
            level: res.statusCode >= 500 ? "error" : "info",
            msg: "request",
            requestId,
            method: req.method,
            path: req.path,
            status: res.statusCode,
            durationMs: Math.round(seconds * 1000),
            version: config.version
          })
        );
      }
    });
    next();
  });

  // ---- Operational endpoints -------------------------------------------------

  app.get("/live", (_req, res) => {
    res.json({ status: "alive" });
  });

  app.get("/ready", async (_req, res) => {
    if (config.failMode === "not-ready") {
      return res.status(503).json({ status: "not-ready", reason: "fail mode" });
    }
    try {
      await prisma.$queryRaw`SELECT 1`;
      res.json({ status: "ready", database: "connected" });
    } catch {
      res.status(503).json({ status: "not-ready", database: "unavailable" });
    }
  });

  app.get("/health", (_req, res) => {
    res.json({
      status: "healthy",
      service: "storefront-api",
      version: config.version,
      failMode: config.failMode
    });
  });

  app.get("/metrics", async (_req, res) => {
    res.set("Content-Type", metrics.register.contentType);
    res.end(await metrics.register.metrics());
  });

  // ---- Storefront API --------------------------------------------------------

  const api = express.Router();

  // Controlled failure injection, used to prove that canary analysis aborts bad releases.
  api.use((_req, res, next) => {
    switch (config.failMode) {
      case "error":
        return res.status(500).json({ error: "Injected failure (FAIL_MODE=error)" });
      case "partial":
        if (Math.random() < config.partialFailureRate) {
          return res.status(500).json({ error: "Injected failure (FAIL_MODE=partial)" });
        }
        return next();
      case "slow":
        setTimeout(next, config.slowDelayMs);
        return;
      default:
        return next();
    }
  });

  api.get("/version", (_req, res) => {
    res.json({ version: config.version });
  });

  api.get("/products", async (req, res) => {
    const category = typeof req.query.category === "string" ? req.query.category : undefined;
    const products = await prisma.product.findMany({
      where: category ? { category } : undefined,
      orderBy: { id: "asc" }
    });
    res.json(products);
  });

  api.get("/products/:id", async (req, res) => {
    const id = Number(req.params.id);
    if (!Number.isInteger(id) || id <= 0) {
      return res.status(400).json({ error: "Invalid product id" });
    }
    const product = await prisma.product.findUnique({ where: { id } });
    if (!product) {
      return res.status(404).json({ error: "Product not found" });
    }
    res.json(product);
  });

  api.get("/categories", async (_req, res) => {
    const rows = await prisma.product.groupBy({
      by: ["category"],
      _count: { _all: true },
      orderBy: { category: "asc" }
    });
    res.json(rows.map((row) => ({ category: row.category, products: row._count._all })));
  });

  api.post("/products", async (req, res) => {
    const parsed = productSchema.safeParse(req.body);
    if (!parsed.success) {
      return validationError(res, parsed.error);
    }
    try {
      const product = await prisma.product.create({ data: parsed.data });
      res.status(201).json(product);
    } catch (error) {
      if (error instanceof Prisma.PrismaClientKnownRequestError && error.code === "P2002") {
        return res.status(409).json({ error: "A product with this SKU already exists" });
      }
      throw error;
    }
  });

  // Price a cart without placing an order. Used by the cart UI and the load generator.
  api.post("/cart/quote", async (req, res) => {
    const parsed = cartSchema.safeParse(req.body);
    if (!parsed.success) {
      return validationError(res, parsed.error);
    }
    const lines = mergeItems(parsed.data.items);
    const products = await prisma.product.findMany({
      where: { id: { in: lines.map((line) => line.productId) } }
    });
    try {
      res.json(priceCart(lines, products));
    } catch (error) {
      if (error instanceof CheckoutError) {
        return res.status(error.status).json({ error: error.message });
      }
      throw error;
    }
  });

  api.post("/checkout", async (req, res) => {
    const parsed = checkoutSchema.safeParse(req.body);
    if (!parsed.success) {
      metrics.checkoutFailures.inc({ reason: "validation" });
      return validationError(res, parsed.error);
    }
    const { customerName, customerEmail } = parsed.data;
    const lines = mergeItems(parsed.data.items);

    try {
      const order = await prisma.$transaction(async (tx) => {
        const products = await tx.product.findMany({
          where: { id: { in: lines.map((line) => line.productId) } }
        });
        const quote = priceCart(lines, products);

        // Conditional decrement: never oversell, even under concurrent checkouts.
        for (const line of lines) {
          const updated = await tx.product.updateMany({
            where: { id: line.productId, stock: { gte: line.quantity } },
            data: { stock: { decrement: line.quantity } }
          });
          if (updated.count === 0) {
            throw new CheckoutError(409, "out_of_stock", `Insufficient stock for product ${line.productId}`);
          }
        }

        return tx.order.create({
          data: {
            customerName,
            customerEmail,
            status: "CONFIRMED",
            subtotal: quote.subtotal,
            shipping: quote.shipping,
            total: quote.total,
            items: {
              create: quote.items.map((item) => ({
                productId: item.productId,
                quantity: item.quantity,
                unitPrice: item.unitPrice
              }))
            }
          },
          include: { items: { include: { product: true } } }
        });
      });

      metrics.ordersCreated.inc();
      metrics.revenue.inc(Number(order.total));
      res.status(201).json(order);
    } catch (error) {
      if (error instanceof CheckoutError) {
        metrics.checkoutFailures.inc({ reason: error.reason });
        return res.status(error.status).json({ error: error.message });
      }
      metrics.checkoutFailures.inc({ reason: "internal" });
      throw error;
    }
  });

  api.get("/orders", async (req, res) => {
    const email = typeof req.query.email === "string" ? req.query.email : undefined;
    const orders = await prisma.order.findMany({
      where: email ? { customerEmail: email } : undefined,
      include: { items: { include: { product: true } } },
      orderBy: { id: "desc" },
      take: 20
    });
    res.json(orders);
  });

  api.get("/orders/:id", async (req, res) => {
    const id = Number(req.params.id);
    if (!Number.isInteger(id) || id <= 0) {
      return res.status(400).json({ error: "Invalid order id" });
    }
    const order = await prisma.order.findUnique({
      where: { id },
      include: { items: { include: { product: true } } }
    });
    if (!order) {
      return res.status(404).json({ error: "Order not found" });
    }
    res.json(order);
  });

  app.use("/api", api);

  app.use((_req, res) => {
    res.status(404).json({ error: "Not found" });
  });

  app.use((err: unknown, _req: express.Request, res: express.Response, _next: express.NextFunction) => {
    console.error(
      JSON.stringify({
        ts: new Date().toISOString(),
        level: "error",
        msg: "unhandled_error",
        error: err instanceof Error ? err.message : String(err),
        version: config.version
      })
    );
    res.status(500).json({ error: "Internal server error" });
  });

  return app;
}
