const names={free:'Free',free_trial:'Pro 试用',pro:'Pro',pro_plus:'Pro+',ultra:'Ultra',premium:'Premium',plus:'Plus',super:'Super',unified_ultra:'Ultra',team:'Team',business:'Business',enterprise:'Enterprise'};

// Plans whose included usage is counted per week. The reply itself only carries
// the calendar month, so its cycle end is not the reset time of these plans.
// Premium was confirmed in Grok Build's own usage panel; add others once seen.
const weekly=new Set(['premium']);
export const isWeeklyPlan=plan=>weekly.has(plan);

// A plan name is only a label. Unknown future names are shown as received.
export function identifyPlan(value) {
  const plan=typeof value==='string' && value.trim().length<=80 && !/[\x00-\x1f\x7f]/.test(value)?value.trim().toLowerCase()||null:null;
  const known=plan!==null && Object.hasOwn(names,plan);
  return {plan,planLabel:plan?(known?names[plan]:plan):'未知套餐',planKnown:known};
}
