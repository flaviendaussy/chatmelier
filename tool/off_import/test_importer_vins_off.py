import sys
import pathlib
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import importer_vins_off as off  # noqa: E402


class TestImporterVinsOff(unittest.TestCase):
    def test_valider_ean(self) -> None:
        # EAN-13 réels valides
        self.assertTrue(off.valider_ean("3262151637758"))  # Mouton Cadet
        self.assertTrue(off.valider_ean("8410302107697"))  # Campo Viejo Rioja Reserva
        self.assertTrue(off.valider_ean("3536650601009"))  # E. Guigal Gigondas
        self.assertTrue(off.valider_ean("11118770"))  # EAN-8 Real Tesoro valide (clé GS1 = 0)
        # Codes invalides / factices
        self.assertFalse(off.valider_ean("11118771"))  # mauvais chiffre de contrôle EAN-8
        self.assertFalse(off.valider_ean("00000000"))
        self.assertFalse(off.valider_ean("12345678"))
        self.assertFalse(off.valider_ean("3262151637759"))  # mauvais chiffre de contrôle
        self.assertFalse(off.valider_ean("abc"))
        self.assertFalse(off.valider_ean("12345"))

    def test_rejette_bruit_reel_off(self) -> None:
        bruits = [
            # Confiture
            {
                "code": "3560070123452",
                "product_name": "Confiture clémentines et oranges de Corse",
                "brands": ["xx:Saveurs de nos regions"],
                "categories": ["en:wines", "en:jams"],
                "countries": ["en:france"],
            },
            # Vinaigre
            {
                "code": "3036810230341",
                "product_name": "Maille Vinaigre de Vin Blanc aromatisé Noix 50cl",
                "brands": ["xx:Maille"],
                "categories": ["en:wines", "en:vinegars"],
                "countries": ["en:france"],
            },
            # Sangria
            {
                "code": "3560071101435",
                "product_name": "Sangria Boisson aromatisée à l'extrait d'agrumes",
                "brands": ["xx:Carrefour"],
                "categories": ["en:wines"],
                "countries": ["en:france"],
            },
            # Mirin
            {
                "code": "5000169611838",
                "product_name": "Mirin rice wine",
                "brands": ["xx:Waitrose"],
                "categories": ["en:wines"],
                "countries": ["en:united-kingdom"],
            },
            # Sans alcool
            {
                "code": "3148592010650",
                "product_name": "Rosé",
                "brands": ["xx:Bonne Nouvelle"],
                "categories": ["en:wines", "en:rose-wines"],
                "countries": ["en:france"],
            },
            {
                "code": "3148592010513",
                "product_name": "Vin rouge sans alcool",
                "brands": ["xx:BONNE NOUVELLE"],
                "categories": ["en:wines", "en:red-wines"],
                "countries": ["en:france"],
            },
            # OCR prix cassé
            {
                "code": "7804320746401",
                "product_name": "BARLO £9 £7.25 £6.50 OMBE AUX AUJOLAIS COM AU LOU",
                "brands": None,
                "categories": ["en:wines"],
                "countries": ["en:united-kingdom"],
            },
            # Millésime seul
            {
                "code": "3262151637758",
                "product_name": "2014",
                "brands": ["xx:St emilion grand cru"],
                "categories": ["en:wines", "en:red-wines"],
                "countries": ["en:united-kingdom"],
            },
            # Produit en grammes
            {
                "code": "3262151637758",
                "product_name": "Terrine au vin rouge",
                "brands": ["xx:Maison Jean"],
                "categories": ["en:wines"],
                "countries": ["en:france"],
                "product_quantity_unit": "g",
            },
            # Nom générique sans marque
            {
                "code": "0326851000116",
                "product_name": "Champagne",
                "brands": None,
                "categories": ["en:wines", "en:champagnes"],
                "countries": ["en:france"],
            },
        ]
        for b in bruits:
            row, raison = off.transformer_produit(b)
            self.assertIsNone(row, f"Aurait dû rejeter : {b['product_name']} (raison={raison})")

    def test_accepte_et_nettoie_bons_vins(self) -> None:
        guigal, _ = off.transformer_produit({
            "code": "3536650601009",
            "product_name": "GIGONDAS E. GUIGAL VIN ROUGE",
            "brands": ["xx:E. Guigal"],
            "categories": ["en:wines", "en:wines-from-france", "fr:gigondas"],
            "countries": ["en:france"],
            "unique_scans_n": 5,
        })
        self.assertIsNotNone(guigal)
        assert guigal is not None
        self.assertEqual(guigal["producteur"], "E. Guigal")
        self.assertEqual(guigal["type_vin"], "red")
        self.assertEqual(guigal["appellation"], "Gigondas")
        self.assertEqual(guigal["devise"], "EUR")
        self.assertFalse(guigal["est_mdd"])

        mouton, _ = off.transformer_produit({
            "code": "3262151637758",
            "product_name": "Mouton Cadet 2019 75cl",
            "brands": ["xx:Baron Philippe de Rothschild"],
            "categories": ["en:wines", "en:red-wines", "en:wines-from-france"],
            "countries": ["en:france"],
            "unique_scans_n": 16,
        })
        self.assertIsNotNone(mouton)
        assert mouton is not None
        self.assertNotIn("2019", mouton["nom"])
        self.assertNotIn("75", mouton["nom"])
        self.assertEqual(mouton["devise"], "EUR")

        campo, _ = off.transformer_produit({
            "code": "8410302107697",
            "product_name": "RIOJA RESERVA",
            "brands": ["xx:Campo Viejo"],
            "categories": ["en:wines", "en:red-wines"],
            "countries": ["en:united-kingdom"],
            "unique_scans_n": 8,
        })
        self.assertIsNotNone(campo)
        assert campo is not None
        self.assertEqual(campo["producteur"], "Campo Viejo")
        self.assertEqual(campo["appellation"], "Rioja")
        self.assertEqual(campo["devise"], "GBP")

        oyster, _ = off.transformer_produit({
            "code": "9415549802601",
            "product_name": "Oyster Bay Sauvignon Blanc 75CL",
            "brands": ["xx:Oyster Bay"],
            "categories": ["en:wines", "en:white-wines"],
            "countries": ["en:united-kingdom"],
            "unique_scans_n": 2,
        })
        self.assertIsNotNone(oyster)
        assert oyster is not None
        self.assertEqual(oyster["type_vin"], "white")
        self.assertNotIn("75", oyster["nom"])

        trivento, _ = off.transformer_produit({
            "code": "7798039590342",
            "product_name": "Reserve Malbec",
            "brands": ["xx:Trivento"],
            "categories": ["en:wines", "en:red-wines"],
            "countries": ["en:united-kingdom"],
            "unique_scans_n": 4,
        })
        self.assertIsNotNone(trivento)
        assert trivento is not None
        self.assertEqual(trivento["type_vin"], "red")

    def test_detecte_mdd_fr_et_uk(self) -> None:
        ms, _ = off.transformer_produit({
            "code": "00195270",
            "product_name": "Vintage Brut Cava",
            "brands": ["xx:marks-spencer"],
            "categories": ["en:wines", "en:sparkling-wines"],
            "countries": ["en:united-kingdom"],
        })
        if off.valider_ean("00195270"):
            self.assertIsNotNone(ms)
            assert ms is not None
            self.assertTrue(ms["est_mdd"])
        self.assertTrue(off.est_mdd("M&S Classics", []))
        self.assertTrue(off.est_mdd("Tesco Finest", []))
        self.assertTrue(off.est_mdd("Reflets de France", []))
        self.assertFalse(off.est_mdd("E. Guigal", ["Carrefour"]))

    def test_corrige_couleur_blanche_mal_classee_rouge(self) -> None:
        chassagne, _ = off.transformer_produit({
            "code": "3536650601009",
            "product_name": "Chassagne-Montrachet",
            "brands": ["xx:Domaine Louis Moreau"],
            "categories": ["en:wines", "en:red-wines"],
            "countries": ["en:france"],
        })
        self.assertIsNotNone(chassagne)
        assert chassagne is not None
        self.assertEqual(chassagne["type_vin"], "white")
        self.assertEqual(chassagne["appellation"], "Chassagne-Montrachet")

    def test_cabernet_sauvignon_reste_rouge_et_audit_regressions(self) -> None:
        cab, _ = off.transformer_produit({
            "code": "3175520018716",
            "product_name": "Cabernet Sauvignon",
            "brands": ["xx:Roche Mazet"],
            "categories": ["en:wines", "en:red-wines"],
            "countries": ["en:france"],
        })
        self.assertIsNotNone(cab)
        assert cab is not None
        self.assertEqual(cab["type_vin"], "red")

        # Crémant de Bordeaux doit matcher Crémant de Bordeaux, pas Bordeaux.
        cremant, _ = off.transformer_produit({
            "code": "4047247182454",
            "product_name": "Cremant de Bordeaux Brut Blanc",
            "brands": ["xx:Jean Sablenay"],
            "categories": ["en:wines", "en:sparkling-wines"],
            "countries": ["en:france"],
        })
        self.assertIsNotNone(cremant)
        assert cremant is not None
        self.assertEqual(cremant["appellation"], "Crémant de Bordeaux")

        # Décodage HTML & suppression (coffret)
        pommard, _ = off.transformer_produit({
            "code": "3258880811217",
            "product_name": "Pommard &quot;Les Narjollets&quot; (coffret)",
            "brands": ["xx:Domaine Test"],
            "categories": ["en:wines", "en:red-wines"],
            "countries": ["en:france"],
        })
        self.assertIsNotNone(pommard)
        assert pommard is not None
        self.assertNotIn("&quot;", pommard["nom"])
        self.assertNotIn("coffret", pommard["nom"].lower())

        # Rejets issus de l'audit
        self.assertFalse(off.valider_ean("8412345678905"))
        aromatise, _ = off.transformer_produit({
            "code": "3114468001145",
            "product_name": "Rosé framboise grenadine cranberry",
            "brands": ["xx:Noirot"],
            "categories": ["en:wines", "en:rose-wines"],
            "countries": ["en:france"],
        })
        self.assertIsNone(aromatise)

    def test_filtres_multilingues_et_appellations_europe(self) -> None:
        bruits_eu = [
            ("Riesling Alkoholfrei", "Weingut Test", ["en:wines", "en:white-wines"], ["en:germany"]),
            ("Aceto Balsamico di Modena", "Ponti", ["en:wines", "en:condiments"], ["en:italy"]),
            ("Vinagre de Vino Tinto", "Borges", ["en:wines"], ["en:spain"]),
            ("Vino Tinto Sin Alcohol", "Torres Natureo", ["en:wines", "en:red-wines"], ["en:spain"]),
            ("Winzer Glühwein Rot", "Gerstacker", ["en:wines", "en:red-wines"], ["en:germany"]),
            ("Birra Artigianale", "Baladin", ["en:wines"], ["en:italy"]),
            ("Cerveza Especial", "Estrella", ["en:wines"], ["en:spain"]),
            ("Tinto de Verano Limón", "Don Simon", ["en:wines"], ["en:spain"]),
            ("Spumante Analcolico", "Santero", ["en:wines", "en:sparkling-wines"], ["en:italy"]),
        ]
        for nom, marque, cats, countries in bruits_eu:
            row, raison = off.transformer_produit({
                "code": "3536650601009",
                "product_name": nom,
                "brands": [f"xx:{marque}"],
                "categories": cats,
                "countries": countries,
            })
            self.assertIsNone(row, f"Aurait dû rejeter : {nom} (raison={raison})")

        brunello, _ = off.transformer_produit({
            "code": "8002793000504",
            "product_name": "Brunello di Montalcino",
            "brands": ["xx:Banfi"],
            "categories": ["en:wines", "en:red-wines"],
            "countries": ["en:italy"],
        })
        self.assertIsNotNone(brunello)
        assert brunello is not None
        self.assertEqual(brunello["type_vin"], "red")
        self.assertEqual(brunello["appellation"], "Brunello di Montalcino")

        mosel, _ = off.transformer_produit({
            "code": "3536650501002",
            "product_name": "Mosel Riesling",
            "brands": ["xx:Dr. Loosen"],
            "categories": ["en:wines", "en:white-wines"],
            "countries": ["en:germany"],
        })
        self.assertIsNotNone(mosel)
        assert mosel is not None
        self.assertEqual(mosel["type_vin"], "white")
        self.assertEqual(mosel["appellation"], "Mosel")

        priorat, _ = off.transformer_produit({
            "code": "8410302107697",
            "product_name": "Priorat Les Terrasses",
            "brands": ["xx:Alvaro Palacios"],
            "categories": ["en:wines", "en:red-wines"],
            "countries": ["en:spain"],
        })
        self.assertIsNotNone(priorat)
        assert priorat is not None
        self.assertEqual(priorat["type_vin"], "red")
        self.assertEqual(priorat["appellation"], "Priorat")


if __name__ == "__main__":
    unittest.main()
