// Textes légaux publics. BROUILLONS à faire relire par un juriste avant publication.
// L'identité de l'éditeur, l'hébergeur, le médiateur et les durées viennent de l'administration
// (rubrique « Textes légaux ») : rien de personnel n'est écrit dans ce dépôt.
import { privacyNotice } from './privacy.js';
import { GRACE_DAYS } from './retention.js';

export const TERMS_VERSION = '2026-12-31';
export const PLAY_AGE = 16;
export const BUY_AGE = 18;
export const WITHDRAWAL_DAYS = 14;
export const DOCUMENTS = { cgu: 'Conditions générales d’utilisation', cgv: 'Conditions générales de vente', mentions: 'Mentions légales', confidentialite: 'Politique de confidentialité' };

/** Champs saisis dans l'administration : libellé et caractère indispensable à la vente. */
export const LEGAL_FIELDS = {
  publisher: ['Nom ou raison sociale', true], status: ['Statut juridique', true], address: ['Adresse', true], siret: ['SIRET', true],
  phone: ['Téléphone', true], email: ['E-mail de contact', true], director: ['Directeur de la publication', true],
  vat: ['Régime de TVA', true], host: ['Hébergeur (nom, adresse, téléphone)', true], mediator: ['Médiateur de la consommation (nom, adresse, site)', true],
  processors: ['Autres prestataires (nom, rôle, pays)', true], transfers: ['Transferts hors Union européenne', true],
  keep_requests: ['Conservation : demandes et consentements', true],
};
export const missingLegal = (v = {}) => Object.entries(LEGAL_FIELDS).filter(([k, [, needed]]) => needed && !v[k]?.trim()).map(([, [label]]) => label);

export const legalOf = (world) => world.content?.get('legal|world')?.value ?? {};
export const published = (world) => legalOf(world).published === true;
/** Version acceptée par les joueurs. Le brouillon et le texte publié sont deux versions distinctes. */
export const termsVersion = (world) => published(world) ? TERMS_VERSION : `${TERMS_VERSION}-brouillon`;
export const legalUrl = (config, id) => new URL(`/v1/legal/${id}`, config.publicOrigin).href;

export const euros = (cents) => (cents / 100).toLocaleString('fr-FR', { style: 'currency', currency: 'EUR' });
const list = (items) => items.join(' ; ');

/** Chances de chaque rang d'un tirage, en %, calculées sur les poids du jeu. */
export function odds(catalog, allowed) {
  const pool = (catalog.employees?.rarities ?? []).filter((r) => allowed.includes(r.id));
  const total = pool.reduce((n, r) => n + r.weight, 0);
  return pool.map((r) => [r.id, (r.weight * 100) / total]);
}
const percent = (n) => `${n.toLocaleString('fr-FR', { maximumFractionDigits: 2 })} %`;

export function describeReward(r) {
  const n = Number(r.qty ?? 1).toLocaleString('fr-FR');
  return ({ tokens: `${n} Jetons d’Empire`, ducats: `${n} ducats`, recruit: `${n} employé${r.qty > 1 ? 's' : ''} au hasard, rang ${r.allowed?.join(', ')}`,
    employee: `${r.name}, ${r.label ?? 'employé'} (employé nommé)` })[r.type] ?? r.type;
}
export const describeOffer = (offer) => offer.rewards.map(describeReward).join(' + ');

export function legalSections(id, { world, config, offers = [], draws = [], countries = [] }) {
  const v = { ...legalOf(world) };
  v.publisher ||= config.publisher; v.email ||= config.privacyContact;
  const val = (key) => v[key]?.trim() || `[À compléter par l’éditeur : ${LEGAL_FIELDS[key][0].toLowerCase()}]`;
  const link = (doc) => legalUrl(config, doc);
  const places = new Intl.DisplayNames(['fr'], { type: 'region' });
  const sold = countries.map((c) => places.of(c)).join(', ');
  if (id === 'mentions') return [
    ['Éditeur', `${val('publisher')} · ${val('status')} · SIRET ${val('siret')}\n${val('address')}\nTéléphone : ${val('phone')}\nE-mail : ${val('email')}`],
    ['TVA', val('vat')],
    ['Directeur de la publication', val('director')],
    ['Hébergeur', val('host')],
    ['Médiateur de la consommation', val('mediator')],
    ['Signaler un contenu', `Dans le jeu, « Signaler » à côté d’un message ou d’un joueur. Hors du jeu, par e-mail à ${val('email')}.`],
  ];
  if (id === 'confidentialite') return privacyNotice(config, v);
  if (id === 'cgu') return [
    ['Objet', `Ces conditions encadrent l’accès à Empire World, un jeu de gestion en ligne, sur le web et sur Android. L’éditeur est ${val('publisher')} (voir les mentions légales : ${link('mentions')}).`],
    ['Âge', `Le jeu est réservé aux personnes de ${PLAY_AGE} ans et plus. Les achats en euros sont réservés aux personnes de ${BUY_AGE} ans et plus.`],
    ['Compte', 'Un compte demande une adresse e-mail que tu contrôles, un pseudo, un nom de compagnie et un mot de passe. Tu gardes ton mot de passe secret. Le compte est personnel : il ne se prête pas, ne se cède pas et ne se vend pas.'],
    ['Contenus et comportements interdits', 'Sont interdits, dans le tchat, les messages privés, les pseudos et les noms de compagnie :\n' + [
      '• les insultes, le harcèlement et les menaces ;',
      '• la haine ou la discrimination, notamment liées à l’origine, la religion, le sexe, l’orientation sexuelle, l’identité de genre ou le handicap ;',
      '• les contenus sexuels, et tout contenu qui sexualise ou met en danger un mineur ;',
      '• l’apologie du terrorisme ou de crimes, l’incitation à la violence, au suicide ou à l’automutilation ;',
      '• la diffusion de données personnelles d’une autre personne ;',
      '• l’usurpation d’identité, l’escroquerie, le spam et la publicité ;',
      '• tout autre contenu contraire à la loi.',
    ].join('\n') + '\nSont aussi interdits la triche, l’automatisation, l’exploitation volontaire d’un défaut du jeu et toute atteinte au service.'],
    ['Signalement et modération', 'Tu peux signaler un message ou un joueur depuis le jeu. Les signalements sont examinés par une personne. Selon la gravité, l’éditeur peut retirer un contenu, adresser un avertissement, restreindre l’accès au tchat, suspendre le compte pour une durée donnée ou le bannir. La décision, son motif et la façon de la contester sont indiqués au joueur concerné.'],
    ['Biens virtuels', 'Les Jetons d’Empire, ducats, employés, parcelles et autres biens du jeu sont un droit d’usage personnel, limité au jeu. Ils ne sont pas une monnaie, ne s’échangent pas contre de l’argent et ne se remboursent pas en euros, sauf droit de rétractation ou garantie légale. Il est interdit de vendre, d’acheter ou d’échanger contre de l’argent réel un compte, des jetons, des ducats, un employé ou tout autre bien du jeu.'],
    ['Achats', `Les achats sont facultatifs et régis par les conditions générales de vente : ${link('cgv')}.`],
    ['Disponibilité et évolution', 'L’éditeur peut interrompre le service pour maintenance, corriger ou équilibrer le jeu. Une modification importante de ce que tu as acheté t’est annoncée à l’avance, avec les droits prévus par le Code de la consommation.'],
    ['Fin du compte', 'Tu peux demander la suppression de ton compte depuis Paramètres › Compte, ou depuis la page publique ' + new URL('/v1/account/ui/?action=supprimer', config.publicOrigin).href + `. Elle a lieu ${GRACE_DAYS} jours plus tard, et tu peux l’annuler jusque-là. Tes annonces, enchères et contrats sont alors annulés, tes parcelles libérées ; tes employés, tes ducats et les Jetons d’Empire restants sont perdus, sauf droit à remboursement. Demande donc d’abord tes remboursements. Tes messages restent sous le nom « Joueur supprimé » jusqu’à la fin de leur durée de conservation.`],
    ['Propriété intellectuelle', 'Le jeu, ses textes et ses images sont protégés. Les ressources sous licence libre sont citées dans Paramètres › Général › Crédits et licences. Tu gardes tes droits sur tes messages et tu autorises leur affichage dans le jeu.'],
    ['Données personnelles', `Voir la politique de confidentialité : ${link('confidentialite')}.`],
    ['Modification de ces conditions', 'Une nouvelle version doit être acceptée à la connexion suivante. La version acceptée et sa date sont conservées. En cas de refus, tu peux demander la suppression du compte.'],
    ['Droit applicable et litiges', `Le droit français s’applique, sans priver le consommateur des règles protectrices de son pays de résidence. Écris d’abord à ${val('email')}. À défaut d’accord, tu peux saisir le médiateur : ${val('mediator')}.`],
  ];
  return [
    ['Vendeur', `${val('publisher')} · ${val('status')} · SIRET ${val('siret')}\n${val('address')} · ${val('phone')} · ${val('email')}\n${val('vat')}\nSur Android, l’achat passe par Google Play, dont les conditions de paiement s’ajoutent à celles-ci.`],
    ['Qui peut acheter', `Il faut avoir ${BUY_AGE} ans et résider dans un pays où la vente est ouverte${sold ? ` : ${sold}` : ''}. Les achats sont désactivés par défaut : tu les actives dans la boutique après avoir confirmé ton âge. Tu peux y fixer une limite de dépense mensuelle : la baisser prend effet tout de suite, l’augmenter ou la retirer au début du mois suivant.`],
    ['Offres et prix', (offers.length ? offers.map((o) => `• ${o.name} : ${euros(o.price)} TTC. Contenu : ${describeOffer(o)}.${o.once ? ' Un seul achat par compte.' : ''}`).join('\n') : 'Aucune offre en euros n’est ouverte à la vente.') + '\nLe prix payé est celui affiché au moment de la commande. Sous chaque prix en jetons, le jeu indique un équivalent en euros calculé sur le plus petit lot de jetons.'],
    ['Tirages au hasard', 'Certaines offres payées en jetons donnent un employé tiré au hasard. Les chances sont affichées avant chaque tirage, à côté du bouton.' + (draws.length ? '\n' + draws.map((d) => `• ${d.name} : ${list(d.odds.map(([rank, n]) => `rang ${rank} ${percent(n)}`))}.`).join('\n') : '')],
    ['Commande et paiement', 'Avant de payer, le jeu affiche le prix en euros, le contenu exact et un bouton qui dit clairement que la commande oblige à payer. Sur le web, le paiement par carte est traité par Stripe. L’éditeur ne reçoit jamais le numéro de la carte.'],
    ['Livraison', 'Le contenu est livré sur le compte dès que le paiement est vérifié, en général en quelques secondes. Si ton équipe est complète, un employé acheté reste en attente et t’est remis dès qu’un poste se libère. Tu coches une case séparée pour demander cette livraison immédiate.'],
    ['Confirmation', 'Un e-mail récapitule la commande, son prix, son contenu, ta demande de livraison immédiate et ces conditions.'],
    ['Droit de rétractation', `Tu as ${WITHDRAWAL_DAYS} jours après l’achat pour changer d’avis, sans motif. Les jetons achetés et non utilisés sont repris et remboursés, au prorata du prix payé. Les jetons les plus anciens sont dépensés en premier. Les jetons déjà utilisés, à ta demande, ne sont pas remboursés.\nPour te rétracter en ligne : Boutique › Mes achats › Me rétracter, ou ${new URL('/v1/account/ui/?action=achats', config.publicOrigin).href}. Tu peux aussi écrire à ${val('email')} : « Je vous notifie ma rétractation de l’achat n° …, du …, compte …, nom, adresse, date ». Un e-mail accuse réception. Le remboursement est fait par le même moyen de paiement, au plus tard 14 jours après ta demande.`],
    ['Remboursement ou litige', 'Si un achat est remboursé ou contesté auprès de la banque ou de Google Play, les jetons restants de cet achat sont retirés du compte. Le reste de la partie n’est pas touché.'],
    ['Garanties légales', 'Tu bénéficies de la garantie légale de conformité des contenus et services numériques (articles L. 224-25-12 et suivants du Code de la consommation) et de la garantie contre les vices cachés (articles 1641 et suivants du Code civil). En cas de défaut, tu peux demander la mise en conformité sans frais, puis une réduction du prix ou la fin du contrat avec remboursement.'],
    ['Réclamations et médiation', `Écris à ${val('email')}. Si la réponse ne te convient pas, tu peux saisir gratuitement le médiateur de la consommation : ${val('mediator')}.`],
    ['Droit applicable', 'Le droit français s’applique, sans priver le consommateur des règles protectrices de son pays de résidence.'],
  ];
}

const escape = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);
const paragraphs = (text) => text.split('\n').map((line) => `<p>${escape(line).replace(/https?:\/\/[^\s<)]+[^\s<).,;:]/g, (u) => `<a href="${u}">${u}</a>`)}</p>`).join('');

export function legalText(id, sections, version) {
  return [`${DOCUMENTS[id]} · version ${version}`, ...sections.map(([title, text]) => `${title.toUpperCase()}\n${text}`)].join('\n\n');
}
export function legalPage(id, sections, version, draft) {
  const nav = Object.entries(DOCUMENTS).map(([k, t]) => k === id ? `<strong>${t}</strong>` : `<a href="/v1/legal/${k}">${t}</a>`).join(' · ');
  return `<!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>${DOCUMENTS[id]} · Empire World</title><link rel="stylesheet" href="/v1/account/ui/account.css"></head><body><main>
<header><span>EMPIRE WORLD</span><h1>${DOCUMENTS[id]}</h1></header><nav><p>${nav}</p></nav>
${draft ? '<p class="error">Brouillon en attente de relecture juridique. Ce texte n’est pas encore en vigueur.</p>' : ''}<p><small>Version ${version}</small></p>
${sections.map(([title, text]) => `<section><h2>${escape(title)}</h2>${paragraphs(text)}</section>`).join('')}</main></body></html>`;
}
