# FitCoach AI preorder page

A public landing page that collects early-access reservations from **gyms** (founding gym program) and **individual members**. Reservations are saved to the `preorders` collection in the existing `fitcoach-gym` Firebase project. No payment is taken.

## Go live (about 15 minutes)

1. **Register a web app** in Firebase console → Project settings → Your apps → Add app → Web. Copy `apiKey` and `appId` into `public/firebase-config.js`.
2. **Add the Firestore rule.** Open Firestore → Rules, paste the `match /preorders/{id}` block from `preorders.rules` inside the existing `match /databases/{database}/documents { … }`, and publish. Do not deploy `preorders.rules` as a whole file; it would replace the app's current rules.
3. **Deploy hosting** from this folder:
   ```powershell
   cd web/preorder
   firebase deploy --only hosting --project fitcoach-gym
   ```
   The page is served at `https://fitcoach-gym.web.app`. Connect a custom domain under Hosting when you have one.
4. **Before sharing publicly**, add a link to a privacy policy in the footer, and turn on App Check (reCAPTCHA) if spam appears.

Preview locally: `cd web/preorder/public` then `python -m http.server 8080` and open http://localhost:8080. Until step 1 is done it runs in preview mode and saves nothing.

## Links to share

| Audience | Link |
|---|---|
| Gym owners | `https://fitcoach-gym.web.app/?src=<channel>` |
| Members | `https://fitcoach-gym.web.app/?for=members&src=<channel>` |

`src` tags where a sign-up came from (e.g. `instagram`, `walkin`, `email`, `gymname-poster`) so channels can be compared.

## Reading results

```powershell
cd backend
python -m scripts.export_preorders
```

Prints a demand summary (who would pay, feature demand, gyms named by members) and writes `preorders.csv`. The CSV holds personal data and is git-ignored.
