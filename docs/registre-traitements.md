# Registre des traitements – Persona

Article 30 du RGPD. Mis à jour le 05/11/2026.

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
| Rôle (user/admin) | Contrôle d'accès | Idem | `users` |
| Format, nombre d'articles, consignes, sources bloquées | Adapter la newsletter aux retours de l'utilisateur | Idem | `users` |
| Contenu de la dernière newsletter (titres, liens, résumés) | Permettre de la commenter (« le 3e article ») | Remplacé à chaque envoi | `users.last_newsletter` |
| Dates de consentement, création, dernier envoi, désabonnement | Preuve du consentement, un seul envoi par jour, durée de conservation | Idem | `users` |
| Code de connexion (haché bcrypt) | Authentification sans mot de passe | 10 min, supprimé la nuit suivante | `login_otp` |
| Identifiant de session de chat | Rester connecté | 12 h, supprimé la nuit suivante | `sessions` |
| Compteur de messages par session | Limiter les abus (30 messages/heure) | 1 jour | `chat_rate` |
| Historique de conversation | Contexte de l'agent | 10 derniers messages, en mémoire n8n | n8n |

Aucune donnée sensible (art. 9) n'est collectée.

## Destinataires et sous-traitants

| Destinataire | Données reçues | Rôle |
| --- | --- | --- |
| Équipe Persona (admins) | Statistiques agrégées uniquement via l'agent ; base complète pour la maintenance | Responsable |
| Google (Gemini API) | Messages du chat, centres d'intérêt, consignes, articles, résultats des outils (dont l'email) | Sous-traitant IA, hors UE |
| Fournisseur SMTP | Email du destinataire, contenu du mail | Sous-traitant d'envoi |

Transfert hors UE : Gemini (Google, États-Unis). À encadrer par les clauses contractuelles types de Google Cloud et le Data Privacy Framework, à mentionner dans la politique de confidentialité (fait).

## Droits des personnes

| Droit | Comment l'exercer | Implémentation |
| --- | --- | --- |
| Information | « confidentialité » dans le chat, message de consentement | Nœud *Politique de confidentialité*, prompt de l'agent |
| Accès (art. 15) | « mes données » | Outil *Voir mon profil* |
| Portabilité (art. 20) | « exporter mes données » | Workflow `data export` : fichier JSON par mail |
| Opposition / retrait du consentement | « me désabonner », pied de chaque newsletter | Outil *Se désabonner* |
| Effacement (art. 17) | « supprimer mes données » | Outil *Supprimer mes données* (compte, sessions, codes) |
| Rectification (art. 16) | Demander à l'agent de modifier sujets, heure, fuseau | Outils *Modifier …* |

## Mesures de sécurité

- Pas de mot de passe ; codes à usage unique hachés (bcrypt), 10 min, 5 essais, 3 codes max par 10 min.
- Chaque outil de l'agent utilise le `user_id` de la session côté serveur, jamais une valeur fournie par le LLM.
- Rôle admin vérifié dans les requêtes SQL.
- Limite de 30 messages par heure et par session.
- Base PostgreSQL et n8n exposés uniquement sur `127.0.0.1`, secrets dans `.env` (hors git).
- Nettoyage automatique chaque nuit ; suppression des comptes désabonnés depuis 6 mois, avec mail de prévenance un mois avant.
- Alerte par mail en cas d'échec d'un workflow.
