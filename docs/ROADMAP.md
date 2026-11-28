# EMPIRE WORLD — ROADMAP

> Version 0.1. Les durées sont des **ordres de grandeur pour un petit effectif** (1 à 2 personnes) et servent à comparer les phases entre elles, pas à promettre des dates. Elles seront recalées après la Phase 0 et la Phase 1.
> Tailles : **S** ≈ 1-2 semaines, **M** ≈ 3-6 semaines, **L** ≈ 2-3 mois.

---

## 1. Principes de planification

1. **Tranches verticales jouables** : chaque phase livre quelque chose de jouable de bout en bout, plutôt que des systèmes complets mais invisibles.
2. **Le protocole de commandes avant le réseau** : on développe en local derrière `GameAuthority` pour que le passage au serveur soit mécanique.
3. **Équilibrer tôt** : le simulateur d'économie arrive en phase 2, avant d'ajouter du contenu.
4. **Risque d'abord** : on attaque tôt ce qui peut invalider le projet (économie entre joueurs, performance mobile, serveur).
5. **Pas de fonctionnalité isolée** : chaque tâche doit satisfaire la matrice d'interactions du GDD (§8).
6. **Projet vierge** : aucune contrainte d'héritage ; la discipline d'architecture (séparation `core/` / présentation) est tenue dès le premier fichier.

---

## 2. Vue d'ensemble

| Phase | Nom | Taille | Livrable | Critère de sortie |
|-------|-----|--------|----------|-------------------|
| 0 | Fondations du projet | S | Projet Godot créé de zéro, structure de dossiers, services de base, outils de données | Le projet démarre en paysage, charge des définitions validées, tests headless OK |
| 1 | Tranche verticale solo | L | Une chaîne complète jouable en local : parcelle → blé → farine → pain → vente | 30 min de jeu cohérentes sur mobile, boucle hors connexion fonctionnelle |
| 2 | Économie vivante | M | Marchés régionaux, prix dynamiques, teneur PNJ, stocks, simulateur d'équilibrage | Prix stables sur un mois de jeu simulé, marges dans les fourchettes cibles |
| 3 | Employés | M | Employés individuels, marché de candidats, productivité par affinité | Un joueur gère 10 employés sans surcharge d'interface ; formules expliquées en UI |
| 4 | Carte et parcelles | M | Monde généré, 6 régions, raretés, achat/vente, transport inter-régional simple | Carte fluide sur mobile moyen ; arbitrage régional observable |
| 5 | Progression et onboarding | M | Niveaux 1-15, déblocages, objectifs, tutoriel | Un nouveau testeur atteint le niveau 5 sans aide |
| 6 | Serveur alpha | L | Serveur headless, `RemoteAuthority`, comptes, persistance, deltas | 20 joueurs simultanés (simulés + réels) ; reprise après redémarrage |
| 7 | Multijoueur économique | L | Carnets d'ordres entre joueurs, contrats, enchères foncières, marché des employés entre joueurs | Les échanges entre joueurs dominent le volume ; anti-abus testé |
| 8 | Finance | M | Banque, crédits, notation, parts, bourse simplifiée | Pas d'exploit de crédit identifié en simulation ; bourse stable |
| 9 | Bêta fermée | L | Contenu niveaux 1-30, équilibrage, observabilité, notifications push | Rétention J1/J7 mesurée, économie stable sur 4 semaines réelles |
| 10 | Lancement et exploitation | L | Export stores, support, monétisation éthique (D-14), mises à jour de contenu | Critères de stabilité et d'équilibre validés |

---

## 3. Détail des phases

### Phase 0 — Fondations du projet (S)
**Objectif** : poser un terrain propre.
- Créer le projet Godot et le dépôt Git ; réglages de `TECHNICAL_ARCHITECTURE.md` §1.2.
- Créer l'arborescence de `TECHNICAL_ARCHITECTURE.md` §3 ; autoloads `EventBus`, `DataRegistry`, `Authority`, `GameClock`, `Store`.
- Types de base : monnaie (centimes), quantités (milli-unités), RNG déterministe, horloge de jeu.
- Chargeur de définitions JSON + validateur (`tools/validate_data`).
- Configuration : paysage, `canvas_items`, Compatibility, localisation.
- **Direction artistique simple** (D-31) : guide de style d'une page (menus type Clash of Clans, carte type Grepolis, il suffit que ça ressemble), `Theme` Godot, quelques composants de base (gros bouton, panneau, fenêtre modale, barre de ressources), icônes simples.
- Tests headless et intégration continue minimale.
**Risques** : sur-ingénierie des fondations → s'arrêter dès que la phase 1 peut démarrer.

### Phase 1 — Tranche verticale solo (L)
**Objectif** : prouver que la boucle est agréable sur mobile.
- Entités : joueur, société (liquidités), entreprise (une seule, type au choix), parcelle (une seule, du type de l'entreprise), bâtiments (ferme, moulin, boulangerie, magasin), inventaires.
- Recettes et règlement différé ; cycle de production visible ; stocks.
- Vente à un marché PNJ (prix fixe) ; capital et trésorerie.
- Commandes/événements derrière `LocalAuthority` ; sauvegarde JSON versionnée.
- Progression hors connexion (rattrapage au lancement) + rapport d'absence.
- UI : tableau de bord, vue entreprise, vue bâtiment, notifications ; gabarit trois zones.
- Jalons de test : session de 3 minutes, session de 30 minutes, reprise après 8 h.
**Sortie** : « c'est plaisant et lisible » sur un vrai téléphone.
**Risques** : trop d'écrans, interface surchargée → priorité à 4 écrans.

### Phase 2 — Économie vivante (M)
**Objectif** : donner une vraie dynamique de prix.
- Marchés régionaux (carnets simplifiés en local) ; teneur PNJ ; indice de prix ; demande finale.
- Transport minimal intra-région ; stockage et péremption ; taxes et frais (puits).
- **Simulateur d'économie headless** (bots) ; indicateurs : marge par famille, inflation, liquidité.
- Premier passage d'équilibrage sur les 8-10 produits de la chaîne agri-alimentaire.
**Sortie** : simulation d'un mois de jeu sans dérive explosive, marges dans les cibles.
**Risques** : modèle de prix instable → garde-fous (bornes, rappel vers la base) à ajuster.

### Phase 3 — Employés (M)
**Objectif** : introduire les individus et le marché du travail local.
- Fiche employé, génération procédurale, raretés, compétences, expérience.
- Slots de travail, formule de productivité (compétence de la famille, affinité, bonus ; pas de bonheur).
- Employés possédés par le joueur : pool de candidats PNJ (achat à un prix), affectation aux bâtiments, entretien quotidien, rareté, bonus et affinité avec le type d'entreprise.
- Cadres (un niveau) ; équipes et règles automatiques (anti-micromanagement).
- UI : liste virtualisée, fiche, comparaison, décomposition des effets.
**Sortie** : gérer 10 employés en < 2 minutes par session.
**Risques** : charge d'interface mobile ; équilibre rareté/rendement.

### Phase 4 — Carte et parcelles (M)
**Objectif** : donner une géographie à l'économie.
- Générateur de monde (`tools/`), validation manuelle, export des données statiques pré-triangulées.
- 6 régions, ≈ 4 200 parcelles (≥ 40 par joueur, D-35), raretés, gisements, fertilité, attractivité.
- **Carte du monde façon Grepolis** : zoom par paliers, parcelles cliquables visibles à partir d'un certain zoom, **écran de la parcelle** (infos, acquisition selon le niveau, enchère) ; couches d'information.
- Achat primaire (la parcelle est rattachée à une entreprise de type compatible), niveau requis par rareté et plafonds (D-29, D-30), liste **Marché foncier** (complémentaire de la carte), enchères simulées avec des enchérisseurs PNJ pour valider l'écran de la parcelle ; taxe foncière ; transport inter-régional (route).
- Prix du foncier selon formule ; valeur estimée.
**Sortie** : fluidité sur mobile moyen, écarts de prix régionaux exploitables.
**Risques** : performance de la carte ; génération injuste → simulations et revue.

### Phase 5 — Progression et onboarding (M)
**Objectif** : rendre le jeu apprenable et motivant.
- Niveaux 1-15, points d'empire, maîtrise par famille, déblocages (`UnlockDef`).
- Plafonds par niveau ; zone protégée débutants.
- Tutoriel en 5 missions ; objectifs et missions quotidiennes.
- Révélation progressive de l'interface.
**Sortie** : testeurs externes (5 personnes) atteignent le niveau 5 sans explication orale.
**Risques** : courbe trop lente ou trop rapide → mesures de session, ajustement des paramètres.

### Phase 6 — Serveur alpha (L)
**Objectif** : passer de solo à persistant.
- Serveur headless exécutant `core/` ; boucle de ticks ; règlement différé côté serveur.
- `RemoteAuthority`, protocole de commandes/événements versionné, reconnexion, file d'attente de commandes.
- Authentification, comptes, mondes de jeu, instantanés + journal.
- PostgreSQL (D-10), cache mémoire, reprise après redémarrage.
- Rapports d'absence réels ; notifications push de base.
- Tests de charge simulée (joueurs-bots).
**Sortie** : 20 joueurs simulés + testeurs réels, redémarrage sans perte, latence de tick maîtrisée.
**Risques** : performance du serveur Godot headless → points de décision D-09 (portage de `core/`).

### Phase 7 — Multijoueur économique (L)
**Objectif** : mettre en place le cœur « marché entre joueurs ».
- Carnets d'ordres entre joueurs, ordres permanents, séquestre, appariement serveur.
- Contrats (fourniture, exclusivité), exécution automatique, pénalités, réputation.
- Enchères foncières entre joueurs (parcelles vierges et construites : cession des bâtiments et stocks (les employés restent au vendeur)), séquestre, prolongation anti-sniping, notifications de surenchère, enchères système pour les raretés S et A (`MAP_AND_LAND.md` §7).
- **Marché des employés entre joueurs** : annonces à prix fixe, achat, transfert de propriété, taxes, délai de détention, anti-abus, enchères système S/A.
- Anti-abus : limites de débit, plafonds, détection d'anomalies (D-15).
- Interface : carnet, graphiques, contrats, offres reçues.
**Sortie** : la majorité du volume d'échange passe par les joueurs, pas par le PNJ.
**Risques** : marché vide en début de monde → teneur PNJ adaptatif (D-17), démarrage par région peuplée.

### Phase 8 — Finance (M)
**Objectif** : donner de la profondeur de long terme.
- Banque, crédits, notation, amortissement, défaut/saisie.
- Émission de parts, dividendes, bourse à enchère quotidienne (D-12).
- Indicateurs de masse monétaire et taux directeur.
- Équilibrage : stress tests (crise, bulle foncière).
**Sortie** : pas d'exploit de crédit en simulation ; défauts gérés proprement.

### Phase 9 — Bêta fermée (L)
- Contenu niveaux 1-30, produits supplémentaires (paquets de 5-10), régions 7-12.
- Outils d'administration, tableaux de bord de métriques, journalisation.
- Équilibrage sur données réelles ; correction d'exploits.
- Notifications push, localisation (FR/EN), accessibilité.
- Tests d'export Android/Windows, préparation iOS.
**Sortie** : rétention J1/J7 mesurée, économie stable 4 semaines, charge validée.

### Phase 10 — Lancement et exploitation (L)
- Export stores, conformité (confidentialité, données personnelles, avis d'âge), support.
- Monétisation conforme à D-14 (cosmétique/confort).
- Calendrier de contenu : nouveaux produits, régions, événements.
- Surveillance de l'économie (indicateurs d'alerte), procédures de correction.

---

## 4. Parallélisation possible

| Flux | Phases | Remarque |
|------|--------|----------|
| Contenu/équilibrage (données) | 2 → 9 | Peut avancer en parallèle du code via le simulateur |
| Art/UI | 1 → 5 | Thème et composants réutilisables dès la phase 1 |
| Serveur | Prototype dès la phase 4 | Un prototype de serveur léger en tâche de fond réduit le risque de la phase 6 |
| Outils | Continu | Générateur de monde, simulateur, validateur sont des investissements transversaux |

---

## 5. Jalons de décision (portes de validation)

| Porte | Moment | Question | Si non |
|-------|--------|----------|--------|
| G0 | Fin Phase 0 | Le projet démarre-t-il, charge-t-il les données et passe-t-il les tests headless sur Windows et Android ? | Corriger la chaîne de build avant d'avancer |
| G1 | Fin Phase 1 | La boucle est-elle plaisante sur mobile ? | Revoir la boucle avant d'investir plus |
| G2 | Fin Phase 2 | L'économie est-elle stable en simulation ? | Revoir modèle de prix et puits |
| G3 | Fin Phase 4 | La carte est-elle fluide et le jeu lisible ? | Simplifier carte/vues |
| G4 | Milieu Phase 6 | Le serveur headless tient-il la charge cible ? | Décision D-09 : portage de `core/` |
| G5 | Fin Phase 7 | Le marché entre joueurs fonctionne-t-il ? | Plus de liquidité PNJ, ajuster anti-abus |
| G6 | Fin Phase 9 | Rétention et stabilité suffisantes ? | Itérer avant lancement |

---

## 6. Risques majeurs du projet

| Risque | Probabilité | Impact | Parade |
|--------|-------------|--------|--------|
| Périmètre trop large | Élevée | Élevé | MVP strict (GDD §11), phases verticales, portes de décision |
| Économie instable | Moyenne | Très élevé | Simulateur d'équilibrage dès la phase 2, garde-fous de prix, puits |
| Interface trop complexe sur mobile | Moyenne | Élevé | Tests sur appareil réel tôt, automatisations, révélation progressive |
| Serveur Godot insuffisant | Moyenne | Moyen-élevé | Isolation de `core/`, point de décision G4 |
| Triche / bots | Moyenne | Élevé | Autorité serveur, audit, limites |
| Export iOS | Moyenne | Moyen | Prévoir environnement macOS dès la phase 9 |
| Marché vide au lancement | Élevée | Élevé | Teneur PNJ adaptatif, lancement par régions peuplées |
| Production graphique (style simple « qui ressemble ») | Moyenne | Moyen | Guide de style d'une page, kit UI minimal, icônes simples sous licence |

---

## 7. Définition de « terminé » (par fonctionnalité)

1. Règles documentées (document concerné à jour).
2. Définitions en données, validées.
3. Commandes/événements définis et testés en headless.
4. Interface mobile ET PC fonctionnelle, formules explicables.
5. Interactions avec les autres systèmes testées (matrice GDD §8).
6. Mesures de performance sur appareil de référence.
7. Tests existants au vert (aucune régression).
