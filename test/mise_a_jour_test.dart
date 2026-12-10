import 'package:flutter_test/flutter_test.dart';
import 'package:liste_de_courses/donnees/mise_a_jour.dart';

void main() {
  test('mise à jour : seule une version clôturée plus récente est proposée (29/11/2026)', () {
    expect(MiseAJour.versionPlusRecente('1.0.1', '1.0.0'), isTrue);
    expect(MiseAJour.versionPlusRecente('1.1.0', '1.0.9'), isTrue);
    expect(MiseAJour.versionPlusRecente('1.0.0', '1.0.0'), isFalse, reason: 'essai de même version : rien');
    expect(MiseAJour.versionPlusRecente('1.0.0', '1.0.1'), isFalse, reason: 'pas de retour en arrière');
    expect(MiseAJour.versionPlusRecente('1.0.0', 'essai'), isTrue);
    expect(MiseAJour.versionPlusRecente('1.0.0+8', '0.7.0'), isTrue);
  });
}
