export const FAIL_MODES = ["none", "error", "partial", "slow", "not-ready"] as const;
export type FailMode = (typeof FAIL_MODES)[number];

export type AppConfig = {
  port: number;
  version: string;
  failMode: FailMode;
  corsOrigin: string;
  /** Fraction of /api requests that fail when failMode is "partial". */
  partialFailureRate: number;
  /** Added latency in ms when failMode is "slow". */
  slowDelayMs: number;
  /** Orders at or above this subtotal ship for free. */
  freeShippingThreshold: number;
  flatShippingFee: number;
};

function parseFailMode(value: string | undefined): FailMode {
  const mode = (value ?? "none").toLowerCase();
  return (FAIL_MODES as readonly string[]).includes(mode) ? (mode as FailMode) : "none";
}

export function loadConfig(env: NodeJS.ProcessEnv = process.env): AppConfig {
  return {
    port: Number(env.PORT ?? 3000),
    version: env.APP_VERSION ?? "dev",
    failMode: parseFailMode(env.FAIL_MODE),
    corsOrigin: env.CORS_ORIGIN ?? "http://localhost:5173",
    partialFailureRate: Number(env.PARTIAL_FAILURE_RATE ?? 0.3),
    slowDelayMs: Number(env.SLOW_DELAY_MS ?? 1200),
    freeShippingThreshold: 100,
    flatShippingFee: 9.99
  };
}
