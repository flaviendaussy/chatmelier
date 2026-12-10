import 'package:chatmelier/features/cellar/domain/terroir_geo_data.dart';
import 'package:flutter_test/flutter_test.dart';

/// 02/12, devant un Bierzo : « pourquoi c'est pas dans notre atlas ? ». L'atlas n'avait que quatre appellations
/// espagnoles, et les accents espagnols (ñ, í, ó) devenaient des espaces.
void main() {
  String? id({String region = '', String? sub, String? app, String? nom, String? producteur}) => TerroirGeoResolver.trouver(
        country: 'Spain',
        region: region,
        subRegion: sub,
        appellation: app,
        wineName: nom,
        producer: producteur,
      )?.id;

  test('le Bierzo de la capture, tel que l\'étiquette le donnait', () {
    expect(id(region: 'Castilla y León', sub: 'Bierzo', nom: 'La Clave'), 'spain_bierzo');
    expect(id(region: 'Bierzo'), 'spain_bierzo');
  });

  test('les accents espagnols se lisent', () {
    expect(TerroirGeoResolver.normalize('Rías Baixas'), 'rias baixas');
    expect(TerroirGeoResolver.normalize('Peñafiel'), 'penafiel');
    expect(id(app: 'Rías Baixas'), 'spain_rias_baixas');
    expect(id(region: 'Sierra de Gredos', nom: 'La Bruja de Rozas'), 'spain_gredos');
    expect(id(app: 'Méntrida'), 'spain_gredos');
  });

  test('Toro, jamais par un nom qui contient « toro »', () {
    expect(id(app: 'Toro'), 'spain_toro');
    expect(id(app: 'DO Toro'), 'spain_toro');
    expect(id(app: 'Utiel-Requena', nom: 'Toro Loco'), isNull);
  });

  test('les autres', () {
    expect(id(app: 'Ribeira Sacra'), 'spain_ribeira_sacra');
    expect(id(app: 'Valdeorras'), 'spain_valdeorras');
    expect(id(app: 'Rueda'), 'spain_rueda');
    expect(id(app: 'Jerez-Xérès-Sherry'), 'spain_jerez');
    expect(id(app: 'Cava'), 'spain_penedes_cava');
    expect(id(app: 'Navarra'), 'spain_navarra');
    expect(id(app: 'Tenerife'), 'spain_canarias');
    expect(id(app: 'Getariako Txakolina'), 'spain_txakoli');
    expect(id(app: 'Rioja'), 'spain_rioja', reason: 'les fiches d\'avant ne bougent pas');
    expect(id(app: 'Ribera del Duero'), 'spain_ribera_del_duero');
  });
}
