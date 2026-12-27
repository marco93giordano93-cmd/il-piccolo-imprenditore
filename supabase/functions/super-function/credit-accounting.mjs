// Pure accounting helpers. No network, secrets or production pricing.
// Rates: integer units per 1,000,000 tokens, set by the server.
// A credit rate and a provider cost rate (e.g. micro-USD) are separate.
const MILLION = 1_000_000n;

function integer(value, name) {
  if (!Number.isSafeInteger(value) || value < 0) {
    throw new RangeError(name + " must be a non-negative safe integer");
  }
  return BigInt(value);
}

function rateTotal(input, cached, output, rates) {
  const ordinaryRate = integer(rates.input, "input rate");
  const cachedRate = integer(rates.cachedInput, "cached input rate");
  const outputRate = integer(rates.output, "output rate");
  const numerator = (input - cached) * ordinaryRate +
    cached * cachedRate + output * outputRate;
  const rounded = (numerator + MILLION - 1n) / MILLION;
  if (rounded > BigInt(Number.MAX_SAFE_INTEGER)) {
    throw new RangeError("accounting overflow");
  }
  return Number(rounded);
}

// Counts input tokens including cached input; output includes reasoning tokens.
export function accountUsage(usage, creditRates, providerCostRates) {
  const input = integer(usage?.input_tokens, "input_tokens");
  const output = integer(usage?.output_tokens, "output_tokens");
  const cached = integer(usage?.input_tokens_details?.cached_tokens ?? 0, "cached_tokens");
  if (cached > input) throw new RangeError("cached_tokens exceeds input_tokens");
  if (usage?.total_tokens !== undefined &&
      integer(usage.total_tokens, "total_tokens") !== input + output) {
    throw new RangeError("inconsistent total_tokens");
  }
  return {
    inputTokens: Number(input),
    cachedInputTokens: Number(cached),
    outputTokens: Number(output),
    credits: rateTotal(input, cached, output, creditRates),
    providerCostMicrounits: rateTotal(input, cached, output, providerCostRates)
  };
}

export function maximumReservation(maxInputTokens, maxOutputTokens, creditRates) {
  const input = integer(maxInputTokens, "maxInputTokens");
  const output = integer(maxOutputTokens, "maxOutputTokens");
  // Use the higher rate, even if a future model charges more for cached input.
  integer(creditRates.input, "input rate");
  integer(creditRates.cachedInput, "cached input rate");
  const worstRate = Math.max(creditRates.input, creditRates.cachedInput);
  const reservation = rateTotal(input, 0n, output, {
    input: worstRate, cachedInput: creditRates.cachedInput, output: creditRates.output
  });
  if (reservation <= 0) throw new RangeError("reservation must be positive");
  return reservation;
}

export function settleReservation(reserved, actual) {
  integer(reserved, "reserved credits");
  integer(actual, "actual credits");
  if (reserved <= 0 || actual > reserved) throw new RangeError("charge exceeds reservation");
  return { chargedCredits: actual, refundedCredits: reserved - actual };
}
