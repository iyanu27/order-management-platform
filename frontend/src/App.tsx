import { useCallback, useEffect, useMemo, useState } from "react";
import { api, money, type CartLine, type Order, type Product, type Quote } from "./api";

type View = "shop" | "orders";

const CART_KEY = "storefront.cart";

function loadCart(): CartLine[] {
  try {
    return JSON.parse(localStorage.getItem(CART_KEY) ?? "[]");
  } catch {
    return [];
  }
}

export default function App() {
  const [view, setView] = useState<View>("shop");
  const [products, setProducts] = useState<Product[]>([]);
  const [category, setCategory] = useState("all");
  const [cart, setCart] = useState<CartLine[]>(loadCart);
  const [cartOpen, setCartOpen] = useState(false);
  const [apiVersion, setApiVersion] = useState("…");
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [lastOrder, setLastOrder] = useState<Order | null>(null);

  const refreshProducts = useCallback(async () => {
    try {
      setProducts(await api.products());
      setError(null);
    } catch (e) {
      setError(e instanceof Error ? e.message : "Could not reach the store API");
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    refreshProducts();
    api.version().then((v) => setApiVersion(v.version)).catch(() => setApiVersion("unavailable"));
  }, [refreshProducts]);

  useEffect(() => {
    try {
      localStorage.setItem(CART_KEY, JSON.stringify(cart));
    } catch {
      // Storage can be unavailable (private mode); the cart still works in memory.
    }
  }, [cart]);

  const categories = useMemo(() => ["all", ...new Set(products.map((p) => p.category))], [products]);
  const visible = category === "all" ? products : products.filter((p) => p.category === category);
  const cartCount = cart.reduce((n, line) => n + line.quantity, 0);

  function addToCart(productId: number) {
    setCart((lines) => {
      const existing = lines.find((l) => l.productId === productId);
      return existing
        ? lines.map((l) => (l.productId === productId ? { ...l, quantity: l.quantity + 1 } : l))
        : [...lines, { productId, quantity: 1 }];
    });
    setCartOpen(true);
  }

  function setQuantity(productId: number, quantity: number) {
    setCart((lines) =>
      quantity <= 0
        ? lines.filter((l) => l.productId !== productId)
        : lines.map((l) => (l.productId === productId ? { ...l, quantity } : l))
    );
  }

  async function onOrderPlaced(order: Order) {
    setCart([]);
    setCartOpen(false);
    setLastOrder(order);
    await refreshProducts();
  }

  return (
    <div className="app">
      <header className="topbar">
        <button className="brand" onClick={() => setView("shop")}>
          <span className="logo">◆</span> Storefront
        </button>
        <nav>
          <button className={view === "shop" ? "link active" : "link"} onClick={() => setView("shop")}>
            Shop
          </button>
          <button className={view === "orders" ? "link active" : "link"} onClick={() => setView("orders")}>
            My orders
          </button>
          <button className="cart-button" onClick={() => setCartOpen(true)} aria-label="Open cart">
            Cart <span className="count">{cartCount}</span>
          </button>
        </nav>
      </header>

      {error && <div className="banner error">⚠ {error}</div>}
      {lastOrder && (
        <div className="banner success">
          ✓ Order #{lastOrder.id} confirmed — {money(lastOrder.total)}. A receipt was sent to {lastOrder.customerEmail}.
          <button className="link" onClick={() => setLastOrder(null)}>
            Dismiss
          </button>
        </div>
      )}

      <main>
        {view === "shop" ? (
          <>
            <section className="hero">
              <h1>Gear for focused work</h1>
              <p>Free shipping on orders over $100.</p>
            </section>

            <div className="chips">
              {categories.map((c) => (
                <button key={c} className={c === category ? "chip active" : "chip"} onClick={() => setCategory(c)}>
                  {c}
                </button>
              ))}
            </div>

            {loading ? (
              <p className="muted">Loading products…</p>
            ) : (
              <section className="products">
                {visible.map((product) => (
                  <article className="product" key={product.id}>
                    <div className="thumb" aria-hidden>
                      {product.name.slice(0, 1)}
                    </div>
                    <div className="product-body">
                      <span className="tag">{product.category}</span>
                      <h3>{product.name}</h3>
                      <p className="muted">{product.description}</p>
                    </div>
                    <div className="product-foot">
                      <strong>{money(product.price)}</strong>
                      <button disabled={product.stock === 0} onClick={() => addToCart(product.id)}>
                        {product.stock === 0 ? "Sold out" : "Add to cart"}
                      </button>
                    </div>
                    {product.stock > 0 && product.stock <= 5 && <p className="low">Only {product.stock} left</p>}
                  </article>
                ))}
              </section>
            )}
          </>
        ) : (
          <OrderHistory />
        )}
      </main>

      <footer>
        API version <code>{apiVersion}</code>
      </footer>

      {cartOpen && (
        <CartDrawer
          cart={cart}
          products={products}
          onClose={() => setCartOpen(false)}
          onQuantity={setQuantity}
          onPlaced={onOrderPlaced}
        />
      )}
    </div>
  );
}

function CartDrawer(props: {
  cart: CartLine[];
  products: Product[];
  onClose: () => void;
  onQuantity: (productId: number, quantity: number) => void;
  onPlaced: (order: Order) => void;
}) {
  const { cart, products, onClose, onQuantity, onPlaced } = props;
  const [quote, setQuote] = useState<Quote | null>(null);
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);

  // Prices always come from the server, never from client state.
  useEffect(() => {
    if (cart.length === 0) {
      setQuote(null);
      return;
    }
    let cancelled = false;
    api
      .quote(cart)
      .then((q) => !cancelled && setQuote(q))
      .catch((e) => !cancelled && setError(e.message));
    return () => {
      cancelled = true;
    };
  }, [cart]);

  async function checkout(event: React.FormEvent) {
    event.preventDefault();
    setSubmitting(true);
    setError(null);
    try {
      onPlaced(await api.checkout(name, email, cart));
    } catch (e) {
      setError(e instanceof Error ? e.message : "Checkout failed");
    } finally {
      setSubmitting(false);
    }
  }

  const productName = (id: number) => products.find((p) => p.id === id)?.name ?? `Product ${id}`;
  const outOfStock = quote?.items.some((i) => !i.inStock);

  return (
    <div className="overlay" onClick={onClose}>
      <aside className="drawer" onClick={(e) => e.stopPropagation()} aria-label="Cart">
        <div className="drawer-head">
          <h2>Your cart</h2>
          <button className="link" onClick={onClose}>
            Close
          </button>
        </div>

        {cart.length === 0 ? (
          <p className="muted">Your cart is empty.</p>
        ) : (
          <>
            <ul className="lines">
              {cart.map((line) => {
                const priced = quote?.items.find((i) => i.productId === line.productId);
                return (
                  <li key={line.productId}>
                    <div>
                      <strong>{productName(line.productId)}</strong>
                      {priced && !priced.inStock && <span className="low"> · not enough stock</span>}
                    </div>
                    <div className="qty">
                      <button onClick={() => onQuantity(line.productId, line.quantity - 1)} aria-label="Decrease">
                        −
                      </button>
                      <span>{line.quantity}</span>
                      <button onClick={() => onQuantity(line.productId, line.quantity + 1)} aria-label="Increase">
                        +
                      </button>
                      <span className="line-total">{priced ? money(priced.lineTotal) : "…"}</span>
                    </div>
                  </li>
                );
              })}
            </ul>

            {quote && (
              <dl className="totals">
                <dt>Subtotal</dt>
                <dd>{money(quote.subtotal)}</dd>
                <dt>Shipping</dt>
                <dd>{Number(quote.shipping) === 0 ? "Free" : money(quote.shipping)}</dd>
                <dt className="grand">Total</dt>
                <dd className="grand">{money(quote.total)}</dd>
              </dl>
            )}

            <form className="checkout" onSubmit={checkout}>
              <label>
                Full name
                <input value={name} onChange={(e) => setName(e.target.value)} required autoComplete="name" />
              </label>
              <label>
                Email
                <input
                  type="email"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  required
                  autoComplete="email"
                />
              </label>
              {error && <p className="form-error">{error}</p>}
              <button type="submit" disabled={submitting || !quote || outOfStock}>
                {submitting ? "Placing order…" : `Place order${quote ? ` · ${money(quote.total)}` : ""}`}
              </button>
            </form>
          </>
        )}
      </aside>
    </div>
  );
}

function OrderHistory() {
  const [email, setEmail] = useState("");
  const [orders, setOrders] = useState<Order[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  async function lookup(event: React.FormEvent) {
    event.preventDefault();
    setError(null);
    try {
      setOrders(await api.orders(email));
    } catch (e) {
      setError(e instanceof Error ? e.message : "Lookup failed");
    }
  }

  return (
    <section className="orders">
      <h1>My orders</h1>
      <form className="lookup" onSubmit={lookup}>
        <input type="email" placeholder="you@example.com" value={email} onChange={(e) => setEmail(e.target.value)} required />
        <button type="submit">Find orders</button>
      </form>
      {error && <p className="form-error">{error}</p>}
      {orders?.length === 0 && <p className="muted">No orders for that email yet.</p>}
      {orders?.map((order) => (
        <article className="order" key={order.id}>
          <header>
            <strong>Order #{order.id}</strong>
            <span className="tag">{order.status}</span>
            <span className="muted">{new Date(order.createdAt).toLocaleString()}</span>
          </header>
          <ul>
            {order.items.map((item) => (
              <li key={item.id}>
                {item.quantity} × {item.product.name} <span className="muted">@ {money(item.unitPrice)}</span>
              </li>
            ))}
          </ul>
          <p>
            Total <strong>{money(order.total)}</strong>
          </p>
        </article>
      ))}
    </section>
  );
}
