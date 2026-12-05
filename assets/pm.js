/* Preventief onderhoud: werkorders aanmaken vanuit een onderhoudsplan.
 *
 * Een onderhoudsplan is een sjabloon (wat + interval/drempel). De machine-specifieke
 * stand (next_due, meter_trigger_stand, actief) staat per koppeling in
 * asset_maintenance_plans. Verwacht een globale `sb` (Supabase client).
 */

// Volgend WO-nummer: MAX over alle bestaande nummers van dit jaar (niet op created_at sorteren)
async function pmVolgendWoNummer() {
  const jaar = new Date().getFullYear();
  const { data, error } = await sb.from('werkorders').select('wo_number').like('wo_number', `WO-${jaar}-%`);
  if (error) throw error;
  const max = (data || []).reduce((m, r) => {
    const n = parseInt((r.wo_number || '').split('-')[2], 10);
    return Number.isFinite(n) && n > m ? n : m;
  }, 0);
  return `WO-${jaar}-${String(max + 1).padStart(4, '0')}`;
}

// Maakt één Preventief-WO voor plan + koppeling (asset), inclusief kopie van de taken.
async function pmMaakWerkorder(plan, link, { dueDate = null, notes = '' } = {}) {
  const woNum = await pmVolgendWoNummer();
  const { data: asset } = await sb.from('assets').select('name').eq('asset_id', link.asset_id).maybeSingle();

  const { data: wo, error } = await sb.from('werkorders').insert({
    wo_number:   woNum,
    description: `${plan.name} — ${asset?.name || link.asset_id}`,
    asset_id:    link.asset_id,
    wo_type:     'Preventief',
    priority:    'Normaal',
    due_date:    dueDate,
    notes:       notes || `Automatisch gegenereerd vanuit onderhoudsplan: ${plan.name}`,
    status:      'Open',
    plan_id:     plan.id,
  }).select().single();
  if (error) throw error;

  const { data: taken } = await sb.from('maintenance_tasks')
    .select('order_nr, description, meter_naam').eq('plan_id', plan.id).order('order_nr');
  if (taken?.length) {
    const { error: takErr } = await sb.from('werkorder_taken').insert(taken.map((t, i) => ({
      wo_id: wo.id,
      order_nr: t.order_nr ?? i + 1,
      omschrijving: t.description,
      meter_naam: t.meter_naam || null,
      voltooid: false,
    })));
    if (takErr) console.error('Taken kopiëren mislukt:', takErr);
  }

  const { data: koppelingen } = await sb.from('plan_werkinstructies')
    .select('instructie_id').eq('plan_id', plan.id).eq('actief', true).order('created_at');
  try {
    await pmKopieerWerkinstructies(wo.id, link.asset_id, (koppelingen || []).map(k => k.instructie_id));
  } catch (e) { console.error('Werkinstructies kopiëren mislukt:', e); }
  return wo;
}

// Kopieert de items van één of meer werkinstructies als snapshot naar de WO-checklist,
// met instructie_id en versie per item (traceerbaar welke versie gebruikt is).
// startVolgorde: hoogste bestaande volgorde op de WO, zodat later toegevoegde items onderaan komen.
async function pmKopieerWerkinstructies(woId, assetId, instructieIds, { startVolgorde = 0 } = {}) {
  if (!instructieIds?.length) return;
  const [{ data: instructies, error: wiErr }, { data: items, error: itErr }] = await Promise.all([
    sb.from('werkinstructies').select('id, versie, actief').in('id', instructieIds),
    sb.from('werkinstructie_items').select('*').in('instructie_id', instructieIds).order('volgorde'),
  ]);
  if (wiErr) throw wiErr;
  if (itErr) throw itErr;
  const versieVan = Object.fromEntries((instructies || []).map(w => [w.id, w.versie || 1]));
  const actiefIds = instructieIds.filter(id => (instructies || []).some(w => w.id === id && w.actief !== false));
  if (!actiefIds.length || !items?.length) return;

  // meter_naam → meter_id op dit asset
  const meterNamen = [...new Set(items.filter(i => i.meter_naam).map(i => i.meter_naam))];
  const meterNaamMap = {};
  if (meterNamen.length && assetId) {
    const { data: meters } = await sb.from('meters').select('id, naam').eq('asset_id', assetId).in('naam', meterNamen);
    (meters || []).forEach(m => { meterNaamMap[m.naam] = m.id; });
  }

  // Volgorde: per instructie (in de gekozen volgorde), daarbinnen op item-volgorde
  let volgorde = startVolgorde;
  const rijen = [];
  for (const wiId of actiefIds) {
    for (const item of items.filter(i => i.instructie_id === wiId)) {
      rijen.push({
        wo_id: woId,
        label: item.label,
        type: item.type,
        verplicht: item.verplicht,
        volgorde: ++volgorde,
        eenheid: item.eenheid,
        min_waarde: item.min_waarde,
        max_waarde: item.max_waarde,
        opties: item.opties,
        meter_id: item.meter_naam ? (meterNaamMap[item.meter_naam] || null) : (item.meter_id || null),
        instructie_id: wiId,
        instructie_versie: versieVan[wiId],
      });
    }
  }
  if (!rijen.length) return;
  const { error } = await sb.from('werkorder_checklist_items').insert(rijen);
  if (error) throw error;
}

// Kalender: WO aanmaken voor een koppeling en next_due één interval opschuiven.
async function pmGenereerVoorKoppeling(plan, link) {
  const wo = await pmMaakWerkorder(plan, link, { dueDate: link.next_due || null });
  const basis = link.next_due ? new Date(link.next_due) : new Date();
  basis.setDate(basis.getDate() + (plan.interval_days || 90));
  await sb.from('asset_maintenance_plans')
    .update({ next_due: basis.toISOString().split('T')[0] })
    .eq('id', link.id);
  return wo;
}

// Meter: na een nieuwe meterstand alle actieve koppelingen van dit asset met een plan op deze meter controleren.
// Geeft de aangemaakte werkorders terug.
async function pmCheckMeterTriggers(assetId, meterNaam, nieuweStand) {
  const { data: links, error } = await sb.from('asset_maintenance_plans')
    .select('id, asset_id, meter_trigger_stand, maintenance_plans!inner(id, name, meter_naam, meter_drempel, is_active)')
    .eq('asset_id', assetId)
    .eq('actief', true)
    .eq('maintenance_plans.meter_naam', meterNaam);
  if (error) throw error;

  const aangemaakt = [];
  for (const link of links || []) {
    const plan = link.maintenance_plans;
    if (plan.is_active === false || !plan.meter_drempel) continue;
    let stand = link.meter_trigger_stand ?? 0;
    const drempel = plan.meter_drempel;
    if (nieuweStand < stand + drempel) continue;
    const eersteStand = stand + drempel;
    while (nieuweStand >= stand + drempel) stand += drempel;
    const wo = await pmMaakWerkorder(plan, link, {
      notes: `Automatisch gegenereerd: meter "${plan.meter_naam}" bereikte ${eersteStand}.`,
    });
    await sb.from('asset_maintenance_plans').update({ meter_trigger_stand: stand }).eq('id', link.id);
    aangemaakt.push(wo);
  }
  return aangemaakt;
}
