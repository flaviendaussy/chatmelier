/// Le serveur rend mille lignes au plus par demande (`max_rows`), sans dire qu'il en reste : une cave de 1 200 vins
/// perdait les 200 plus anciens (24/12, l'import lit maintenant des listes entières).
///
/// [page] demande les lignes de `de` à `a`, comprises, dans un ordre qui ne change pas d'une page à l'autre.
Future<List<Map<String, dynamic>>> toutesLesLignes(
  Future<List<Map<String, dynamic>>> Function(int de, int a) page, {
  int parPage = 1000,
}) async {
  final toutes = <Map<String, dynamic>>[];
  while (true) {
    final lues = await page(toutes.length, toutes.length + parPage - 1);
    toutes.addAll(lues);
    if (lues.length < parPage) return toutes;
  }
}
