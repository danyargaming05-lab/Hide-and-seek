# Get your APK

## A. Download the APK
Open the repository's "Releases" page and download `hide_seek.apk`.

## B. Turn on Google sign-in and online play
1. console.firebase.google.com: create a project.
2. Authentication > Sign-in method: enable **Google** only.
3. Realtime Database: create it, open "Rules", paste `database.rules.json`, publish.
4. Project settings > General: copy the **Web API Key** (if it is missing, add a Web app first).
5. console.cloud.google.com, same project > APIs & Services > Credentials > Create credentials >
   OAuth client ID > type **TVs and Limited Input devices**. Copy the client ID and secret.
6. Edit `config.json` on GitHub with those values and the database URL. The build runs again.

7. So that anyone can sign in, open "OAuth consent screen" and publish the app (move it out of "Testing").

## How to play
- **Play online** joins an open game, or starts one.
- **Party with friends**: share your friend code, add friends, then tap "Invite". Or share the 4-letter party code.
- With 2 or more players, the host taps "Start round". The seeker waits 30 s, then has 180 s to find everyone.
