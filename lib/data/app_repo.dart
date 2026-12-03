import 'app_data.dart';
import 'catalog.dart';

abstract class AuthRepo { // accounts (Supabase Auth in the app)
  Future<UserData?> curUser(); // null when nobody is signed in
  Future<UserData> signIn(String email, String pass);
  Future<UserData?> signUp(String email, String pass, String name); // null until the email is confirmed
  Future<void> signOut();
}

abstract class ItemRepo { // static studio templates & furniture catalog contract
  Future<List<StudioRef>> pullStudios();
  Future<List<ItemData>> pullItems();
}

abstract class RoomRepo { // room persistence & public lookbook feed contract
  Future<List<RoomData>> pullRooms(String userId);
  Future<List<RoomData>> pullPublic();
  Future<RoomData> pushRoom(RoomData room);
  Future<void> dropRoom(String roomId);
}

abstract class PrefRepo { // the signed-in account's planner settings
  Future<PrefData> pullPrefs();
  Future<void> pushPrefs(PrefData prefs);
}

class ItemDisk implements ItemRepo { // serves the bundled catalog until supabase tables exist
  @override
  Future<List<StudioRef>> pullStudios() async {
    // TODO(db): select studios from supabase
    return (await Catalog.load()).studios;
  }

  @override
  Future<List<ItemData>> pullItems() async {
    // TODO(db): select catalog_items joined with store_listings
    return (await Catalog.load()).items;
  }
}
