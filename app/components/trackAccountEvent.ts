import { track } from "@vercel/analytics";

export async function trackAccountEvent(name: string, values: Record<string, string | number>) {
  try {
    const res = await fetch("/api/account/consent", { cache: "no-store" });
    if (res.ok && (await res.json()).canMeasureAds === true) track(name, values);
  } catch {
    // Optional measurement must never interrupt checkout or report access.
  }
}
