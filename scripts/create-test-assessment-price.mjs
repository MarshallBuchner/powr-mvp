import Stripe from "stripe";

const key = process.env.STRIPE_SECRET_KEY;
if (!key?.startsWith("sk_test_")) throw new Error("A Stripe sandbox secret key is required");
const stripe = new Stripe(key);
const lookup = "powr_skating_five_cad_499";
const existing = await stripe.prices.list({ lookup_keys: [lookup], active: true, limit: 1 });
const price = existing.data[0] ?? await stripe.prices.create({
  currency: "cad",
  unit_amount: 499,
  lookup_key: lookup,
  product_data: { name: "POWR Skating Assessment Pack", metadata: { credits: "5" } },
}, { idempotencyKey: lookup });
if (price.livemode || price.type !== "one_time" || price.unit_amount !== 499 || price.currency !== "cad") {
  throw new Error("Unexpected pack configuration");
}
console.log("STRIPE_TEST_ASSESSMENT_PACK_499_PRICE_ID=" + price.id);
