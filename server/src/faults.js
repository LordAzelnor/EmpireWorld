// Injection de pannes pour les tests de reprise (désactivée en production). EMPIRE_FAULT="point:Type[,point:Type]"
//   crash_after_commit:BuyListing  -> le processus s'arrête APRÈS la validation SQL, avant diffusion et réponse
//   drop_response:BuyListing       -> la réponse HTTP est coupée après la validation SQL (le réseau « tombe »)
export class Faults {
  constructor(spec) {
    this.rules = (spec || '').split(',').map((s) => s.trim()).filter(Boolean).map((s) => { const [point, type] = s.split(':'); return { point, type: type || '*', used: false }; });
  }
  fire(point, type) {
    const r = this.rules.find((x) => x.point === point && (x.type === '*' || x.type === type) && !x.used);
    if (!r) return false;
    r.used = true;   // une seule fois par processus
    return true;
  }
}
