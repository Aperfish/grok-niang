const names={free:'Free',free_trial:'Pro 试用',pro:'Pro',pro_plus:'Pro+',ultra:'Ultra',premium:'Premium',plus:'Plus',super:'Super',unified_ultra:'Ultra',team:'Team',business:'Business',enterprise:'Enterprise'};

// Plans shared with grok.com. cursor.com's summary always reports 0 used for
// them (checked with Premium), so their weekly usage is read from grok.com.
// Keep this list in step with $unifiedPlans in runtime/grok-browser.ps1.
export const unifiedPlans=['premium','plus','super','unified_ultra'];
export const isUnifiedPlan=plan=>unifiedPlans.includes(plan);

// A plan name is only a label. Unknown future names are shown as received.
export function identifyPlan(value) {
  const plan=typeof value==='string' && value.trim().length<=80 && !/[\x00-\x1f\x7f]/.test(value)?value.trim().toLowerCase()||null:null;
  const known=plan!==null && Object.hasOwn(names,plan);
  return {plan,planLabel:plan?(known?names[plan]:plan):'未知套餐',planKnown:known};
}
