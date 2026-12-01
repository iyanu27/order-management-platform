// Same-origin by default: in Kubernetes the ingress routes /api to the API service,
// and in `npm run dev` Vite proxies /api to localhost:3000.
const API_URL = import.meta.env.VITE_API_URL ?? "";

export type Product = {
  id: number;
  sku: string;
  name: string;
  description?: string | null;
  category: string;
  price: string;
  stock: number;
};

export type CartLine = { productId: number; quantity: number };

export type Quote = {
  items: { productId: number; name: string; quantity: number; unitPrice: string; lineTotal: string; inStock: boolean }[];
  subtotal: string;
  shipping: string;
  total: string;
};

export type Order = {
  id: number;
  customerName: string;
  customerEmail: string | null;
  status: string;
  subtotal: string;
  shipping: string;
  total: string;
  createdAt: string;
  items: { id: number; quantity: number; unitPrice: string; product: Product }[];
};

export class ApiError extends Error {
  constructor(
    readonly status: number,
    message: string
  ) {
    super(message);
  }
}

async function call<T>(path: string, init?: RequestInit): Promise<T> {
  const response = await fetch(`${API_URL}${path}`, {
    ...init,
    headers: { "Content-Type": "application/json", ...init?.headers }
  });
  const body = await response.json().catch(() => ({}));
  if (!response.ok) {
    throw new ApiError(response.status, body.error ?? `Request failed (${response.status})`);
  }
  return body as T;
}

export const api = {
  products: () => call<Product[]>("/api/products"),
  version: () => call<{ version: string }>("/api/version"),
  quote: (items: CartLine[]) => call<Quote>("/api/cart/quote", { method: "POST", body: JSON.stringify({ items }) }),
  checkout: (customerName: string, customerEmail: string, items: CartLine[]) =>
    call<Order>("/api/checkout", {
      method: "POST",
      body: JSON.stringify({ customerName, customerEmail, items })
    }),
  orders: (email: string) => call<Order[]>(`/api/orders?email=${encodeURIComponent(email)}`)
};

export const money = (value: string | number) =>
  new Intl.NumberFormat("en-US", { style: "currency", currency: "USD" }).format(Number(value));
