# Comptes et vérification de l’adresse

## Mise en service

Depuis `server/`, installer les dépendances avec `npm ci` et appliquer la migration sur l’URL directe de PostgreSQL avec `npm run migrate`. La migration `0007_identite_et_confidentialite` préserve toutes les sociétés existantes. Le délai d’un compte historique commence à sa première connexion ou reprise de session authentifiée après migration.

Configurer `PUBLIC_ORIGIN` avec l’origine HTTPS qui sert la passerelle, `SMTP_URL` avec le relais autorisé et `MAIL_FROM` avec l’expéditeur authentifié. L’identité de l’éditeur se saisit dans l’administration, rubrique Textes légaux. Le courrier du jeu part de `Empire World <contact@empworld.fun>`. Sur le staging, Infomaniak authentifie l’adresse entière sur `mail.infomaniak.com:587` avec STARTTLS obligatoire. Le mot de passe dédié est encodé dans la partie mot de passe de `SMTP_URL`, avec le paramètre `?requireTLS=true`. La configuration de service est conservée hors dépôt, dans un fichier de mode `0600`. Les confirmations contiennent les versions HTML et texte du même lien et une carte du jeu jointe au message. [Paramètres SMTP Infomaniak](https://www.infomaniak.com/fr/support/faq/2427/synchroniser-les-e-mails-sur-tous-vos-equipements) Les secrets restent dans l’environnement du service. Les routes `/v1/account/*`, `/v1/email/*`, `/v1/profiles*` et `/v1/privacy` doivent atteindre la passerelle. Le Web embarque le formulaire dans le jeu. L’application native ouvre le même formulaire dans le navigateur, puis reprend le résultat à son retour.

Les confirmations attendent dans PostgreSQL si le relais est indisponible. La passerelle retente leur remise, avec un délai croissant plafonné à une heure. Pour superviser la file sans afficher de donnée personnelle, utiliser `SELECT count(*), min(send_due) FROM account_emails WHERE send_due IS NOT NULL;`. Un lien dure 24 heures. Renvoi et correction sont limités à une demande par minute et par compte et remplacent le lien précédent. Pour une adresse déjà confirmée, la précédente demeure active jusqu’à la validation de la nouvelle.

Le délai de jeu est calculé par le serveur à la même heure civile sept jours plus tard dans le fuseau IANA du navigateur à l’inscription (fuseau de repli Europe/Paris). L’instant absolu est conservé en base. Chaque appareil l’affiche en heure locale. La passerelle contrôle l’échéance sur les requêtes de jeu et la connexion WSS. Le compte et sa progression restent disponibles après confirmation.

## Confidentialité et demandes

La politique est accessible depuis l’inscription et les paramètres. Le jeu utilise Godot, HTTPS/WSS et PostgreSQL. Sur Web, Godot conserve ses fichiers utilisateur dans IndexedDB. En natif, ils résident dans le stockage privé de l’application. La session mémorise le jeton, le pseudo et le serveur. Les préférences et la sauvegarde solo sont distinctes. Le formulaire utilise des champs HTML locaux, des autorisations temporaires et des requêtes sans cookies. Le profil public ne contient plus d’image importée : le joueur choisit l’un des 100 avatars CC0 fournis (numéro de 1 à 100 stocké sur la compagnie), ce qui supprime tout traitement d’image envoyée. Le code livré ne charge aucun SDK de publicité ou de mesure d’audience, ni pixel de suivi dans les e-mails. La rubrique Confidentialité explique ces usages et présente séparément l’abonnement aux offres. Toute activation future de traceurs facultatifs demande de réévaluer les choix nécessaires avant leur chargement. [Règles CNIL sur les traceurs](https://www.cnil.fr/fr/cookies-et-autres-traceurs/que-dit-la-loi)

Les demandes d’accès, de rectification et de suppression arrivent dans l’administration, rubrique Demandes, réservée au propriétaire. Le joueur reçoit un accusé de réception par e-mail, puis la réponse écrite dans la console. « Télécharger les données du compte » produit le fichier à remettre pour une demande d’accès. La suppression exige le mot de passe et s’exécute seule 7 jours plus tard, sauf annulation ([EW-070.md](EW-070.md), lot 4). [Information des personnes](https://www.cnil.fr/fr/conformite-rgpd-information-des-personnes-et-transparence)

## Conditions, pages publiques et acceptation

| Page | Adresse, sans compte |
| --- | --- |
| Conditions d’utilisation, de vente, mentions légales, confidentialité | `/v1/legal/cgu`, `/cgv`, `/mentions`, `/confidentialite` |
| Suppression de compte, accès, rectification (à déclarer dans la Play Console) | `/v1/account/ui/?action=supprimer` |
| Achats et rétractation en ligne | `/v1/account/ui/?action=achats` |

- Les textes sont dans `server/src/legal.js`. Les durées décidées sont écrites par le code qui les applique (`server/src/retention.js`). L’identité, l’hébergeur et le médiateur viennent de l’administration : rien n’est écrit dans le dépôt, un champ vide s’affiche « À compléter par l’éditeur ».
- Tant que « Publier les textes relus » n’est pas coché, chaque page porte la mention « Brouillon ». Les nouveaux comptes acceptent quand même le brouillon en vigueur.
- À la publication, puis à chaque changement de `TERMS_VERSION`, chaque compte accepte avant de reprendre sa partie. Les anciennes applications ouvrent le même formulaire.
- `terms_acceptances` garde la version, l’âge minimum confirmé (16 ans) et la date.
- Les pages publiques demandent le pseudo ou l’adresse confirmée et le mot de passe. La session créée dure 30 minutes.

## Promotions

La case facultative est décochée à l’inscription. Le libellé de la version `2026-11-30` est « Je souhaite recevoir par e-mail les offres et promotions d’Empire World. » Le compte conserve le choix courant, la date et la version. Les changements sont historisés. Le retrait est disponible depuis chaque offre ou dans les paramètres. [Prospection commerciale par e-mail](https://www.cnil.fr/fr/la-prospection-commerciale-par-courrier-electronique-sms-mms-et-automate-dappel)

Pour remettre une offre à un compte, l’équipe autorisée peut exécuter depuis `server/` la commande `node scripts/send-promotion.js ID_COMPTE "Sujet" offre.txt`. Le service vérifie l’adresse confirmée et l’accord sous verrou au moment de l’envoi et ajoute le lien de désinscription. Les confirmations de service utilisent une file indépendante des promotions. [Vérification d’adresse selon OWASP](https://cheatsheetseries.owasp.org/cheatsheets/Email_Validation_and_Verification_Cheat_Sheet.html)

## Vérifications de livraison

La suite de la passerelle s’exécute depuis `server/` avec `npm test` et un binaire Godot indiqué dans `GODOT_BIN`. Elle démarre une base PostgreSQL et un serveur de monde temporaires. Le scénario `test/account.test.js` contrôle notamment les points suivants.

- L’adresse privée, les doublons, le renvoi limité, le lien expiré ou déjà consommé et la conservation de l’adresse active pendant une correction.
- L’instant précédant l’échéance, l’échéance exacte sur HTTP et WSS, la fermeture d’une connexion inactive, le retour après une absence et les sept jours calendaires à travers le changement d’heure.
- La reprise d’une société historique, la conservation des parcelles, du stock produit et des employés après renommage, ainsi que la continuité des conversations et des mentions après changement de pseudo.
- Les changements de l’avatar et du mot de passe, la preuve de consentement datée, l’exclusion des adresses non confirmées et l’arrêt des promotions après le lien de désinscription.

Deux sessions indépendantes ont exercé le jeu Web avec Chromium tactile en 844 × 390 et Firefox sur PC. Le premier joueur a importé un logo (cette version l’a remplacé par le choix d’un avatar), corrigé des mots de passe différents puis un pseudo déjà pris et fondé la compagnie avec le nom prévu. Dans les paramètres, il a changé le pseudo et le nom, remplacé puis retiré le logo, changé le mot de passe et l’adresse, retiré son accord aux offres et reçu la référence d’une demande d’accès. Un fichier image illisible a laissé le logo précédent visible. Après réouverture, les valeurs ont été relues depuis le compte. Firefox a retrouvé le nouveau pseudo, le nom et l’état du logo dans la fiche publique. La dernière connexion a dépassé le délai du scénario groupé. Rejouée seule dans un profil Firefox vierge, elle a obtenu HTTP 200 avec le nouveau pseudo et le nouveau mot de passe et ouvert le monde depuis le formulaire Godot. Le formulaire a conservé l’accès à la saisie et au bouton de création lors d’une réduction simulée de la hauteur à 225 pixels. Pendant ce parcours, les requêtes observées visaient les services locaux du jeu, la vérification du navigateur a trouvé zéro cookie et le formulaire n’avait créé aucune entrée dans localStorage.

Sur l’export Web Godot 4.7.2, le parcours WebKit en paysage émulé a couvert la saisie des cinq champs, le passage au suivant, le refus des offres, la fondation, puis le blocage au retour sur un compte de test arrivé à échéance. La confirmation dans un autre onglet a rendu l’accès au jeu à la session ouverte, qui a retrouvé son pseudo et sa compagnie dans le profil personnel. Les messages ont été capturés localement. Une remise SMTP a également été vérifiée sur un relais de test en boucle locale.

Les exports Web et APK Android de débogage ont été compilés avec Godot 4.7.2. La vérification des claviers logiciels sur des téléphones Android et iOS physiques, de l’exécution de l’APK natif et de la livraison dans des boîtes réelles avec le relais retenu reste à effectuer.

La suite serveur compte 12 tests réussis, dont 47 vérifications avec le client Godot. Les suites Godot ont réussi 2 027 vérifications des règles, 333 d’interface, 138 multijoueur et 17 de sauvegarde solo. La suite multijoueur signale à sa sortie les mêmes 19 objets et cinq ressources encore en mémoire sur la branche de base et sur la branche livrée.
