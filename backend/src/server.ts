import "dotenv/config";
import express from "express";
import cors from "cors";
import helmet from "helmet";
import { PrismaClient } from "@prisma/client";

const app = express();
const prisma = new PrismaClient();

const PORT = Number(process.env.PORT || 3000);
const CORS_ORIGIN = process.env.CORS_ORIGIN || "http://localhost:5173";

app.use(helmet());
app.use(cors({ origin: CORS_ORIGIN }));
app.use(express.json());

app.get("/", (_req, res) => {
  res.json({
    service: "order-platform-backend",
    message: "Order Management API is running",
    version: "1.0.0"
  });
});

app.get("/health", (_req, res) => {
  res.status(200).json({
    status: "healthy",
    service: "order-platform-backend"
  });
});

app.get("/ready", async (_req, res) => {
  try {
    await prisma.$queryRaw`SELECT 1`;
    res.status(200).json({
      status: "ready",
      database: "connected"
    });
  } catch {
    res.status(503).json({
      status: "not-ready",
      database: "unavailable"
    });
  }
});

app.get("/api/products", async (_req, res) => {
  const products = await prisma.product.findMany({
    orderBy: { id: "asc" }
  });

  res.json(products);
});

app.post("/api/products", async (req, res) => {
  const { name, description, price, stock } = req.body;

  if (!name || price === undefined || stock === undefined) {
    return res.status(400).json({
      error: "name, price and stock are required"
    });
  }

  const product = await prisma.product.create({
    data: {
      name,
      description,
      price: Number(price),
      stock: Number(stock)
    }
  });

  res.status(201).json(product);
});

app.get("/api/orders", async (_req, res) => {
  const orders = await prisma.order.findMany({
    include: { product: true },
    orderBy: { id: "desc" }
  });

  res.json(orders);
});

app.post("/api/orders", async (req, res) => {
  const { customer, productId, quantity } = req.body;

  if (!customer || !productId || !quantity) {
    return res.status(400).json({
      error: "customer, productId and quantity are required"
    });
  }

  const product = await prisma.product.findUnique({
    where: { id: Number(productId) }
  });

  if (!product) {
    return res.status(404).json({ error: "Product not found" });
  }

  if (product.stock < Number(quantity)) {
    return res.status(400).json({ error: "Insufficient stock" });
  }

  const order = await prisma.$transaction(async (tx) => {
    await tx.product.update({
      where: { id: product.id },
      data: {
        stock: {
          decrement: Number(quantity)
        }
      }
    });

    return tx.order.create({
      data: {
        customer,
        productId: product.id,
        quantity: Number(quantity),
        status: "PENDING"
      },
      include: { product: true }
    });
  });

  res.status(201).json(order);
});

app.get("/api/orders/:id", async (req, res) => {
  const order = await prisma.order.findUnique({
    where: { id: Number(req.params.id) },
    include: { product: true }
  });

  if (!order) {
    return res.status(404).json({ error: "Order not found" });
  }

  res.json(order);
});

app.use((err: unknown, _req: express.Request, res: express.Response, _next: express.NextFunction) => {
  console.error(err);
  res.status(500).json({ error: "Internal server error" });
});

app.listen(PORT, () => {
  console.log(`Backend API listening on port ${PORT}`);
});
