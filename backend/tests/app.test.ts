import { describe, expect, it, vi } from "vitest";
import request from "supertest";
import { Prisma, type PrismaClient } from "@prisma/client";
import { createApp } from "../src/app.js";
import { loadConfig, type FailMode } from "../src/config.js";

const products = [
  { id: 1, sku: "A", name: "Laptop", price: new Prisma.Decimal("1000.00"), stock: 5, category: "computers" },
  { id: 2, sku: "B", name: "Mouse", price: new Prisma.Decimal("20.00"), stock: 1, category: "accessories" }
];

function fakePrisma(overrides: Record<string, unknown> = {}) {
  return {
    $queryRaw: vi.fn().mockResolvedValue([{ "?column?": 1 }]),
    product: {
      findMany: vi.fn(async ({ where }: { where?: { id?: { in: number[] } } } = {}) =>
        where?.id ? products.filter((p) => where.id!.in.includes(p.id)) : products
      ),
      findUnique: vi.fn(async ({ where }: { where: { id: number } }) => products.find((p) => p.id === where.id) ?? null)
    },
    ...overrides
  } as unknown as PrismaClient;
}

function buildApp(failMode: FailMode = "none", prisma = fakePrisma()) {
  const config = { ...loadConfig({}), version: "v9.9.9-test", failMode, partialFailureRate: 1 };
  return createApp({ prisma, config });
}

describe("operational endpoints", () => {
  it("reports health with the running version", async () => {
    const res = await request(buildApp()).get("/health");
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({ status: "healthy", version: "v9.9.9-test", failMode: "none" });
  });

  it("is ready when the database answers", async () => {
    const res = await request(buildApp()).get("/ready");
    expect(res.status).toBe(200);
  });

  it("is not ready when the database is unreachable", async () => {
    const prisma = fakePrisma({ $queryRaw: vi.fn().mockRejectedValue(new Error("down")) });
    const res = await request(buildApp("none", prisma)).get("/ready");
    expect(res.status).toBe(503);
  });

  it("exposes request metrics labelled with route, status and version", async () => {
    const app = buildApp();
    await request(app).get("/api/products/1");
    const res = await request(app).get("/metrics");
    expect(res.status).toBe(200);
    expect(res.text).toMatch(
      /http_requests_total\{method="GET",route="\/api\/products\/:id",status_code="200",app="storefront-api",version="v9.9.9-test"\} 1/
    );
  });

  it("counts injected failures under the /api route so canary analysis sees them", async () => {
    const app = buildApp("error");
    await request(app).get("/api/products");
    const res = await request(app).get("/metrics");
    expect(res.text).toContain('route="/api/*",status_code="500"');
  });

  it("labels unknown paths as unmatched to bound metric cardinality", async () => {
    const app = buildApp();
    await request(app).get("/no/such/path/123");
    const res = await request(app).get("/metrics");
    expect(res.text).toContain('route="unmatched",status_code="404"');
  });
});

describe("catalogue", () => {
  it("lists products", async () => {
    const res = await request(buildApp()).get("/api/products");
    expect(res.status).toBe(200);
    expect(res.body).toHaveLength(2);
  });

  it("returns 404 for a missing product", async () => {
    const res = await request(buildApp()).get("/api/products/999");
    expect(res.status).toBe(404);
  });

  it("rejects a non-numeric product id", async () => {
    const res = await request(buildApp()).get("/api/products/abc");
    expect(res.status).toBe(400);
  });
});

describe("cart quote", () => {
  it("prices a cart, merging duplicate lines and charging shipping under the threshold", async () => {
    const res = await request(buildApp())
      .post("/api/cart/quote")
      .send({ items: [{ productId: 2, quantity: 1 }, { productId: 2, quantity: 1 }] });
    expect(res.status).toBe(200);
    expect(res.body.subtotal).toBe("40");
    expect(res.body.shipping).toBe("9.99");
    expect(res.body.total).toBe("49.99");
    expect(res.body.items[0]).toMatchObject({ productId: 2, quantity: 2, inStock: false });
  });

  it("ships free over the threshold", async () => {
    const res = await request(buildApp())
      .post("/api/cart/quote")
      .send({ items: [{ productId: 1, quantity: 1 }] });
    expect(res.body.shipping).toBe("0");
    expect(res.body.total).toBe("1000");
  });

  it("rejects an empty cart", async () => {
    const res = await request(buildApp()).post("/api/cart/quote").send({ items: [] });
    expect(res.status).toBe(400);
  });

  it("returns 404 for an unknown product", async () => {
    const res = await request(buildApp())
      .post("/api/cart/quote")
      .send({ items: [{ productId: 42, quantity: 1 }] });
    expect(res.status).toBe(404);
  });
});

describe("checkout validation", () => {
  it("requires a valid email", async () => {
    const res = await request(buildApp())
      .post("/api/checkout")
      .send({ customerName: "Ada", customerEmail: "not-an-email", items: [{ productId: 1, quantity: 1 }] });
    expect(res.status).toBe(400);
    expect(res.body.details[0].path).toBe("customerEmail");
  });
});

describe("failure injection", () => {
  it("FAIL_MODE=error fails API calls but keeps probes healthy", async () => {
    const app = buildApp("error");
    expect((await request(app).get("/api/products")).status).toBe(500);
    expect((await request(app).get("/health")).status).toBe(200);
    expect((await request(app).get("/live")).status).toBe(200);
  });

  it("FAIL_MODE=partial fails the configured fraction of API calls", async () => {
    const res = await request(buildApp("partial")).get("/api/products");
    expect(res.status).toBe(500);
  });

  it("FAIL_MODE=not-ready fails the readiness probe", async () => {
    const res = await request(buildApp("not-ready")).get("/ready");
    expect(res.status).toBe(503);
  });
});

describe("config", () => {
  it("falls back to none for unknown fail modes", () => {
    expect(loadConfig({ FAIL_MODE: "explode" }).failMode).toBe("none");
  });
});
