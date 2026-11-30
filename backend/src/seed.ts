import "dotenv/config";
import { PrismaClient } from "@prisma/client";

const prisma = new PrismaClient();

async function main() {
  await prisma.order.deleteMany();
  await prisma.product.deleteMany();

  await prisma.product.createMany({
    data: [
      {
        name: "Laptop Pro",
        description: "14-inch business laptop",
        price: 1299.99,
        stock: 15
      },
      {
        name: "Wireless Keyboard",
        description: "Mechanical wireless keyboard",
        price: 89.99,
        stock: 40
      },
      {
        name: "USB-C Dock",
        description: "Multi-port USB-C docking station",
        price: 149.99,
        stock: 25
      }
    ]
  });

  console.log("Database seeded.");
}

main()
  .catch((error) => {
    console.error(error);
    process.exit(1);
  })
  .finally(async () => {
    await prisma.$disconnect();
  });
