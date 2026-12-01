import "dotenv/config";
import { PrismaClient } from "@prisma/client";

const prisma = new PrismaClient();

// Idempotent: upserts by SKU so it is safe to run on every deploy.
// Existing stock levels are left alone; only catalogue details are refreshed.
const catalogue = [
  { sku: "LAP-14-PRO", name: "Laptop Pro 14", category: "computers", price: 1299.99, stock: 15, description: "14-inch business laptop, 16GB RAM, 512GB SSD" },
  { sku: "MON-27-4K", name: "27\" 4K Monitor", category: "computers", price: 379.0, stock: 20, description: "IPS panel with USB-C power delivery" },
  { sku: "KEY-MECH-WL", name: "Wireless Mechanical Keyboard", category: "accessories", price: 89.99, stock: 40, description: "Hot-swappable switches, Bluetooth and 2.4GHz" },
  { sku: "MSE-ERGO", name: "Ergonomic Mouse", category: "accessories", price: 49.5, stock: 60, description: "Vertical grip, silent clicks" },
  { sku: "DOCK-USBC", name: "USB-C Dock", category: "accessories", price: 149.99, stock: 25, description: "Dual display, 100W passthrough, Ethernet" },
  { sku: "HP-ANC", name: "Noise-Cancelling Headphones", category: "audio", price: 249.0, stock: 30, description: "Over-ear, 30-hour battery" },
  { sku: "SPK-MINI", name: "Portable Speaker", category: "audio", price: 59.99, stock: 45, description: "Waterproof, pairs in stereo" },
  { sku: "CAM-HD", name: "1080p Webcam", category: "accessories", price: 69.0, stock: 35, description: "Auto-focus with privacy shutter" },
  { sku: "BAG-15", name: "Laptop Backpack", category: "bags", price: 79.0, stock: 50, description: "Fits 15-inch laptops, water-resistant" },
  { sku: "SSD-1TB", name: "1TB Portable SSD", category: "storage", price: 109.0, stock: 40, description: "USB 3.2, up to 1,050MB/s" }
];

async function main() {
  for (const { stock, ...details } of catalogue) {
    await prisma.product.upsert({
      where: { sku: details.sku },
      create: { ...details, stock },
      update: details
    });
  }
  console.log(`Seeded ${catalogue.length} products.`);
}

main()
  .catch((error) => {
    console.error(error);
    process.exit(1);
  })
  .finally(async () => {
    await prisma.$disconnect();
  });
