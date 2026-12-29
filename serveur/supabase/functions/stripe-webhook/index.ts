// Stripe prévient ici quand un paiement réussit, échoue ou est remboursé. C'est la seule preuve de paiement.
import Stripe from 'npm:stripe@23.4.0'
import { createClient } from 'npm:@supabase/supabase-js@2'

const stripe = new Stripe(Deno.env.get('STRIPE_SECRET_KEY')!), crypto_ = Stripe.createSubtleCryptoProvider()
const cle = Deno.env.get('SUPABASE_SECRET_KEYS') ? JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS')!).default : Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
const db = createClient(Deno.env.get('SUPABASE_URL')!, cle, { auth: { persistSession: false } })
const id = (x: string | { id: string } | null | undefined) => typeof x === 'string' ? x : x?.id
const fait = async <T extends { error: unknown }>(p: PromiseLike<T>) => { const r = await p; if (r.error) throw r.error; return r }

Deno.serve(async (req: Request) => {
  let ev: Stripe.Event
  try { ev = await stripe.webhooks.constructEventAsync(await req.text(), req.headers.get('stripe-signature')!, Deno.env.get('STRIPE_WEBHOOK_SECRET')!, undefined, crypto_) } catch { return new Response('Signature refusée', { status: 400 }) }
  const { data: vu } = await db.from('evenements_stripe').select('id').eq('id', ev.id).maybeSingle()
  if (vu) return new Response('déjà reçu')
  try { await traite(ev); await fait(db.from('evenements_stripe').upsert({ id: ev.id })) } catch (e) { console.error(e); return new Response('erreur', { status: 500 }) } // Stripe renverra l'événement
  return new Response('ok')
})

async function traite(ev: Stripe.Event) {
  switch (ev.type) {
    case 'checkout.session.completed': case 'checkout.session.async_payment_succeeded': {
      const s = ev.data.object
      if (s.mode === 'subscription') return poseAbo(await stripe.subscriptions.retrieve(id(s.subscription)!))
      if (s.payment_status !== 'paid' || !s.metadata?.lot) return
      await fait(db.from('paiements').upsert({ id: id(s.payment_intent)!, client: s.metadata.client, nom: s.customer_details?.name || 'Client', montant: s.amount_total!, objet: 'Supplément de commande', type: 'supplement', etat: 'paye', moyen: 'cb', lot: s.metadata.lot }))
      await fait(db.rpc('valider_lot', { p_lot: s.metadata.lot })); return
    }
    case 'customer.subscription.updated': case 'customer.subscription.deleted': return poseAbo(ev.data.object)
    case 'invoice.paid': case 'invoice.payment_failed': {
      const f = ev.data.object; if (!f.id || !f.parent?.subscription_details) return
      const { data: a } = await db.from('abonnements').select('client,nom,plan,taille').eq('stripe_client', id(f.customer)!).maybeSingle()
      const client = a?.client || f.parent.subscription_details.metadata?.client; if (!client) throw new Error('Client inconnu')
      const p = (await stripe.invoicePayments.list({ invoice: f.id, limit: 1 })).data[0]?.payment, ok = ev.type === 'invoice.paid'
      if (ok && !f.amount_paid) return
      await fait(db.from('paiements').upsert({ id: id(p?.payment_intent) || f.id, client, nom: a?.nom || f.customer_name || 'Client', montant: ok ? f.amount_paid : f.amount_due, objet: `Formule ${a?.plan ?? f.parent.subscription_details.metadata?.plan} repas, taille ${a?.taille ?? f.parent.subscription_details.metadata?.taille}`, type: 'abonnement', etat: ok ? 'paye' : 'echoue', moyen: 'cb', facture: f.hosted_invoice_url }))
      return
    }
    case 'charge.refunded': {
      const c = ev.data.object, pi = id(c.payment_intent); if (!pi) return
      const { data: p } = await db.from('paiements').select('*').eq('id', pi).maybeSingle(); if (!p) return
      const plus = c.amount_refunded - p.rendu; if (plus <= 0) return
      await fait(db.from('paiements').upsert({ id: `${pi}_r${c.amount_refunded}`, client: p.client, nom: p.nom, montant: -plus, objet: 'Remboursement : ' + p.objet, type: 'remboursement', etat: 'paye', moyen: p.moyen }))
      await fait(db.from('paiements').update({ rendu: c.amount_refunded, etat: c.refunded ? 'rembourse' : 'paye' }).eq('id', pi)); return
    }
  }
}
async function poseAbo(s: Stripe.Subscription) {
  const client = s.metadata.client; if (!client) return
  const { data: p } = await db.from('profils').select('nom,donnees').eq('id', client).maybeSingle(), d = p?.donnees?.sub || {}
  const etat = s.status === 'canceled' || s.cancel_at_period_end || s.cancel_at ? 'resilie' : s.pause_collection ? 'pause' : s.status === 'active' || s.status === 'trialing' ? 'actif' : s.status === 'past_due' || s.status === 'unpaid' ? 'impaye' : 'attente'
  await fait(db.from('abonnements').upsert({ client, nom: p?.nom || d.pre || 'Client', lieu: d.addr || '', depot: d.spot || 'Accueil', allergies: d.avoid || [], plan: Number(s.metadata.plan), taille: s.metadata.taille, montant: s.items.data[0].price.unit_amount!, etat, renouvelle: s.items.data[0].current_period_end * 1000, cree: s.created * 1000, stripe_client: id(s.customer), stripe_abonnement: s.id }))
}
