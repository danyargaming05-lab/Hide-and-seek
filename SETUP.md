# Get your APK

## A. Download the APK
Open the "Actions" tab, open the newest green "Build APK" run, download `hide-and-seek-apk`,
unzip it and install the APK.

Before adding keys, the app opens with a "Preview forest" button.

## B. Turn on Google sign-in and online play
1. console.firebase.google.com: create a project.
2. Authentication > Sign-in method: enable **Google** only.
3. Realtime Database: create it, open "Rules", paste `database.rules.json`, publish.
4. Project settings > General: copy the **Web API Key** (if it is missing, add a Web app first).
5. console.cloud.google.com, same project > APIs & Services > Credentials > Create credentials >
   OAuth client ID > type **TVs and Limited Input devices**. Copy the client ID and secret.
6. Edit `config.json` on GitHub with those values and the database URL. The build runs again.

While the OAuth consent screen is in "Testing", only the test users you add there can sign in.

## How to play
One player creates a room and shares the 4-letter code. With 2 or more players, the host taps "Start round".
The seeker waits 30 s, then has 180 s to find everyone (get close, face them, tap TAG).
