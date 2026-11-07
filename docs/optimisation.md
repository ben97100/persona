# Optimisation du temps et des tokens

Mesures faites le 06/11/2026 sur les vrais flux du jour (20 flux, 516 articles lus, 62 retenus).
Tokens estimés à 4 caractères par token.

## 1. Ne rien faire quand personne n'attend de newsletter

Le workflow `newsletter` tourne chaque minute pour envoyer à l'heure exacte, mais il commence par une
requête SQL qui compte les destinataires. S'il n'y en a aucun, il s'arrête : aucun flux RSS lu, aucun appel à Gemini.

| | Avant | Maintenant |
| --- | --- | --- |
| Précision de l'heure d'envoi | jusqu'à 30 min de retard | ~1 min |
| Lectures RSS par jour | 48 passages × 4 flux = 192, même sans destinataire | 20 flux × nombre d'heures d'envoi distinctes |
| Coût d'un passage sans destinataire | 4 requêtes HTTP | 1 requête SQL |

## 2. Lire les flux une seule fois pour tous les utilisateurs

Les flux sont lus et triés une fois par passage, puis partagés entre tous les destinataires. Le coût RSS ne
dépend pas du nombre d'abonnés.

## 3. Envoyer à Gemini seulement les articles utiles

Avant, chaque utilisateur recevait la même liste de 60 articles, avec leurs URL. Maintenant :

- 6 articles maximum par catégorie (les plus récents) ;
- les articles des **sources bloquées** par l'utilisateur sont retirés ;
- si ses centres d'intérêt correspondent à des catégories (y compris via des synonymes : « foot » → sport,
  « IA » → tech, « séries » → cinéma), seules ces catégories et l'actualité générale sont proposées ;
- chaque article est désigné par un **numéro** au lieu de son URL : Gemini répond par numéros.

| Profil | Articles proposés | Tokens d'entrée (articles) |
| --- | --- | --- |
| Avant (tout le monde) | 60 | ≈ 6 150 |
| « foot » | 12 / 62 | ≈ 980 (**−84 %**) |
| « jeux vidéo » | 12 / 62 | ≈ 950 (**−85 %**) |
| « IA, climat » | 17 / 62 | ≈ 1 390 (**−77 %**) |
| « tech, sport » | 18 / 62 | ≈ 1 460 (**−76 %**) |
| sujet inconnu ou aucun | 62 / 62 | ≈ 4 810 (−22 %) |

## 4. Une réponse courte et structurée

Gemini renvoie un petit JSON (`titre`, `intro`, puis `id` et `resume` pour 5 articles) au lieu d'un email HTML
complet. La mise en page, les images, les liens et le recoupement des sources sont faits en JavaScript, sans
tokens. Résultat : une sortie environ deux fois plus courte, et des liens qui ne peuvent pas être inventés.

## 5. Recoupement sans appel supplémentaire

Le recoupement compare les titres des articles du jour entre sources différentes (mots communs).
Il ne coûte aucun appel à Gemini. Sur les 63 articles testés, 6 sont confirmés par une autre source,
et l'un d'eux a fait ressortir un écart de chiffres entre deux médias (29 blessés contre 16).

## Pistes suivantes

- Regrouper les utilisateurs qui ont exactement les mêmes sujets et le même format : un seul appel à Gemini pour le groupe.
- Mettre en cache le résumé d'un article déjà résumé pour un autre utilisateur le même jour.
