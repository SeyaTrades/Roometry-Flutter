# Roometry (Flutter)

[Open the Flutter room planner](https://roometry-flutter.vercel.app) · [React Native version](https://github.com/SeyaTrades/Roometry-React)

Will a sofa fit next to your table? Pick a room in **Studio**, tap a piece of furniture, and drag it into place. Switch from **Top Plan** to **Wall** to see how it looks from the side. The total at the top uses sample prices in pesos. The catalog has the same 100 pieces, pictures and store links as the React Native app (`assets/catalog.json`).

To change the shape of the room, tap **Floor Plan** in Studio. Drag a wall to move all of it, or drag one of its dots to move just that part and make an L, T, U or stepped room. **Add Attached Space** hangs another room off any outside wall, with a door in the shared wall if you want one, and **Add Window**, **Add Door** and **Add Opening** put them on the wall you tapped. **Reset Studio** puts the room back to its original shape and removes all furniture, after asking you first. Windows and doors show in both the Top Plan and the Wall views. Drag a piece of furniture onto a table or shelf and it stacks on top and travels with it; pieces that would hit each other or the ceiling stay where they were.

If you want a room to start with, open **Discover → Lookbooks** and tap **Remix** on one you like. To keep your layout, open **Account**, tap **Use demo account**, then go back to **Studio** and tap **Save**. Your saved rooms stay in the browser or on the device where you made them.

## Run it on your computer

This version uses Flutter and Dart (Flutter 3.47 or later). In this folder, run:

```sh
flutter pub get
flutter run -d chrome
```

Run `flutter test` to check the floor plans, doors and windows, furniture stacking and placement, and the catalog.

## Update the website

The website runs on Vercel from this repo. `vercel.json` tells Vercel to download Flutter, run `flutter build web --release` and publish `build/web`, so every push to `main` updates the site. To set it up, import this repo at [vercel.com/new](https://vercel.com/new) and keep the settings it reads from `vercel.json`.
