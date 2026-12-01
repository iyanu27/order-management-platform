import client from "prom-client";

/**
 * All metrics live on a per-app registry so tests can create isolated apps.
 * `version` is attached to every series, so dashboards can split traffic
 * between the stable and canary releases.
 */
export function createMetrics(version: string) {
  const register = new client.Registry();
  // "app" rather than "service": Prometheus attaches its own `service` target label.
  register.setDefaultLabels({ app: "storefront-api", version });
  client.collectDefaultMetrics({ register });

  const httpRequestsTotal = new client.Counter({
    name: "http_requests_total",
    help: "HTTP requests handled, by route and status code",
    labelNames: ["method", "route", "status_code"] as const,
    registers: [register]
  });

  const httpRequestDuration = new client.Histogram({
    name: "http_request_duration_seconds",
    help: "HTTP request latency in seconds",
    labelNames: ["method", "route", "status_code"] as const,
    buckets: [0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5],
    registers: [register]
  });

  const ordersCreated = new client.Counter({
    name: "storefront_orders_created_total",
    help: "Orders successfully placed through checkout",
    registers: [register]
  });

  const revenue = new client.Counter({
    name: "storefront_revenue_total",
    help: "Sum of order totals placed through checkout",
    registers: [register]
  });

  const checkoutFailures = new client.Counter({
    name: "storefront_checkout_failures_total",
    help: "Checkout attempts that did not produce an order, by reason",
    labelNames: ["reason"] as const,
    registers: [register]
  });

  new client.Gauge({
    name: "storefront_build_info",
    help: "Always 1; labels describe the running build",
    registers: [register]
  }).set(1);

  return {
    register,
    httpRequestsTotal,
    httpRequestDuration,
    ordersCreated,
    revenue,
    checkoutFailures
  };
}

export type Metrics = ReturnType<typeof createMetrics>;
