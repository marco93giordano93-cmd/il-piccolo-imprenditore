import test from 'node:test';
import assert from 'node:assert/strict';
import { accountUsage, maximumReservation, settleReservation } from '../supabase/functions/super-function/credit-accounting.mjs';

// Synthetic test rates only, NOT a commercial list or actual provider rates.
const credits = { input: 1_000_000, cachedInput: 200_000, output: 3_000_000 };
const cost = { input: 500_000, cachedInput: 100_000, output: 2_000_000 };
const usage = { input_tokens: 1000, input_tokens_details: { cached_tokens: 200 }, output_tokens: 300, total_tokens: 1300 };

test('separate accounting for credits and provider cost, including cached tokens', () => {
  assert.deepEqual(accountUsage(usage, credits, cost), {
    inputTokens: 1000, cachedInputTokens: 200, outputTokens: 300,
    credits: 1740, providerCostMicrounits: 1020
  });
});
test('worst-case reservation is sufficient and unused credits are released', () => {
  const reserved = maximumReservation(1000, 500, credits);
  assert.equal(reserved, 2500);
  assert.deepEqual(settleReservation(reserved, accountUsage(usage, credits, cost).credits),
    { chargedCredits: 1740, refundedCredits: 760 });
});
test('failed call refunds the entire reservation', () => {
  assert.deepEqual(settleReservation(2500, 0), { chargedCredits: 0, refundedCredits: 2500 });
});
test('rejects missing or inconsistent token usage', () => {
  assert.throws(() => accountUsage({}, credits, cost));
  assert.throws(() => accountUsage({...usage, total_tokens: 13}, credits, cost));
  assert.throws(() => accountUsage({...usage, input_tokens_details:{cached_tokens:1001}}, credits, cost));
});
test('rejects negative and fractional rates or token counts', () => {
  assert.throws(() => accountUsage({...usage, output_tokens:-1}, credits, cost));
  assert.throws(() => accountUsage(usage, {...credits, output:0.1}, cost));
  assert.throws(() => maximumReservation(1,1,{...credits,cachedInput:-1}));
  assert.throws(() => maximumReservation(1,1,{...credits,input:-1}));
});
test('rounds fractions up once rather than per token', () => {
  const small = {input:1,cachedInput:0,output:1};
  assert.equal(accountUsage({input_tokens:1,output_tokens:1},small,small).credits, 1);
});
test('rejects over-reservation charges and overflow', () => {
  assert.throws(() => settleReservation(10,11));
  assert.throws(() => accountUsage({input_tokens:Number.MAX_SAFE_INTEGER,output_tokens:0},
    {...credits,input:Number.MAX_SAFE_INTEGER},cost));
});
test('reservation covers unusual higher cached pricing', () => {
  assert.equal(maximumReservation(10, 0, {...credits,cachedInput:2_000_000}),20);
});
test('reservation dominates all tested valid usage combinations', () => {
  const reserved = maximumReservation(50, 20, credits);
  for (let input=0;input<=50;input+=5) {
    for(let cached=0;cached<=input;cached++) {
      for(let output=0;output<=20;output+=5) {
        const used=accountUsage({input_tokens:input,input_tokens_details:{cached_tokens:cached},output_tokens:output},credits,cost).credits;
        assert.ok(used<=reserved);
      }
    }
  }
});
