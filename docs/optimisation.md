# Optimisation du temps et des ressources

Mesures faites le 09/11/2026 sur un portable sans GPU (Intel i7-1355U, 16 Go de RAM),
avec les vrais flux du jour. Le LLM tourne en local : il n'y a pas de facture de tokens, mais chaque
token coûte du **temps de calcul**. Toutes les optimisations visent donc le temps de réponse.

## 1. Ne rien faire quand personne n'attend de newsletter

Le workflow `newsletter` tourne chaque minute pour envoyer à l'heure exacte. Il commence par une requête
SQL qui compte les destinataires : s'il n'y en a aucun, il s'arrête.

| | Sans ce contrôle | Avec |
| --- | --- | --- |
| Précision de l'heure d'envoi | — | ~1 min |
| Coût d'un passage sans destinataire | 20 flux RSS lus + tri | 1 requête SQL |

## 2. Lire les flux une seule fois pour tous les utilisateurs

Les flux sont lus et triés une fois par passage, puis la même liste sert à tous les destinataires
du moment. Le coût RSS ne dépend pas du nombre d'abonnés.

## 3. Limiter le texte envoyé au LLM

Chaîne de nœuds no-code, mesurée sur un passage réel :

| Étape | Nœud | Articles |
| --- | --- | --- |
| Lecture des 20 flux | RSS Read | 512 |
| Moins de 24 h | Filter | 200 |
| Sans doublons | Remove Duplicates | 178 |
| Les plus récents | Sort + Limit | **30** |

Chaque article est réduit à son titre, sa source, sa catégorie et un extrait de 200 caractères.
Le LLM reçoit donc une liste de taille fixe, quel que soit le nombre de flux.

## 4. Choix du modèle

Tests faits sur la même machine, avec la même phrase (« je veux une newsletter sur l'économie à 14h37 »)
et les outils de l'agent :

| Modèle | Vitesse | Appel d'outil | Verdict |
| --- | --- | --- | --- |
| `qwen3:4b` (mode « thinking ») | 6 à 11 tokens/s, 30 à 90 s par réponse | ✅ | Trop lent |
| `qwen3:1.7b` | plus rapide | ⚠️ arguments mal formés (objet au lieu de texte) | Peu fiable |
| `granite3.1-moe:3b` | 34 tokens/s | ❌ n'appelle jamais l'outil, invente la réponse | Rejeté |
| **`qwen3:4b-instruct-2507`** | **~15 s au 1er appel, ~3 s ensuite** | ✅ | **Retenu** |

La version « instruct » n'a pas de phase de réflexion cachée : elle répond directement.

## 5. Réglages d'Ollama

| Réglage | Valeur | Effet |
| --- | --- | --- |
| `OLLAMA_KEEP_ALIVE` | `-1` | Le modèle reste en mémoire : plus de rechargement entre deux messages. |
| Number of CPU Threads | `8` | Ollama utilisait 2 cœurs sur 12 par défaut. |
| Max Tokens to Generate | 400 (chat), 1500 (newsletter) | Empêche une réponse de partir en boucle (vu : 4 600 tokens d'un coup). |
| Repetition Penalty | `1.15` | Limite les répétitions. |
| Temperature | `0.1` (chat), `0.2` (newsletter) | Réponses plus stables, appels d'outils plus réguliers. |

## 6. Alléger l'agent

- Le message système a été réduit d'environ 2 600 à moins de 1 000 tokens : la politique de
  confidentialité complète est affichée par un nœud fixe, pas récitée par le LLM.
- L'agent n'a plus que **9 outils** (16 au départ) : moins de texte à lire et moins d'erreurs de choix.
- Le désabonnement et la suppression ne passent plus par le LLM : réponse immédiate.

## Pistes suivantes

- Réserver quelques articles par catégorie suivie, pour qu'un sujet rare soit toujours représenté.
- Regrouper les utilisateurs qui ont exactement les mêmes sujets : un seul appel au LLM pour le groupe.
- Sur un serveur avec GPU, la rédaction passerait de dizaines de secondes à quelques secondes.
