import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app_data.dart';
import 'app_repo.dart';
import 'catalog.dart';

// Roometry's Supabase connection: accounts, saved rooms and settings.
// The same project serves the React app; its tables are described in the React repo's
// supabase/schema.sql, and its security rules let each account read and change only its own rooms.
class CloudCfg {
  static const url = 'https://qzalymbbrssvmjnclluf.supabase.co';
  static const key = 'sb_publishable_Gd9T27b2q7D0sa0Rht5NzA_aMgdgc5t'; // public key; the database rules protect the data

  static Future<void> start() => Supabase.initialize(url: url, publishableKey: key);
}

SupabaseClient get _db => Supabase.instance.client;

UserData _toUser(User u) {
  final name = u.userMetadata?['username'] as String?;
  final email = u.email ?? '';
  return UserData(id: u.id, email: email, name: (name == null || name.isEmpty) ? email.split('@').first : name);
}

// A message people can act on, in place of the server's wording.
String plainError(Object e) {
  final m = e is AuthException ? e.message : (e is PostgrestException ? e.message : '$e');
  final low = m.toLowerCase();
  if (low.contains('invalid login credentials')) return 'Wrong email or password.';
  if (low.contains('email not confirmed')) return 'Confirm your email first: open the link we sent you, then sign in.';
  if (low.contains('already registered')) return 'That email already has an account. Sign in instead.';
  if (low.contains('failed to fetch') || low.contains('socketexception') || low.contains('clientexception')) {
    return 'Could not reach the server. Check your connection.';
  }
  return m;
}

class AuthCloud implements AuthRepo {
  @override
  Future<UserData?> curUser() async {
    final u = _db.auth.currentUser;
    return u == null ? null : _toUser(u);
  }

  @override
  Future<UserData> signIn(String email, String pass) async {
    final res = await _db.auth.signInWithPassword(email: email, password: pass);
    return _toUser(res.user!);
  }

  @override
  Future<UserData?> signUp(String email, String pass, String name) async {
    // The confirmation email links back to the site the person signed up on.
    final back = kIsWeb ? '${Uri.base.origin}${Uri.base.path}' : null;
    final res = await _db.auth.signUp(email: email, password: pass, data: {'username': name}, emailRedirectTo: back);
    return res.session == null ? null : _toUser(res.user!); // null: Supabase wants the email confirmed first
  }

  @override
  Future<void> signOut() => _db.auth.signOut();
}

class RoomCloud implements RoomRepo {
  static const _cols = '*, placed_stickers(*)';

  // Every column is written, so a field set back to empty is cleared in the database too.
  Map<String, dynamic> _row(RoomData r) => {
        'id': r.id,
        'user_id': r.userId,
        'studio_id': r.studioId,
        'title': r.title,
        'room_w_cm': r.roomW,
        'room_d_cm': r.roomD,
        'ceil_h_cm': r.ceilH,
        'budget_limit': r.budgetCap,
        'is_public': r.isPublic,
        'cloned_from_room_id': null, // the room it came from may be someone else's, or gone
        'updated_at': r.savedAt.toUtc().toIso8601String(),
        'spaces': r.spaces?.map((s) => s.toMap()).toList(),
        'openings': r.openings?.map((o) => o.toMap()).toList(),
        'base': r.base,
      };

  List<RoomData> _rooms(List<Map<String, dynamic>> rows) => [for (final m in rows) RoomData.fromMap(m)];

  @override
  Future<List<RoomData>> pullRooms(String userId) async {
    final rows = await _db.from('saved_rooms').select(_cols).eq('user_id', userId).order('updated_at', ascending: false);
    return _rooms(rows);
  }

  @override
  Future<List<RoomData>> pullPublic() async {
    final lookbooks = (await Catalog.load()).lookbooks;
    try {
      final rows = await _db.from('saved_rooms').select(_cols).eq('is_public', true).order('updated_at', ascending: false);
      return [..._rooms(rows), ...lookbooks];
    } catch (_) {
      return lookbooks; // the built-in lookbooks still show without a connection
    }
  }

  @override
  Future<RoomData> pushRoom(RoomData room) async {
    final next = room.copyWith(savedAt: DateTime.now());
    await _db.from('saved_rooms').upsert(_row(next));
    await _db.from('placed_stickers').delete().eq('room_id', next.id);
    if (next.stickers.isNotEmpty) {
      await _db.from('placed_stickers').insert([
        for (final s in next.stickers) {...s.toMap(), 'room_id': next.id},
      ]);
    }
    return next;
  }

  @override
  Future<void> dropRoom(String roomId) => _db.from('saved_rooms').delete().eq('id', roomId);
}

class PrefCloud implements PrefRepo {
  @override
  Future<PrefData> pullPrefs() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return const PrefData();
    final row = await _db.from('user_preferences').select('preferences').eq('user_id', uid).maybeSingle();
    final p = row?['preferences'];
    return p is Map ? PrefData.fromMap(Map<String, dynamic>.from(p)) : const PrefData();
  }

  @override
  Future<void> pushPrefs(PrefData prefs) async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return;
    await _db.from('user_preferences').upsert({'user_id': uid, 'preferences': prefs.toMap()});
  }
}
