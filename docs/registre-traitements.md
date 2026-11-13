# Registre des traitements – Persona

Article 30 du RGPD. Mis à jour le 09/11/2026.

| | |
| --- | --- |
| **Responsable du traitement** | Équipe Persona (projet Epitech B-AIA-300) |
| **Contact** | adresse définie dans `SENDER_EMAIL` |
| **Traitement** | Envoi d'une newsletter personnalisée générée par IA |
| **Finalité** | Envoyer chaque jour à l'utilisateur un résumé des actualités correspondant à ses centres d'intérêt |
| **Base légale** | Consentement (art. 6.1.a), recueilli dans le chat avant tout stockage et horodaté (`consent_at`) |
| **Personnes concernées** | Utilisateurs inscrits via le chat |

## Données traitées

| Donnée | Pourquoi | Durée de conservation | Où |
| --- | --- | --- | --- |
| Email | Identifier le compte, envoyer codes et newsletters | Jusqu'à la suppression du compte (6 mois après le désabonnement au plus tard) | `users` |
| Centres d'intérêt, heure, fuseau | Personnaliser le contenu et l'heure d'envoi | Idem | `users` |
| Consignes, sources bloquées | Adapter la newsletter aux retours de l'utilisateur | Idem | `users` |
| Rôle (user/admin) | Contrôle d'accès | Idem | `users` |
| Dates de consentement, création, dernier envoi, désabonnement | Preuve du consentement, un seul envoi par jour, durée de conservation | Idem | `users` |
| Code de connexion (haché bcrypt) | Authentification sans mot de passe | 10 min, supprimé la nuit suivante | `login_otp` |
| Identifiant de session de chat | Rester connecté | 12 h, supprimé la nuit suivante | `sessions` |
| Compteur de messages par session | Limiter les abus (30 messages/heure) | 1 jour | `chat_rate` |
| Historique de conversation | Contexte de l'agent | 10 derniers messages, en mémoire n8n, perdu au redémarrage | n8n |

Aucune donnée sensible (art. 9) n'est collectée. Le contenu des newsletters envoyées n'est pas conservé.

## Destinataires et sous-traitants

| Destinataire | Données reçues | Rôle |
| --- | --- | --- |
| Équipe Persona | Base complète, pour la maintenance uniquement | Responsable |
| LLM local (Ollama, sur nos serveurs) | Messages du chat, centres d'intérêt, consignes, articles | Traitement interne, **aucun sous-traitant IA** |
| Fournisseur SMTP | Email du destinataire, contenu du mail | Sous-traitant d'envoi |

**Transfert hors UE** : aucun pour l'IA, puisque le modèle tourne sur nos serveurs. Le seul sous-traitant
est le fournisseur SMTP : en choisir un hébergé dans l'UE, ou encadré par des clauses contractuelles types,
pour un déploiement européen.

## Droits des personnes

| Droit | Comment l'exercer | Implémentation |
| --- | --- | --- |
| Information | « confidentialité », message de consentement | Nœud *Politique de confidentialité* |
| Accès (art. 15) | « mes données » | Outil *Voir mon profil* |
| Rectification (art. 16) | Demander à l'agent de changer sujets, heure, fuseau | Outils *Modifier …* |
| Effacement (art. 17) | « supprimer mes données », puis confirmation | Branche *Commande RGPD ?* → requête SQL fixe (compte, sessions, codes) |
| Portabilité (art. 20) | « exporter mes données » | Workflow `data export` : fichier JSON envoyé à l'adresse du compte |
| Opposition / retrait du consentement | « me désabonner », rappel dans chaque newsletter | Branche *Commande RGPD ?* → requête SQL fixe |

L'effacement et le désabonnement ne passent pas par le LLM : le message de réussite n'est affiché
que si la base confirme la modification.

## Mesures de sécurité

- Pas de mot de passe ; codes à usage unique générés par PostgreSQL (`gen_random_bytes`), hachés
  (bcrypt), 10 min, 5 essais, 3 codes maximum par email et par 10 min.
- Chaque outil de l'agent utilise le `user_id` de la session côté serveur, jamais une valeur du LLM.
- Requêtes SQL paramétrées partout.
- Limite de 30 messages par heure et par session.
- PostgreSQL, n8n et Ollama exposés uniquement sur `127.0.0.1` ; secrets dans `.env` et `n8n/data`, hors git.
- Nettoyage automatique chaque nuit ; suppression des comptes désabonnés depuis 6 mois, avec mail
  de prévenance un mois avant.
- Alerte par mail en cas d'échec d'un workflow.
