import test from 'node:test';
import assert from 'node:assert/strict';
import {calculate,operationalReview,researchKey} from '../supabase/functions/opportunity-research/economy.mjs';
import {findFAQ,FAQ} from '../supabase/functions/beta-tutor/faq.mjs';
const e={gross_cents:12000,purchase_cents:8000,other_cents:500,fees_cents:700,reserve_cents:300};
test('integer cents, costs, fees, reserves and margin without AI',()=>assert.deepEqual(calculate(e,95),{total_cents:9500,margin_cents:2500,margin_percent:20.83}));
test('rejects insufficient liquidity, negative margin and fractional cents',()=>{
 assert.throws(()=>calculate(e,94.99));assert.throws(()=>calculate({...e,gross_cents:9500},95));assert.throws(()=>calculate({...e,fees_cents:1.5},95));
});
test('review requires evidenced finite inventory and evidence for amounts',()=>{
 const url='https://example.com/offer',r={category:'asset',sources:[{url}]},raw={min_capital_eur:95,verification:{supply_review:{mode:'finite',units_available:1,reviewed:true,conditions:'One verified unit',evidence_url:url},economics:{...e,evidence_url:url}}};
 assert.equal(operationalReview({verification:{}},raw,r).verification.economics.margin_cents,2500);
 assert.throws(()=>operationalReview({verification:{}},{...raw,verification:{...raw.verification,supply_review:{...raw.verification.supply_review,units_available:0}}},r));
 assert.throws(()=>operationalReview({verification:{}},{...raw,verification:{...raw.verification,supply_review:{...raw.verification.supply_review,evidence_url:'https://other.example/offer'}}},r));
});
test('same market category across capital levels shares research lock, canonical URL removes trackers',()=>{
 assert.equal(researchKey({country:'IT',category:'asset',capital_eur:25}),researchKey({country:'IT',category:'asset',capital_eur:250}));
 assert.equal(researchKey({},'https://example.com/offer?utm_medium=ad'),researchKey({},'https://example.com/offer'));
});
test('FAQ exact general questions only, personal content is not cached',()=>{
 for(const item of FAQ)assert.equal(findFAQ(item.question),item);
 assert.equal(findFAQ("  COME SI CALCOLA IL MARGINE? "),FAQ[1]);assert.equal(findFAQ("Come si calcola il margine? Mio saldo 250 euro"),undefined);
});
