# Architecture de Clairemomix

## Choix techniques

| Besoin | Choix | Raison |
|---|---|---|
| Windows, macOS, iOS avec un seul code | **Flutter 3.50** (Dart) | Rendu identique partout, applications natives installables, bon support desktop. |
| Base locale structurée | **SQLite via Drift** | Requêtes typées, flux réactifs, migrations, fonctionne hors ligne. |
| État de l'interface | **Riverpod 3** | Fournisseurs réactifs branchés sur les flux de la base. |
| Navigation | **go_router** | Adresses lisibles (`/recette/:id`, `/importer?url=…`), liens profonds `mijote://`. |
| Synchronisation | Serveur HTTP embarqué + **Bonjour/mDNS** + AES-256-GCM | Pas de cloud ni de compte ; fonctionne sur le Wi-Fi de la maison. |
| IA (option) | Interface `AiProvider` : Ollama ou compatible OpenAI | Changement de fournisseur ou modèle local sans toucher au reste. |

## Organisation du code

```
lib/
  core/        utilitaires (texte, HLC, formats), thème, composants d'interface
  domain/      modèles et logique pure, sans Flutter : quantités, unités,
               analyse d'ingrédients et de texte, recherche, courses, doublons
  import/      récupération des pages, métadonnées, schema.org, réseaux sociaux,
               IA optionnelle, orchestration (ImportService)
  data/        base Drift, dépôt (AppRepository), photos, sauvegardes, synchro
  app/         démarrage des services, fournisseurs Riverpod, routes, coquille
  features/    écrans : accueil, bibliothèque, recette, éditeur, import,
               mode cuisine, recherche, courses, planning, historique, paramètres
test/          tests de l'analyse, du domaine, de la synchro et des sauvegardes
installer/     script Inno Setup (installateur Windows)
```

## Apparence et fenêtre

- Palettes : `core/theme/app_palette.dart` (teintes claires et sombres), appliquées par `buildTheme`. Le choix est le réglage local `ui.palette`.
- Taille et position de la fenêtre : code natif, sans greffon. Windows : `windows/runner/window_placement.cpp` (registre `HKCU\Software\Clairemomix`). macOS : sauvegarde automatique de `NSWindow` dans `MainFlutterWindow.swift`.

## Données

Tables : `recipes`, `ingredients`, `steps`, `categories`, `recipe_categories`, `tags`, `recipe_tags`, `collections`, `collection_recipes`, `cook_history`, `recipe_views` (locale), `meal_plan`, `shopping_items`, `settings`, `sync_peers`, `sync_conflicts`.

- Identifiants : UUID v4, stables entre appareils.
- Chaque entité synchronisée porte un champ `hlc` (horloge logique hybride `millisecondes-compteur-appareil`, triable) et un drapeau `deleted` (pierre tombale : une suppression se propage et reste restaurable).
- Photos : fichiers nommés par leur empreinte SHA-256 (déduplication, vérification d'intégrité lors des transferts).

### Format de sauvegarde
Archive ZIP :
- `manifest.json` : format, version, date ;
- `mijote-data.json` : liste d'entités `{type, id, hlc, deleted, data}` (JSON lisible, documenté par `lib/domain/models.dart`) ;
- `images/` : photos.

La restauration passe par la même fusion que la synchronisation : rien n'est écrasé par une version plus ancienne, rien n'est supprimé. Une sauvegarde de sécurité est créée avant.

## Import d'une recette

1. Détection de la plateforme et normalisation du lien.
2. Téléchargement de la page publique (limite de taille, délai, messages d'erreur en français).
3. Données structurées **schema.org/Recipe** (JSON-LD ou microdonnées) quand le site en fournit.
4. Sinon, contenus publics propres à chaque réseau : légende et sous-titres TikTok (données JSON de la page, oEmbed en secours), oEmbed YouTube, description et sous-titres YouTube, légende Instagram (`og:description`), lien source Pinterest, métadonnées Facebook ; liens de recette présents dans une légende suivis.
5. Analyse locale du texte : sections, listes, quantités (fractions, plages, nombres en lettres), unités françaises et anglaises, étapes numérotées, filtrage des appels à s'abonner.
6. IA optionnelle si configurée et si l'analyse locale est incomplète. Claude, s'il est activé, relit chaque import Instagram et TikTok, et les autres liens à la demande. Les résultats sont contrôlés contre le texte source : ingrédient ou nombre absent, ligne « à vérifier ». Un second appel (`recipe_completion.dart`) compare la fiche à des recettes trouvées sur le Web : la similarité est vérifiée dans le code et rien de ce que dit la source n'est remplacé.
7. Statut calculé, avertissements, **aperçu modifiable** ; détection des doublons à l'enregistrement.

Principe : **aucune invention**. Ce qui n'est pas trouvé reste vide ; ce qui est douteux est marqué « à vérifier ».

## Adaptation Thermomix TM7

`lib/domain/thermomix.dart` (pur Dart, sans IA ni réseau) découpe chaque étape en actions, reprend les réglages écrits dans la recette, puis complète avec des repères Vorwerk (2021 et 2023) quand l'action, l'aliment et le poids correspondent, dans les limites du manuel TM7 (2025). Les sources sont citées en tête du fichier. Chaque valeur garde sa provenance (`TmOrigin` : recette, suggestion, suggestion IA, saisi). Sans correspondance, la valeur reste vide. `ThermomixStep.problems` refuse les réglages hors limites du mode manuel.

`lib/features/thermomix/` est l'écran de relecture. L'enregistrement crée une recette séparée (nouveaux identifiants, étiquette « Thermomix ») ; les réglages sont écrits dans le texte de l'étape, donc sans changement de la base ni de la synchronisation.

## Assistant Claude

`lib/import/ai/claude.dart` appelle l'API Messages en HTTP (pas de SDK Anthropic officiel pour Dart), modèle `claude-haiku-5-5`, effort `low`, réponses en JSON imposé. Clé dans le coffre système (`claude.apiKey`), jamais dans la base, les sauvegardes, les journaux ou les erreurs.

`ClaudeBudget` réserve le coût maximal avant l'envoi (taille de la requête en octets, qui majore les tokens, plus `max_tokens`), puis le remplace par l'usage renvoyé. Erreur HTTP : rien n'est compté. Réponse perdue : la réservation reste comptée. Réglages `claude.*` locaux, non synchronisés.

## Synchronisation

- Chaque appareil expose `/mijote/info`, `/mijote/pair`, `/mijote/rpc` sur le port 47862.
- Appairage : code de 8 caractères affiché 3 minutes, 5 essais maximum ; clé PBKDF2 → échange chiffré de deux moitiés aléatoires → secret partagé.
- Échanges : manifeste `id → hlc` comparé des deux côtés, envoi/réception des seules différences, photos manquantes, puis mémorisation du point de synchronisation.
- Conflits : dernier écrivain gagnant (HLC) ; en cas de modifications concurrentes d'une recette, l'autre version est conservée dans `sync_conflicts` pour décision.
- Déclenchement : au démarrage, à la découverte d'un pair, 4 s après une modification, toutes les 2 min, au retour au premier plan.

### Par Google Drive

`lib/data/drive/`, sans serveur : l'application appelle l'API Drive, dans le dossier `appDataFolder`.
- Chaque appareil n'écrit que son fichier `appareil-<id>.json` (toutes ses entités) et lit ceux des autres : pas d'écriture concurrente. Photos : `photo-<empreinte>`, envoyées avant les données qui les citent.
- `seen` note, pour chaque autre appareil, le plus grand HLC lu. C'est ce qui distingue un vrai conflit d'une version pas encore relue. La fusion est celle de la synchronisation locale.
- Connexion sur ordinateur : OAuth avec PKCE et retour sur 127.0.0.1. Le compte est dans le coffre du système, et passe à l'iPhone par le fragment `#lien=` du QR code, que le navigateur n'envoie pas au site.

## Page web

Même application, compilée par `flutter build web`.
- Ce qui ne se compile pas dans un navigateur est remplacé par import conditionnel : `data/db/open_web.dart` (SQLite en WebAssembly) et `import/media/whisper_stub.dart`. Les photos vont dans une table de la base (`web_image_store.dart`).
- `web/sqlite3.wasm` et `web/drift_worker.js` viennent des versions publiées de `sqlite3.dart` et `drift` ; les remplacer quand ces paquets changent de version dans `pubspec.lock`.
- `web/index.html` affiche d'abord l'aide « écran d'accueil » : sur iPhone, l'icône et Safari n'ont pas les mêmes données, le lien doit donc arriver par l'icône. `web/sw.js` garde la page pour l'ouvrir sans connexion.
- Import d'un lien : la page crée une fiche provisoire, complétée par l'ordinateur (`import/pending_import.dart`).

## Tests

`flutter test` couvre : analyse des quantités, ingrédients et légendes ; agrégation des courses ; rayons ; doublons ; recherche par ingrédients et en langage naturel ; HLC ; aller-retour de la base ; appairage et synchronisation bidirectionnelle entre deux appareils simulés (photos, suppressions, conflits, mauvais code) ; sauvegarde puis restauration sur un nouvel appareil ; synchronisation par un faux Google Drive (conflits, photos, imports demandés depuis l'iPhone).
