import { createHmac } from "node:crypto";
import type { NextRequest } from "next/server";
import { createServiceClient } from "@/lib/supabase/admin";

export async function reserveGuestAssessment(request: NextRequest, device: string) {
  const ip = process.env.VERCEL ? request.headers.get("x-vercel-forwarded-for")?.split(",")[0] : null;
  const secret = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!secret || (process.env.VERCEL && !ip)) throw new Error("Guest admission unavailable");
  const network = ip ? createHmac("sha256", secret)
    .update(`powr-guest:${new Date().toISOString().slice(0, 10)}:${ip}`).digest("hex") : null;
  const db = createServiceClient();
  const { data, error } = await db.rpc("reserve_guest_assessment", { p_device: device, p_network: network });
  if (error) throw error;
  if (!data) return null;
  return async (completed: boolean) => {
    const table = db.from("assessment_guest_limits");
    const operation = completed
      ? table.update({ expires_at: new Date(Date.now() + 365 * 86400000).toISOString() })
      : table.delete();
    const { error } = await operation.eq("bucket", `device:${device}`);
    if (error) throw error;
  };
}
