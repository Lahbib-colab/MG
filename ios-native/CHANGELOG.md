# MG EHS Tracker — journal des versions

Règle : chaque correction ou nouveauté change le numéro (correction = x.y.Z, nouveauté = x.Y.0) et le numéro de build.
La version est affichée en bas de l'onglet Plus.

## 1.67.0 (build 106)
- Prévision : mode « Estimation naturelle » (sans itinéraire). Batterie de demain et de la semaine d'après les trajets réels : même jour de la semaine, sinon moyenne récente, sinon profil par défaut, toujours signalé comme estimé.
- Suivi automatique des trajets (facultatif) : détection en voiture par CoreMotion et vitesse, GPS éteint quand la voiture est garée, bruit GPS filtré, reprise si iOS ferme l'app en route. Autorisations demandées en deux étapes expliquées.
- Calcul : hiver réglable (20 % par défaut, appliqué jour par jour), marge de sécurité (10 %), part électrique et hybride, km déjà roulés aujourd'hui déduits, charge en cours prise en compte.
- Alerte « Batterie insuffisante » sur le premier jour où le seuil est franchi, avec un rappel la veille au soir. Le seuil est celui de l'alerte de batterie basse.
- Graphique, liste et alertes partagent un seul modèle `DayForecast` ; jours sans trajet en pointillés ; jours L, Ma, Me, J, V, S, D ; « 100 » n'est plus rogné.
- Itinéraires : fond opaque, plus rien ne transparaît sous la barre d'onglets. Accueil : la voiture se fond dans le thème sombre.
- Tests unitaires du calcul et de la détection (`ForecastTests`), lancés à chaque compilation.

## 1.66.1 (build 105)
- Assistant : « Plus de détails » pouvait afficher les données brutes de la voiture. Les relances (« Plus de détails », « Résume en une phrase », « Que dois-je faire ? ») sont maintenant calculées par l'app, sur le sujet en cours.
- Apple Intelligence reçoit l'état de la voiture en phrases simples et non plus en JSON ; une réponse qui recopie des données techniques est rejetée et remplacée par une réponse calculée. Même contrôle pour Siri et ChatGPT.
- Zone de saisie plus lisible quand du texte défile dessous.

## 1.66.0 (build 104)
- Corriger (pendant une charge) : nouveau réglage « Temps annoncé par la voiture ». Le temps restant et l'heure de fin sont affichés avant validation, puis la charge, la notification et l'activité en direct sont recalées.
- Batterie : « Caler sur la voiture » reste accessible pendant une charge (il était masqué).
- Un temps annoncé saisi à nouveau dans les 6 heures remplace le précédent au lieu d'être ignoré ou compté deux fois.

## 1.65.0 (build 103)
- Apparence : choix des animations (Système, Activées, Réduites). « Activées » passe outre le réglage de l'iPhone ; « Réduites » fige la voiture, le logo, les graphiques et les flous.
- Assistant : les 6 cartes sont calculées en Swift (`MGEHSAssistantService`), sans modèle de langage, à partir d'un snapshot JSON anonyme. L'écran marche maintenant aussi sans Apple Intelligence. La conversation s'appuie sur ce même snapshot.
- Suggestions ChatGPT (facultatif, Plus › Réglages) : clé API OpenAI gardée dans le Trousseau de l'iPhone, test de connexion, aperçu des données envoyées, repli automatique sur le calcul local.
- Siri sans ouvrir l'app : « Puis-je faire un trajet », « Dois-je recharger », « Résume ma semaine », « Entretien à surveiller », « Conseil de conduite ». Raccourcis réunis dans `MGEHSShortcutsProvider` (10 au maximum) ; charge et mode partagent un seul raccourci.
- Trajets : le carburant nécessaire est calculé avec la consommation moteur seul, et non plus avec la moyenne globale qui le sous-estimait.

## 1.64.0 (build 102)
- Assistant : actions par la voix ou le clavier. Il propose (démarrer ou arrêter la charge, démarrer un trajet, se garer, changer de mode) et une carte « Confirmer / Annuler » s'affiche : rien ne s'exécute sans ton accord.
- Nouveaux calculs : « Puis-je faire 120 km en électrique ? » (carburant nécessaire en hybride), durée, énergie et coût d'une recharge de X % à Y %, comparaison de ta semaine avec la précédente.
- Habitudes : jours et heures de départ, longueur des trajets, heure et lieu de charge habituels, prix moyen du kWh, à partir de tes trajets et charges enregistrés.

## 1.63.0 (build 101)
- Assistant plus intelligent : il ne reçoit plus un résumé figé, il appelle lui-même 13 outils qui lisent les vraies données de la voiture (batterie, carburant, autonomie, entretien, trajets sur N jours, consommation, coûts, pneus, alertes…). Il peut en enchaîner plusieurs pour comparer ou conseiller, et ne doit plus inventer de chiffre.
- Pendant la réflexion, l'écran indique ce qu'il consulte (« Consulte la batterie… », « Relit tes trajets… »).
- Conversations plus longues : les données ne remplissent plus la mémoire du modèle. Siri profite des mêmes outils.

## 1.62.0 (build 100)
- Assistant : vraie conversation premium. Bulles aux couleurs d'accent, réponse qui s'écrit en direct, points de réflexion animés, mémoire de la conversation (« et pour le mois dernier ? »), suggestions de relance, copier et lire à voix haute sur chaque réponse, bouton stop, nouvelle conversation, option « Réponses à voix haute ».
- Siri : « Pose une question avec MG EHS » (ou « Assistant MG EHS ») : Siri demande ta question et l'assistant répond à voix haute en quelques phrases. Le temps de charge reste demandable avec « Donne-moi le temps de charge avec MG EHS ».

## 1.61.3 (build 99)
- Vérification des boutons de toute l'app : 21 boutons sans effet visuel avaient des zones vides qui ne répondaient pas au toucher ; toute leur surface répond maintenant.
- Accueil : l'écran n'est reconstruit qu'une fois toutes les 5 s hors charge et hors trajet (1 s sinon), ce qui évite les touchers perdus pendant la reconstruction.
- Animation du câble de charge limitée à 30 images par seconde.

## 1.61.2 (build 98)
- Assistant : les boutons réagissent au premier toucher (réaction immédiate, zone tactile complète, bouton d'envoi agrandi, clavier qui se ferme en faisant défiler).
- Logo animé : rendu aplati par le GPU et limité à 30 images par seconde, pour ne plus gêner les touches.

## 1.61.1 (build 97)
- Siri : plus de façons de demander (« … dans MG EHS », « Brancher avec MG EHS », « Je débranche », « Je démarre », « Batterie avec MG EHS »…), noms alternatifs de l'app (« Mon MG », « MG Tracker ») et mise à jour des raccourcis à chaque lancement.
- Aide Siri dans l'écran Point vocal : bouton vers les réglages Siri de l'app et conseils de dépannage.

## 1.61.0 (build 96)
- Logo algorithme et assistant : nouveau badge MG en verre. Animation premium aux couleurs d'accent du thème : lueur qui respire dans les lettres M et G, énergie qui les traverse en diagonale, éclair qui bat, éclat qui court autour du cadre, halo qui pulse.

## 1.60.0 (build 95)
- Siri : nouveau raccourci « Donne-moi … avec MG EHS » avec 11 sujets : carburant, autonomie, entretien, temps de charge, alertes, consommation, coût aux 100, dernier trajet, semaine, kilométrage, pneus. « Niveau de carburant » et « Combien d'essence » restent valables.
- Le point vocal commence par « Bonjour » ou « Bonsoir » et enchaîne des phrases naturelles.
- Voix de l'app : choisit automatiquement la meilleure voix française installée (Premium, Améliorée, Standard), pauses entre les phrases, réglage de vitesse (Lent, Normal, Rapide) et choix manuel de la voix. Puces pour écouter un sujet précis.

## 1.59.1 (build 94)
- Logo algorithme : le cercle est supprimé ; il reste un halo bleu électrique qui pulse derrière le logo. Le logo suit le thème : blanc en mode sombre, noir en mode clair, avec un reflet bleu qui le balaie.

## 1.59.0 (build 93)
- Logo algorithme : la couleur est maintenant portée par le logo lui-même (dégradé qui tourne, reflets du verre conservés, lueur qui change de teinte) sur un disque sombre avec anneau coloré, plus de fond coloré derrière.
- Point vocal : bouton « Écouter le point » (Plus › Assistant) qui lit à voix haute batterie, carburant, autonomie, entretien, alertes et trajets de la semaine ; bouton « Lire à voix haute » sur les réponses de l'assistant.
- Siri : « Fais le point avec MG EHS » lit le même point complet. La phrase « Autonomie avec MG EHS » lance maintenant ce point (Apple limite à 10 raccourcis ; l'action Autonomie reste dans l'app Raccourcis).

## 1.58.1 (build 92)
- Nouveau logo MG en verre, sans fond, sur la carte « Algorithme intelligent », l'Assistant Apple Intelligence et l'écran Nouveautés, avec l'animation de couleur conservée.

## 1.58.0 (build 91)
- Nouveautés : écran premium « Nouveautés » (Plus), avec les points forts de la version et l'historique par thème ; il s'ouvre aussi tout seul une fois après chaque mise à jour.
- Assistant Apple Intelligence (Plus) : modèle de langage embarqué (iOS 26 et plus). Résumé de la semaine, conseils de conso, entretien à surveiller, « dois-je recharger ? » et questions libres, à partir des données de la voiture. Tout est calculé sur l'iPhone. Indisponible proprement si Apple Intelligence n'est pas activée.
- Le champ de question accepte aussi les Outils d'écriture d'Apple Intelligence.

## 1.57.0 (build 90)
- Carte « Algorithme intelligent » : le logo en verre remplace l'étincelle. Il est posé sur un disque dégradé violet, bleu, cyan et vert qui tourne lentement, avec un halo qui respire et un reflet qui balaie le logo toutes les trois secondes.

## 1.56.2 (build 89)
- Pneus : la roue en rotation n'est plus déformée par l'ombre. Image du pneu redétourée en disque parfait, et ombre fixe et circulaire placée derrière (elle ne tourne plus avec la roue).

## 1.56.1 (build 88)
- Pneus : la scène utilise maintenant tes vraies photos du pneu 235/50 R18 sur la jante MG, détourées. Trois vues au choix : Profil (la roue tourne, ralentit, se relance au toucher), Bande (bande de roulement avec la profondeur mesurée) et 3/4 (balancement léger, glisse pour la faire pivoter).

## 1.56.0 (build 87)
- Pneus : scène immersive. Touche une roue (AVG, AVD, ARG, ARD) : une petite scène animée apparaît avec le pneu dessiné autour de la vraie jante de ta voiture (sculptures, dimension sur le flanc), qui tourne puis ralentit. Anneau d'usure, jauge de pression avec repère de la pression visée et barre de profondeur de gomme avec le témoin à 1,6 mm. Touche la roue pour la relancer.

## 1.55.1 (build 86)
- Brancher / Démarrer / Corriger réagissent instantanément : retour haptique et effet d'appui dès le toucher, plus d'attente du GPS au branchement (le lieu est précisé après coup, avec mise à jour de la puissance et de la fin de charge), GPS et activité en direct lancés juste après l'affichage du trajet.
- Sauvegarde différée de 0,3 s et courbe d'autonomie recalculée seulement quand les relevés changent : moins de travail au moment du toucher, y compris pour « Enregistrer le relevé ».

## 1.55.0 (build 85)
- Graphiques animés : les courbes se dévoilent de gauche à droite et les barres montent du bas vers le haut, à l'affichage et quand on change de graphique (Conso, Économies, Prévision, Trajets, Prix du litre, Analyse de conduite, Itinéraires, Fiabilité). Désactivé avec « Réduire les animations ».

## 1.54.2 (build 84)
- Conso > Courbes : la carte garde exactement le même format pour Consommation, Coût/100 km et Dépenses (tuiles, lecture, graphique réduit à 150 pt et texte d'aide à hauteur fixe) ; le contenu change avec un fondu flou.
- Économies : même principe entre « Par mois » et « Par année » (hauteur fixe, la liste des années défile si elle est longue).

## 1.54.1 (build 83)
- Carte batterie de l'accueil : « Corriger » prend le même style que Arrêter / Brancher (même hauteur, teinte cyan) et apparaît avec une transition fluide (flou + échelle).
- La carte garde exactement la même taille en charge ou non : la puissance (kW) passe dans la ligne de détail et la rangée de boutons a une hauteur fixe.

## 1.54.0 (build 82)
- Conso, Entretien, Batterie et Plus : le titre en en-tête est retiré pour gagner de la place ; le contenu monte sous la barre d'état et la transition floue entre onglets est plus nette.

## 1.53.3 (build 81)
- Plus : le bloc « Développé par Lahbib.AI » est centré, avec un texte en dégradé cyan–violet, le nom de l'app et la version sur des lignes séparées.

## 1.53.2 (build 80)
- Boutons harmonisés : Démarrer / Je me gare, Brancher / Arrêter et Corriger utilisent le même style (pilule de verre teintée, même hauteur et même typo, adaptée aux thèmes clair, sombre et noir profond).
- Accueil : les deux lignes de texte sous le sélecteur Électrique / Hybride (explication du mode et récapitulatif des km) sont masquées.
- Brancher n'est plus pleine largeur : il se place dans la carte batterie, sous le texte, ce qui réduit encore la carte.

## 1.53.1 (build 79)
- Accueil : carte batterie plus compacte (jauge 88 pt au lieu de 128, marges réduites, textes plus petits) ; le bouton Brancher / Arrêter reste pleine largeur en bas de la carte, plus fin mais toujours facile à atteindre au pouce.

## 1.53.0 (build 78)
- Cartes : apparition en fondu flou et, au défilement, les cartes qui sortent ou entrent de l'écran se floutent et s'estompent (comme la voiture). Appliqué aux cartes de l'accueil, de Plus, des itinéraires et des bornes, en plus de celles qui l'avaient déjà.

## 1.52.1 (build 77)
- Accueil : le bouton Démarrer / Je me gare prend la place du statut « Estimation » dans l'en-tête, à côté du bouton + ; il n'est plus sous la carte batterie.

## 1.52.0 (build 76)
- Tous les onglets : transition en fondu flou à chaque changement d'onglet (le contenu se précise en une demi-seconde). Désactivée avec « Réduire les animations ».
- Accueil en paysage : la carte « Prévision · semaine » est masquée pour répartir le reste harmonieusement sur les deux colonnes.
- Accueil : quand tu appuies sur Démarrer, les roues de la voiture tournent (plus vite quand tu roules vite) jusqu'à « Je me gare » ; elles freinent alors en douceur et s'arrêtent dans leur position d'origine.

## 1.51.0 (build 75)
- Accueil : la voiture est affichée de profil (image détourée). À l'ouverture elle entre en roulant, jantes qui tournent, freine en douceur et s'arrête avec un léger tangage et un retour haptique.
- Quand on fait défiler l'accueil vers le bas, la voiture disparaît dans un fondu flou premium (opacité, flou et léger zoom arrière).
- Mouvement réduit (réglage iOS) : la voiture s'affiche directement à l'arrêt.

## 1.50.0 (build 74)
- Accueil : le bouton Brancher / Arrêter est intégré au bas de la carte batterie ; Démarrer / Je me gare passe juste en dessous.
- « Autonomie totale » plus petite, en police fine (sans gras).
- Carte « Prévision · semaine » réduite : histogramme plus bas, textes plus petits.

## 1.49.1 (build 73)
- Accueil : la vue 360° est remplacée par la photo du MG EHS vue de dessus, détourée (sans fond), qui se fond dans le thème clair ou sombre.

## 1.49.0 (build 72)
- Accueil : vue 360° du MG EHS. Glisse au doigt pour faire tourner la voiture (avec inertie et retour haptique), elle tourne lentement toute seule au repos. Bouton « Dessus » pour la vue de dessus.
- 8 prises de vue (face, 3/4 avant, profil, 3/4 arrière, arrière) ; le côté opposé est reconstitué par symétrie, avec les inscriptions retouchées. Pendant une charge, l'animation de charge habituelle reste affichée.

## 1.48.1 (build 71)
- Enregistrement des relevés plus rapide : l'app sauvegardait plusieurs fois de suite l'ensemble des données (et recalculait la courbe) à chaque relevé, sur le fil principal, ce qui faisait attendre le bouton. Les modifications sont maintenant regroupées en une seule sauvegarde, encodée et écrite en arrière-plan.
- Sauvegarde immédiate à l'export et au passage en arrière-plan.

## 1.48.0 (build 70)
- Lieu de charge automatique par GPS : près du domicile l'app choisit « Domicile », près du travail « Travail », partout ailleurs « Autre », avec la source de charge et la puissance associées à chaque lieu. La détection se fait au lancement, quand ta position change de zone et au moment de brancher.
- Position du domicile et du travail mémorisée en touchant « Définir ici » (onglet Batterie > Lieu de charge) ou automatiquement la première fois que tu choisis Domicile / Travail sur place. Rayon de 150 m.
- Un choix manuel est conservé jusqu'à ce que tu changes de zone. Le lieu n'est jamais modifié pendant une charge. Désactivable avec « Lieu choisi automatiquement (GPS) ».

## 1.47.0 (build 69)
- Wallet, rendu d'après les spécimens : le permis reprend les couleurs rose, lilas et bleu clair, le titre bleu, les lignes « 1. », « 2. », « 3. », « 4a. / 4c. », « 4b. », « 5. », la signature et la ligne des catégories (9) ; son verso devient le tableau complet des catégories (AM à DE) avec colonnes 9, 10, 11, 12 et la légende verticale. La carte grise passe au format portrait du certificat, papier crème et pêche, police machine à écrire, toutes les rubriques imprimées dans l'ordre du certificat (A, B, C.1, C.4a, C.4.1, C.3 dans un cadre pointillé, D.1 à E, F, G, J, K, P, Q, S, U, V, X.1, Y, H, I, Z) ; verso avec les rubriques supplémentaires et le coupon de rappel.
- Lecture des scans refaite : plusieurs rubriques par ligne (ex. « F.1 1915 F.2 1915 F.3 1915 »), valeurs sur plusieurs lignes (nom et prénom, adresse C.3 sur 3 lignes), rubriques sans valeur, permis « 4a. … 4c. … » sur une ligne et catégories « 9 AM/A/A1/B… ». Chaque rubrique lue sur le scan est reportée sur la carte, pas les images d'exemple.
- Toujours sans emblème, hologramme, code-barres, zone de lecture optique ni tampon, avec la mention « Copie personnelle · non officielle ».

## 1.46.0 (build 68)
- Wallet : rendu des cartes plus proche des vrais documents. Permis : lignes numérotées « 1. NOM », « 2. Prénom », « 3. », « 4a. », « 4b. », « 4c. », « 5. », photo avec petite photo fantôme et ligne de signature (7). Carte grise : certificat en cases à filets fins, chaque case avec son code (A, B, C.1, C.3, D.1 à D.3, E, I, J, K au recto ; toutes les autres rubriques au verso).
- Toujours sans emblème officiel ni élément de sécurité, avec la mention « Copie personnelle · non officielle ».

## 1.45.0 (build 67)
- Wallet, carte grise : la lecture du scan reconnaît maintenant toutes les rubriques du certificat d'immatriculation (A, B, C.1 à C.4, D.1 à D.3, E, F.1 à F.3, G, H, I, J, K, L, M, N, O, P.1 à P.6, Q, R, S, T, U, V, W, X, Y, Z) et les place sur la carte dématérialisée : identité, adresse, VIN, date et catégorie au recto ; poids, moteur, énergie, CO₂, taxes et autres au verso (mise en page qui s'adapte au nombre d'informations).
- Wallet, permis : lecture des lignes de catégories du verso (catégorie, date de 1re délivrance, fin de validité) affichées en tableau (champs 9, 10, 11), plus le champ 4d.
- Le partage vers Wallet reprend aussi ces informations.

## 1.44.0 (build 66)
- Rappel « Recharge prévue » plus précis : choix du moment (Soir, Matin ou Matin + soir) et heure exacte à la minute pour chacun (soir 18:30 et matin 07:30 par défaut).
- Le rappel du matin donne un aperçu : batterie prévue en fin de journée, km du jour et recharge à faire le soir. Celui du soir te dit de brancher.
- Le texte de la carte « Prévision électrique » affiche les heures réglées.

## 1.43.0 (build 65)
- Wallet : le permis et la carte grise sont maintenant des documents dématérialisés recto / verso. Permis au format carte (85,6 × 54 mm) avec champs numérotés 1, 2, 3, 4a, 4b, 4c, 5, photo et signature au recto, catégories (9) au verso. Carte grise au format document paysage (2:1) : plaque, B, C.1, D.1 à D.3, E au recto, caractéristiques (F.1, G, J, P.1 à P.6) au verso.
- Couleurs inspirées des vrais documents (permis rose, lilas et bleu clair ; carte grise rose, beige et vert d'eau) avec fond guilloché, sans emblème officiel ni élément de sécurité, et la mention « Copie personnelle · non officielle » sur chaque face.
- Carte à retourner au toucher (animation 3D) dans le détail ; recto dans la liste ; export Wallet en deux images (recto et verso), partage et enregistrement dans Photos.

## 1.42.0 (build 64)
- Tutoriel pneus animé avec la vue en coupe du pneu : nouvelle étape « Anatomie » (bande de roulement, rainures, ceintures d'acier, carcasse) qui se met en surbrillance en boucle et au toucher, rainures repérées sur la vraie image, trois points de mesure qui apparaissent un à un, carte de chaleur de l'usure irrégulière qui change avec le profil choisi.
- Entrée animée de l'image (bascule 3D + zoom), halo et ombre. 8 étapes au lieu de 7.

## 1.41.0 (build 63)
- Nouvelle notification « Recharge prévue » : quand la prévision électrique de la semaine prévoit une recharge un de tes jours choisis (Chaque soir, Week-end ou Jours choisis), l'app te rappelle de brancher à l'heure réglée (18 h par défaut) avec la batterie prévue et les km du jour. Pas de rappel si la batterie prévue est encore au-dessus de 90 %.
- Si la batterie devient insuffisante ce jour-là, le titre devient « Recharge nécessaire ce soir ».
- Réglages > Notifications : activer, choisir le son et l'heure, tester. Les rappels se recalculent à chaque changement de batterie, d'itinéraire, de scénario ou de jours.

## 1.40.0 (build 62)
- Design premium harmonisé sur Conso, Entretien, Stationnement et trajets, Trajets, Recharges et Pneus : même carte « héros » (icône, grand chiffre, bandeau de chiffres sans cases), listes à filets fins, pastilles d'état.
- Conso : carte « Prix du litre » réduite (prix plus compact, courbe basse, 2 stations puis « Voir plus »), consommation et réservoir regroupés en haut.
- Entretien : budget + compteurs À jour / Bientôt / En retard, lignes avec pastille d'état et chevron.
- Stationnement et trajets : écran refait en cartes (voiture garée avec carte, trajet GPS en direct, derniers trajets avec glissement pour supprimer).
- Pneus : bandeau d'état en verre, réglages (pression visée, fréquence de contrôle) fusionnés en une carte.

## 1.39.2 (build 61)
- App Group : les fichiers de droits de l'app et du widget (group.com.lahbib.mgehstracker) sont maintenant déclarés dans le projet (CODE_SIGN_ENTITLEMENTS) pour les deux cibles, en plus de la signature ad hoc du script de build. Le widget et l'app partagent ainsi le même groupe quand Xcode ou un outil de re-signature reprend les droits.

## 1.39.1 (build 60)
- Correction : l'accueil et le relevé affichaient encore 19 km à 42 %. La courbe apprise utilisait d'anciens relevés enregistrés avec l'ancienne estimation (16 km). Elle repart maintenant de zéro au premier lancement : 42 % = 21 km, puis elle s'affine avec tes nouveaux relevés du tableau de bord.

## 1.39.0 (build 59)
- Même base proportionnelle partout : baisse du % en trajet, prévisions de la semaine, itinéraires et économies n'utilisent plus la réserve de 15 % (cause de l'écart 42 % = 16 km au lieu de 21 km).
- Autonomie électrique alignée sur la voiture et la web app : le modèle de base est proportionnel au % affiché (100 % = 50 km, 42 % = 21 km) au lieu de retirer une réserve de 15 % (16 km affichés pour 21 sur la voiture à 42 %).
- En plus, l'app apprend une courbe km = a × % + b à partir de tes relevés « % + autonomie du tableau de bord » faits à l'arrêt pour s'adapter précisément à ta voiture.
- La courbe est ancrée sur « 100 % = 50 km », se règle dès le premier relevé (décalage) puis la pente s'affine avec 3 relevés répartis sur au moins 10 points de batterie.
- Elle s'applique à l'accueil, à l'écran verrouillé, à la Dynamic Island, à Siri et au relevé (les km fixent le % avec la même courbe). Visible dans Réglages > Véhicule et énergie ; « Réinitialiser le calibrage électrique » la remet à zéro sans effacer l'historique.

## 1.38.0 (build 58)
- Pneus : les photos sont maintenant détourées (le fond gris texturé et les cadres blancs disparaissent). Les pneus sont mis en scène sur le fond de l'app avec un halo doux et une ombre portée, pour un rendu épuré.
- Les repères du tutoriel (rainures, trois points de mesure) sont recalés sur les images détourées.

## 1.37.2 (build 57)
- Correctif : en portrait, la barre d'onglets ne se réduit plus au défilement (la bulle MG recouvrait le bouton Brancher). La réduction reste active en paysage.

## 1.37.1 (build 56)
- Relevé de batterie : les kilomètres affichés par la voiture fixent directement le % correspondant (et inversement) ; l'autonomie de l'app est recalée aussitôt, sans attendre plusieurs corrections.
- Apprentissage plus rapide : les premières corrections pèsent davantage (baisse du % par km, effet de la vitesse), il en faut une ou deux au lieu de quatre.
- Correctif : saisir aussi l'autonomie lors d'un relevé après un trajet empêchait l'apprentissage de la baisse du % ; les deux sont maintenant pris en compte.

## 1.37.0 (build 55)
- Suppression par glissement harmonisée dans tout l'historique (relevés, pleins, recharges, trajets, factures, références de charge) : action « Supprimer » en texte rouge, sans icône corbeille permanente sur les lignes.
- Onglet Pneus : bandeau d'état, schéma où l'on touche un pneu pour ouvrir une fiche rapide (pression et profondeur par boutons −/+, Enregistrer), pastille sélectionnée mise en évidence.
- Tutoriel de contrôle d'usure interactif et animé en 7 étapes : préparation animée, rainures en surbrillance, simulateur de profondeur avec coupe de la rainure, trois points de mesure animés, usure du témoin TWI animée, profils d'usure irrégulière à toucher, accès direct à la saisie.

## 1.36.0 (build 54)
- Carte « Algorithme intelligent » redessinée : en-tête avec pastille de fiabilité, grand temps de charge complète avec jauge et heure de fin, tuiles Prise / Vitesse apprise (écart vs modèle) / Références, indicateur de confiance en 4 niveaux, calage sur le temps annoncé par la voiture avec boutons ±5 min / ±1 h, références avec icônes (chrono ou voiture).
- « Corriger la charge » : même style que les relevés (grand %, jauge, boutons −/+, écart avec l'estimation, bouton Valider en bas).

## 1.35.1 (build 53)
- Correctif : les corrections de batterie faites en roulant ou une fois garé n'étaient plus prises en compte en mode électrique (le coefficient d'autonomie est verrouillé à 100 % = 50 km depuis la 1.24.1).
- Deux coefficients électriques appris séparément : vitesse de baisse du % par km (corrections pendant et après un trajet, dès 2 points d'écart au lieu de 5) et poids de l'effet de la vitesse sur l'autonomie (autonomie lue au tableau de bord en roulant).
- L'autonomie affichée en roulant utilise ces coefficients ; « Réinitialiser le calibrage électrique » les remet à 1,0.

## 1.35.0 (build 52)
- Paysage : la barre d'onglets se réduit quand on fait défiler (iOS 26+) et ne masque plus le contenu.
- Paysage, accueil : chiffre d'autonomie, voiture et anneau de batterie plus compacts, espacements réduits, pour voir plus d'informations sans défiler.

## 1.34.0 (build 51)
- Formulaires de relevé redessinés (batterie et carburant) : grand chiffre animé, jauge capsule colorée selon le niveau, boutons −/+ arrondis avec retour haptique, puces de valeurs rapides (la valeur courante est mise en évidence), cartes en verre et bouton « Enregistrer le relevé » toujours visible en bas.
- Comparaison immédiate avec l'estimation de l'app (écart coloré vert / orange / rouge) pour le % de batterie, l'autonomie électrique et l'autonomie carburant.
- Relevé carburant : doublon de bouton « OK » du clavier retiré (il reste « Terminé »).

## 1.33.0 (build 50)
- Pneus : tes photos illustrent le tutoriel (bande de roulement avec les 3 points de mesure, flanc avec dimension, DOT et repère TWI).
- Nouvelle carte « Dimensions et références » : lecture d'une dimension (235/50 R18 97W), et récapitulatif de chaque pneu avec marque, référence/modèle, dimension et DOT.
- Fiche d'un pneu : champ « Référence / modèle », calcul automatique (flanc, diamètre) et âge du pneu d'après le DOT, aide « Où lire ces informations ? ».

## 1.32.0 (build 49)
- Pneus : nouveau schéma avec la vraie vue du châssis de la voiture ; les pastilles des quatre pneus (pression, profondeur) se posent près des roues.
- Tutoriel « Contrôler l'usure des pneus » : préparation, mesure en trois points, témoins d'usure (1,6 mm), lecture des seuils, usure irrégulière et autres points à vérifier.

## 1.31.0 (build 48)
- Siri : nouvelles commandes vocales sans ouvrir l'app — « Niveau de batterie », « Autonomie », « Niveau de carburant », « Prochain entretien », « Temps de charge », « Passer en mode électrique / hybride » (toutes suivies de « avec MG EHS »). Siri répond à voix haute.
- Raccourcis : action « Ajouter un relevé de batterie » (% et autonomie en paramètres) utilisable dans l'app Raccourcis, une automatisation ou le bouton Action.

## 1.30.1 (build 47)
- Réglages : « Prix du carburant » (type, zone) intégré à « Véhicule et énergie », section hybride et carburant ; une ligne de moins dans Réglages.

## 1.30.0 (build 46)
- Électrique et hybride séparés : le relevé de batterie ne contient plus l'autonomie carburant (elle se saisit dans Conso > Relevé carburant).
- Doublon supprimé : la carte « Ajuster » de l'onglet Batterie refaisait le formulaire « Nouveau relevé » ; elle devient « Calibrage électrique » et ouvre ce formulaire.
- Réglages « Véhicule et énergie » scindés en « Mode électrique » (kWh, autonomie à 100 %, coefficients autonomie/charge) et « Mode hybride et carburant » (prix du litre, L/100 km, coefficients carburant et hybride).
- Deux réinitialisations distinctes, avec confirmation : calibrage électrique / apprentissage hybride (l'un ne touche plus l'autre).

## 1.29.0 (build 45)
- Glisser vers la gauche pour supprimer : relevés, pleins, trajets suivis, factures (corbeille rouge ; confirmation pour trajets et factures).
- Confirmation avant suppression d'un entretien, d'un itinéraire et d'une mesure d'usure de pneu.
- Zones de toucher agrandies (≥ 44 pt) : corbeilles, « Ma position actuelle », recentrage de la carte.

## 1.28.0 (build 44)
- Ergonomie : bouton « Terminé » au-dessus du clavier dans les formulaires et fermeture du clavier en faisant défiler.
- Confirmation avant de supprimer un relevé de batterie ou un plein.

## 1.27.2 (build 43)
- Option de recharge « Jamais » retirée des prévisions.

## 1.27.1 (build 42)
- Accueil en paysage : les boutons Brancher / Démarrer (et Arrêter / Je me gare) passent juste sous l'en-tête, en pleine largeur, accessibles sans défiler. En portrait, rien ne change.

## 1.27.0 (build 41)
- Paysage sur deux colonnes : Accueil, Conso, Entretien, Batterie et Plus répartissent leurs cartes sur deux colonnes équilibrées quand l'iPhone est incliné (l'en-tête reste pleine largeur). En portrait, rien ne change.

## 1.26.0 (build 40)
- Mode paysage : l'app pivote maintenant quand tu inclines l'iPhone (portrait et paysage). En paysage, le contenu des écrans garde une largeur lisible, centrée.

## 1.25.0 (build 39)
- Mode nuit : sur l'image de la voiture (Accueil et Plus), les phares et antibrouillards s'allument avec un fondu doux en apparence sombre (mode sombre ou Noir profond). Effet visuel uniquement.

## 1.24.3 (build 38)
- Diagnostic Widget : affiche la version installée et le détail du Trousseau partagé (équipe, code d'erreur).

## 1.24.2 (build 37)
- Anneau de batterie : toujours fermé à 100 % (plus d'animation de remplissage capturée à mi-course au lancement).

## 1.24.1 (build 36)
- Autonomie électrique : à 100 % de batterie elle vaut exactement le réglage « Autonomie électrique à 100 % » (50 km). Le calibrage ne modifie plus ce coefficient.

## 1.24.0 (build 35)
- Prévision : recharge « Jours choisis » avec sélecteur L M M J V S D (batterie à 100 % le soir des jours cochés).

## 1.23.0 (build 34)
- Itinéraires : trajets multi-étapes (A → B → C…), adresses Apple Plans, mini-carte avec tracé, calcul par tronçon (MKDirections), estimation énergétique, « Lancer dans Plans ». Migration automatique des anciens itinéraires.

## 1.22.1 (build 33)
- Autonomie électrique à basse vitesse alignée sur la voiture ; GPS en continu et Live Activity toutes les 3 s (moins de latence).

## 1.22.0 (build 32)
- Wallet : lecture des données des scans (permis, carte grise) et carte exportable propre pour Wallet > Créer un pass, avec mention « Copie personnelle ».

## 1.21.0 (build 31)
- Nettoyage : courbe de recharge supprimée, « Trajets suivis » fusionné dans « Stationnement et trajets », doublons retirés.

## 1.20.2 (build 30)
- Batterie > Relevés : seuls les 5 derniers sont affichés, les autres restent en mémoire.

## 1.20.1 (build 29)
- Widget : repli par Trousseau partagé quand l'App Group n'est pas accordé.

## 1.20.0 (build 28)
- Sauvegarde iCloud automatique par le Trousseau, Wallet et préférences dans le dossier iCloud Drive, restauration proposée à la réinstallation.

## 1.19.1 (build 27)
- Widget : lecture de l'App Group via ALTAppGroups (SideStore / AltStore) et diagnostic dans Sauvegarde et données.

## 1.19.0 (build 26)
- Correction manuelle en trajet : prise en compte immédiate et calibrage du mode hybride.

## 1.18.1 (build 25)
- L'animation de charge remplace l'image de la voiture de l'accueil.

## 1.18.0 (build 24)
- Accueil, carte Batterie : à la mise en charge, la voiture de profil apparaît en douceur, la trappe s'ouvre, le câble se branche puis s'anime (impulsions d'énergie vers la prise, halo qui respire). Au débranchement : câble retiré, trappe refermée, la scène se replie. Fondus enchaînés propres, version statique si « Réduire les animations ».

## 1.17.0 (build 23)
- Modèle hybride MG EHS 2021 : EV forcé (100 % électrique, 20 kWh/100 km à 70 km/h, ajusté par la vitesse), Hybride auto selon la vitesse lissée (ville 65 % élec. / 11 kWh + 2,5 L, route 20 % / 3,5 kWh + 5,8 L, autoroute 5 % / 1 kWh + 7,8 L), hybride simple sous le tampon BMS de 15 % (6,5 L en ville/route, 8,5 L autoroute, sans baisse de batterie).
- Vitesse GPS lissée par moyenne mobile exponentielle. Trajet : répartition Électrique / Essence en direct, kWh/100 et L/100, paliers.
- Autonomie électrique comptée de 15 % à 100 % (100 % = 50 km), séparée (électrique, thermique) et combinée selon le mode.
- Auto-calibrage conservé : coefficients autonomie et carburant ajustés par tes corrections de batterie, d'autonomie et de carburant.

## 1.16.0 (build 22)
- Choix du mode de conduite sur l'accueil : « Électrique » (batterie d'abord, puis carburant) ou « Hybride » (≈ 30 % du trajet sur la batterie, le reste au carburant). Le mode agit sur le suivi des trajets (décompte batterie / litres). L'autonomie totale reste la somme électrique + carburant.

## 1.15.0 (build 21)
- Widget moyen et grand : boutons « Démarrer » (trajet) et « Je me gare », stationnement (adresse, heure), prochain entretien, litres, compteur, autonomie totale. Les boutons ouvrent l'app et lancent l'action (liens mgehs://start et mgehs://park). Le petit format reste celui de CarPlay.
- « Développé par Lahbib.AI » affiché en bas de l'onglet Plus (et dans les informations de l'app).

## 1.14.0 (build 20)
- Widget « Batterie MG EHS » (petit format) : niveau, autonomie électrique et carburant, ou temps restant pendant la charge. À ajouter sur l'écran d'accueil, l'écran verrouillé ou CarPlay (iOS 27 : Réglages > Général > CarPlay > ta voiture > Widgets). Les données passent par un App Group ; si l'installation ne le permet pas, le widget affiche « Ouvre MG EHS ».

## 1.13.0 (build 19)
- Nouveau thème « Noir profond » (Plus > Apparence) : fond noir pur pour l'écran OLED, cartes en verre avec liseré discret, halo d'ambiance très léger.

## 1.12.0 (build 18)
- Animations premium et épurées : entrée fluide de chaque onglet (fondu, montée, flou qui se dissipe), apparition des cartes en douceur, fondu/échelle discret des cartes au défilement, chiffres qui défilent (accueil, tuiles). Désactivées si « Réduire les animations » est activé.
- Correction d'affichage : couture visible en haut de l'anneau de batterie quand il est plein.

## 1.11.3 (build 17)
- Correction : 100 % de batterie = 50 km d'autonomie électrique (réglage remis à 50 km et coefficient d'autonomie remis à ×1,00, une seule fois).
- Correction de mise à jour : à l'ouverture de l'app, une charge terminée entre-temps est clôturée à son heure de fin réelle (journal et relevé datés correctement), et les activités en direct sont resynchronisées.

## 1.11.2 (build 16)
- Recharge : l'écran verrouillé, la Dynamic Island (compacte et étendue) et CarPlay affichent le % de batterie estimé (algorithme intelligent), recalé chaque minute quand l'app tourne, avec l'heure de dernière mise à jour. Le chrono et la barre restent exacts en continu.

## 1.11.1 (build 15)
- Dynamic Island plus lisible : la zone « Pleine à HH:mm » ne se coupe plus, kW sous l'icône, temps restant centré avec libellé, barre de progression avec départ/100 %. Même mise en page pour l'activité Trajet (vitesse, autonomie, batterie).

## 1.11.0 (build 14)
- Activité en direct « Trajet » : « Démarrer » affiche l'autonomie électrique calculée selon ta vitesse (instantanée et lissée), la vitesse et la batterie sur l'écran verrouillé, la Dynamic Island et le tableau de bord CarPlay. Elle s'arrête avec « Je me gare ».

## 1.10.0 (build 13)
- Activité en direct « Recharge » : temps restant et heure de fin sur l'écran verrouillé, dans la Dynamic Island et sur le tableau de bord CarPlay (iOS 26, format compact). Démarre au branchement, se recale avec « Corriger », se termine à la fin de charge. Nouvelle extension MG_EHS_Widgets.

## 1.9.1 (build 12)
- Carte batterie de l'accueil : pendant la charge, temps restant et heure de fin calculés avec l'algorithme intelligent à jour (plus le réglage figé au branchement), durée de branchement et gain en %. Hors charge : temps de charge complète estimé.
- Bouton « Corriger » pendant la charge : saisis le niveau lu dans la voiture, l'app recalcule et apprend de la durée écoulée.

## 1.9.0 (build 11)
- Temps de charge : même algorithme intelligent que la web app. Modèle en deux phases (courant constant jusqu'à 97 %, puis fin plus lente) et vitesse apprise sur des charges de référence (charges mesurées importées de la web app ou chronométrées, temps annoncé par la voiture), par classe de puissance.
- Nouvelle carte « Algorithme intelligent » (onglet Batterie) : estimation, vitesse apprise, bouton « Caler sur la voiture », liste des références.
- Départ calé sur : 59 % → 100 % annoncé 2 h 45 par la voiture à la maison, et tes deux charges réelles du 2 et 5 décembre.

## 1.8.1 (build 10)
- « Je me gare » relève maintenant une position GPS fraîche et précise (±15 m visé, 10 s max), met à jour l'emplacement dans Stationnement et trajet (carte recentrée, cercle de précision, adresse) et fonctionne aussi depuis le bouton « Je me gare » de l'accueil et le raccourci Siri.

## 1.8.0 (build 9)
- Courbes de l'onglet Conso refaites : vraies courbes lissées avec dégradé, ligne de moyenne en pointillé, valeurs sur les points, axes lisibles, lecture au toucher (date, km, valeur), résumé (dernier plein avec tendance, moyenne, meilleur, plus élevé) et explication sous chaque graphique.
- Dépenses : barres par mois avec montant, moyenne mensuelle, total, mois le plus cher.

## 1.7.0 (build 8)
- Sonneries premium : nouvelle synthèse stéréo 44,1 kHz avec réverbération de salle, cloches et verre plus réalistes, sons de départ retravaillés (Carillon, Cristal, Pulsation, Radar, Fanfare, Alerte, Double bip).
- 5 nouvelles sonneries : Aurore, Zénith, Recharge, Marimba, Gong.

## 1.6.0 (build 7)
- Wallet : permis, carte grise et autres documents (cartes façon Apple Wallet, scans recto/verso protégés par Face ID, alerte de validité). Plus → Wallet.
- Import web : même autonomie électrique à 100 % que la web app, coefficient appris converti dans le bon sens (kRange = 1 / cal.ev), consommation thermique et coefficient carburant repris, cartes Wallet et leurs scans importés (sauvegarde web 6.45+).

## 1.5.0 (build 6)
- Carburant plus précis : saisie au km près (champ, boutons ±1/±10, ¼ ½ ¾), écart avec l'estimation affiché, litres et % du réservoir.
- L'estimation après un plein n'utilise plus la consommation théorique sur tous les km (électriques compris) : elle s'appuie sur la consommation thermique mesurée sur tes trajets, sans double comptage.
- L'app apprend un coefficient de consommation thermique à chaque relevé carburant.

## 1.4.0 (build 5)
- Import de la sauvegarde de la web app complété : recharges réelles, historique du prix du carburant, position de la voiture, calibration, factures, itinéraires récurrents, prix du kWh, réservoir, prise, seuils d'alerte. L'écran indique ce qui a été importé.

## 1.3.0 (build 4)
- Économies en € réalisées grâce à la recharge : par mois (valeur sur chaque barre, totaux 12 mois / année) et par année (total, moyenne par mois). Carte dans l'onglet Batterie.
- Correction : la courbe du prix du litre (et les graphiques Conso) ne débordent plus de leur carte.

## 1.2.0 (build 3)
- Bornes de recharge : la recherche passe par Apple Plans (au lieu d'OpenStreetMap), carte, itinéraire et appel depuis Plans. Plans ne fournit pas la puissance ni les tarifs.
- Itinéraires : distances calculées et navigation par Apple Plans (inchangé, déjà le cas).

## 1.1.0 (build 2)
- Correction : l'icône MG de l'onglet Accueil est redessinée à la bonne taille (elle s'affichait en grand).
- Cumul depuis 1.0.0 : sons et vibreur des notifications, onglet Plus en hub, analyse de conduite, pneus, scan de factures,
  fiabilité de l'estimation, itinéraires, bornes de recharge, sauvegarde iCloud Drive, logo MG (icône et onglet),
  autonomie totale en gras, thème noir dégradé, courbe du prix du litre, histogramme de la semaine, nouvelle photo.

## 1.0.0
- Première version native.






