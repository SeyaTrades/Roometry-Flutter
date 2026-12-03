# Roometry (Flutter)

[Open the Flutter room planner](https://seyatrades.github.io/Roometry-Flutter/) · [React Native version](https://github.com/SeyaTrades/Roometry-React)

Will a sofa fit next to your table? Pick a room in **Studio**, tap a piece of furniture, and drag it into place. Switch from **Top Plan** to **Wall** to see how it looks from the side. The total at the top uses sample prices in pesos. The catalog has the same 100 pieces, pictures and store links as the React Native app (`assets/catalog.json`).

To change the shape of the room, tap **Floor Plan** in Studio. Drag a wall to move all of it, or drag one of its dots to move just that part and make an L, T, U or stepped room. **Add Attached Space** hangs another room off any outside wall, with a door in the shared wall if you want one, and **Add Window**, **Add Door** and **Add Opening** put them on the wall you tapped. **Reset Floor Plan** puts the room back to its original shape after asking you first; furniture standing in the parts that are removed is deleted, and the rest stays where it is. Windows and doors show in both the Top Plan and the Wall views. Drag a piece of furniture onto a table or shelf and it stacks on top and travels with it; pieces that would hit each other or the ceiling stay where they were.

Roometry opens on a sign-in page. Create an account with a display name, email and password, then sign in to reach **Studio**. If you want a room to start with, open **Discover → Lookbooks** and tap **Remix** on one you like. Tap **Save** in Studio to keep your layout. Rooms and settings are saved to your account in a Supabase database, so they open on any device and in both the React and Flutter versions, and other accounts can't see them unless you mark a room as public.

