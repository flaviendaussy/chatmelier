import 'package:chatmelier/features/auth/domain/taste_profile.dart';
import 'package:chatmelier/features/friends/data/friends_repository.dart';
import 'package:chatmelier/features/friends/domain/friend.dart';
import 'package:flutter_test/flutter_test.dart';

/// Retour du 07/12 : « ça me propose de partager ma cave avec Caro... mais c'est déjà fait ! »
/// `cellarAccessRole` dit mon accès à SA cave ; le bouton doit lire son accès à MA cave.
void main() {
  test('le rôle de chacun dans mes caves : le plus large, moi exclu', () {
    final roles = FriendsRepository.rolesDesMembres([
      {'user_id': 'moi', 'role': 'admin'},
      {'user_id': 'caro', 'role': 'viewer'},
      {'user_id': 'caro', 'role': 'editor'},
      {'user_id': 'paul', 'role': 'viewer'},
      {'user_id': '', 'role': 'viewer'},
    ], moi: 'moi');
    expect(roles, {'caro': 'editor', 'paul': 'viewer'});
  });

  test('Caro a accès à ma cave sans que j\'aie accès à la sienne', () {
    const caro = Friend(
      id: 'f',
      friendUserId: 'caro',
      displayName: 'Caro',
      username: 'caro',
      tasteProfile: TasteProfile(id: 'caro', name: 'Caro'),
      roleDansMaCave: 'editor',
    );
    expect(caro.aAccesAMaCave, isTrue);
    expect(caro.hasCellarAccess, isFalse, reason: 'sa cave à elle ne m\'est pas ouverte');
    final relue = Friend.fromJson(caro.toJson());
    expect(relue.roleDansMaCave, 'editor', reason: 'le cache hors ligne garde le partage');
    expect(caro.copyWith(roleDansMaCave: 'none').aAccesAMaCave, isFalse);
  });
}
