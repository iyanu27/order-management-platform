import { useEffect, useState } from "react";

type Product = {
  id: number;
  name: string;
  description?: string;
  price: string;
  stock: number;
};

type Order = {
  id: number;
  customer: string;
  quantity: number;
  status: string;
  product: Product;
};

const API_URL = import.meta.env.VITE_API_URL || "http://localhost:3000";

function App() {
  const [products, setProducts] = useState<Product[]>([]);
  const [orders, setOrders] = useState<Order[]>([]);
  const [customer, setCustomer] = useState("");
  const [productId, setProductId] = useState("");
  const [quantity, setQuantity] = useState("1");
  const [message, setMessage] = useState("Loading...");
  const [loading, setLoading] = useState(true);

  async function loadData() {
    try {
      setLoading(true);

      const [productsResponse, ordersResponse] = await Promise.all([
        fetch(`${API_URL}/api/products`),
        fetch(`${API_URL}/api/orders`)
      ]);

      if (!productsResponse.ok || !ordersResponse.ok) {
        throw new Error("API request failed");
      }

      setProducts(await productsResponse.json());
      setOrders(await ordersResponse.json());
      setMessage("Backend connected successfully.");
    } catch {
      setMessage("Could not connect to the backend API.");
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    loadData();
  }, []);

  async function createOrder(event: React.FormEvent) {
    event.preventDefault();

    const response = await fetch(`${API_URL}/api/orders`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json"
      },
      body: JSON.stringify({
        customer,
        productId: Number(productId),
        quantity: Number(quantity)
      })
    });

    const data = await response.json();

    if (!response.ok) {
      setMessage(data.error || "Could not create order.");
      return;
    }

    setCustomer("");
    setProductId("");
    setQuantity("1");
    setMessage(`Order #${data.id} created successfully.`);
    await loadData();
  }

  return (
    <div className="app">
      <header className="hero">
        <div>
          <p className="eyebrow">SRE Portfolio Project</p>
          <h1>Order Management Platform</h1>
          <p className="subtitle">
            React frontend + Node.js API + PostgreSQL
          </p>
        </div>
        <div className="status">{message}</div>
      </header>

      <main>
        <section className="card">
          <h2>Create Order</h2>

          <form onSubmit={createOrder} className="form">
            <label>
              Customer
              <input
                value={customer}
                onChange={(event) => setCustomer(event.target.value)}
                placeholder="Customer name"
                required
              />
            </label>

            <label>
              Product
              <select
                value={productId}
                onChange={(event) => setProductId(event.target.value)}
                required
              >
                <option value="">Select product</option>
                {products.map((product) => (
                  <option key={product.id} value={product.id}>
                    {product.name} — ${Number(product.price).toFixed(2)}
                  </option>
                ))}
              </select>
            </label>

            <label>
              Quantity
              <input
                type="number"
                min="1"
                value={quantity}
                onChange={(event) => setQuantity(event.target.value)}
                required
              />
            </label>

            <button type="submit">Create Order</button>
          </form>
        </section>

        <section className="grid">
          <div className="card">
            <h2>Products</h2>
            {loading ? (
              <p>Loading products...</p>
            ) : (
              <div className="items">
                {products.map((product) => (
                  <div className="item" key={product.id}>
                    <div>
                      <strong>{product.name}</strong>
                      <p>{product.description}</p>
                    </div>
                    <span>
                      ${Number(product.price).toFixed(2)} · {product.stock} in
                      stock
                    </span>
                  </div>
                ))}
              </div>
            )}
          </div>

          <div className="card">
            <h2>Orders</h2>
            {orders.length === 0 ? (
              <p>No orders yet.</p>
            ) : (
              <div className="items">
                {orders.map((order) => (
                  <div className="item" key={order.id}>
                    <div>
                      <strong>Order #{order.id}</strong>
                      <p>
                        {order.customer} · {order.product.name} · Qty{" "}
                        {order.quantity}
                      </p>
                    </div>
                    <span className="badge">{order.status}</span>
                  </div>
                ))}
              </div>
            )}
          </div>
        </section>
      </main>
    </div>
  );
}

export default App;
