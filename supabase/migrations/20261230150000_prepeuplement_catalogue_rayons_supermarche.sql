-- AR V17 : Pré-peuplement massif des best-sellers supermarchés FR & UK + backfill depuis `public.wines`
-- 100 % idempotente (`ON CONFLICT (cle_vin) DO NOTHING` : ne jamais écraser un prix réel constaté
-- ni une empreinte visuelle `vecteur_visuel` déjà collectée).
-- Aucune donnée personnelle (aucun `user_id`, aucune photo, aucun lieu privé).

CREATE OR REPLACE FUNCTION public._normaliser_cle_rayon_tmp(p_s TEXT)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT trim(regexp_replace(
    translate(
      lower(coalesce(p_s, '')),
      'àáâãäåçèéêëìíîïñòóôõöùúûüýÿœæ',
      'aaaaaaceeeeiiiinooooouuuuyyoa'
    ),
    '[^a-z0-9]+',
    ' ',
    'g'
  ));
$$;

WITH seeds (nom, producteur, type_vin, appellation, region, pays, cepages, metriques, est_mdd) AS (
  VALUES
    -- ── M&S Classics / Found / Collection (UK) ───────────────────────────────────
    ('Classics Côtes du Rhône', 'M&S Classics', 'red', 'Côtes du Rhône', 'Vallée du Rhône', 'France', '["Grenache","Syrah","Mourvèdre"]', '{"tannins":6,"acidity":5,"body":6,"fruit":7,"oak":2,"minerality":4,"butteriness":0,"sweetness":1}', true),
    ('Classics Bordeaux Claret', 'M&S Classics', 'red', 'Bordeaux', 'Bordeaux', 'France', '["Merlot","Cabernet Sauvignon"]', '{"tannins":6,"acidity":6,"body":6,"fruit":6,"oak":4,"minerality":4,"butteriness":0,"sweetness":1}', true),
    ('Classics Chianti', 'M&S Classics', 'red', 'Chianti', 'Toscane', 'Italie', '["Sangiovese"]', '{"tannins":6,"acidity":7,"body":5,"fruit":6,"oak":3,"minerality":5,"butteriness":0,"sweetness":1}', true),
    ('Classics Rioja Reserva', 'M&S Classics', 'red', 'Rioja', 'Rioja', 'Espagne', '["Tempranillo","Garnacha"]', '{"tannins":6,"acidity":6,"body":7,"fruit":6,"oak":7,"minerality":4,"butteriness":0,"sweetness":1}', true),
    ('Classics Rioja Crianza', 'M&S Classics', 'red', 'Rioja', 'Rioja', 'Espagne', '["Tempranillo"]', '{"tannins":5,"acidity":6,"body":6,"fruit":7,"oak":5,"minerality":4,"butteriness":0,"sweetness":1}', true),
    ('Classics Malbec Mendoza', 'M&S Classics', 'red', 'Mendoza', 'Mendoza', 'Argentine', '["Malbec"]', '{"tannins":6,"acidity":5,"body":7,"fruit":8,"oak":4,"minerality":3,"butteriness":0,"sweetness":1}', true),
    ('Classics Beaujolais Villages', 'M&S Classics', 'red', 'Beaujolais-Villages', 'Beaujolais', 'France', '["Gamay"]', '{"tannins":3,"acidity":7,"body":4,"fruit":8,"oak":1,"minerality":5,"butteriness":0,"sweetness":1}', true),
    ('Classics Fleurie', 'M&S Classics', 'red', 'Fleurie', 'Beaujolais', 'France', '["Gamay"]', '{"tannins":3,"acidity":7,"body":4,"fruit":8,"oak":1,"minerality":6,"butteriness":0,"sweetness":1}', true),
    ('Classics Barolo', 'M&S Classics', 'red', 'Barolo', 'Piémont', 'Italie', '["Nebbiolo"]', '{"tannins":9,"acidity":8,"body":7,"fruit":6,"oak":6,"minerality":6,"butteriness":0,"sweetness":1}', true),
    ('Classics Côtes de Provence Rosé', 'M&S Classics', 'rose', 'Côtes de Provence', 'Provence', 'France', '["Grenache","Cinsault","Syrah"]', '{"tannins":1,"acidity":7,"body":3,"fruit":7,"oak":0,"minerality":6,"butteriness":0,"sweetness":1}', true),
    ('Classics Prosecco', 'M&S Classics', 'sparkling', 'Prosecco', 'Vénétie', 'Italie', '["Glera"]', '{"tannins":0,"acidity":7,"body":3,"fruit":7,"oak":0,"minerality":4,"butteriness":1,"sweetness":3}', true),
    ('Classics Cava Brut', 'M&S Classics', 'sparkling', 'Cava', 'Catalogne', 'Espagne', '["Macabeo","Xarel-lo","Parellada"]', '{"tannins":0,"acidity":8,"body":4,"fruit":5,"oak":0,"minerality":6,"butteriness":2,"sweetness":1}', true),
    ('Classics Pinot Grigio', 'M&S Classics', 'white', 'Pinot Grigio delle Venezie', 'Vénétie', 'Italie', '["Pinot Grigio"]', '{"tannins":0,"acidity":7,"body":3,"fruit":6,"oak":0,"minerality":6,"butteriness":0,"sweetness":1}', true),
    ('Classics Marlborough Sauvignon Blanc', 'M&S Classics', 'white', 'Marlborough', 'Marlborough', 'Nouvelle-Zélande', '["Sauvignon Blanc"]', '{"tannins":0,"acidity":9,"body":4,"fruit":8,"oak":0,"minerality":7,"butteriness":0,"sweetness":1}', true),
    ('Classics Chablis', 'M&S Classics', 'white', 'Chablis', 'Bourgogne', 'France', '["Chardonnay"]', '{"tannins":0,"acidity":8,"body":4,"fruit":5,"oak":0,"minerality":9,"butteriness":1,"sweetness":1}', true),
    ('Classics Sancerre', 'M&S Classics', 'white', 'Sancerre', 'Vallée de la Loire', 'France', '["Sauvignon Blanc"]', '{"tannins":0,"acidity":9,"body":4,"fruit":6,"oak":0,"minerality":9,"butteriness":0,"sweetness":1}', true),
    ('Classics Picpoul de Pinet', 'M&S Classics', 'white', 'Picpoul de Pinet', 'Languedoc', 'France', '["Piquepoul"]', '{"tannins":0,"acidity":9,"body":3,"fruit":6,"oak":0,"minerality":8,"butteriness":0,"sweetness":1}', true),
    ('Classics Gavi', 'M&S Classics', 'white', 'Gavi', 'Piémont', 'Italie', '["Cortese"]', '{"tannins":0,"acidity":8,"body":3,"fruit":6,"oak":0,"minerality":8,"butteriness":0,"sweetness":1}', true),
    ('Classics Muscadet Sèvre et Maine', 'M&S Classics', 'white', 'Muscadet Sèvre et Maine', 'Vallée de la Loire', 'France', '["Melon de Bourgogne"]', '{"tannins":0,"acidity":9,"body":3,"fruit":4,"oak":0,"minerality":9,"butteriness":1,"sweetness":1}', true),
    ('Classics Albariño', 'M&S Classics', 'white', 'Rías Baixas', 'Galice', 'Espagne', '["Albariño"]', '{"tannins":0,"acidity":8,"body":4,"fruit":7,"oak":0,"minerality":8,"butteriness":0,"sweetness":1}', true),
    ('Classics Mâcon Villages', 'M&S Classics', 'white', 'Mâcon-Villages', 'Bourgogne', 'France', '["Chardonnay"]', '{"tannins":0,"acidity":6,"body":5,"fruit":7,"oak":1,"minerality":6,"butteriness":3,"sweetness":1}', true),
    ('Found Ribolla Gialla', 'M&S Found', 'white', 'Friuli', 'Frioul', 'Italie', '["Ribolla Gialla"]', '{"tannins":0,"acidity":8,"body":4,"fruit":6,"oak":0,"minerality":8,"butteriness":0,"sweetness":1}', true),
    ('Found Verdicchio dei Castelli di Jesi', 'M&S Found', 'white', 'Verdicchio dei Castelli di Jesi', 'Marches', 'Italie', '["Verdicchio"]', '{"tannins":0,"acidity":8,"body":4,"fruit":6,"oak":0,"minerality":8,"butteriness":0,"sweetness":1}', true),
    ('Found Moschofilero', 'M&S Found', 'white', 'Mantinia', 'Péloponnèse', 'Grèce', '["Moschofilero"]', '{"tannins":0,"acidity":8,"body":3,"fruit":8,"oak":0,"minerality":6,"butteriness":0,"sweetness":1}', true),
    ('Found Assyrtiko', 'M&S Found', 'white', 'Santorini', 'Cyclades', 'Grèce', '["Assyrtiko"]', '{"tannins":0,"acidity":9,"body":5,"fruit":5,"oak":0,"minerality":10,"butteriness":0,"sweetness":1}', true),
    ('Found Pais', 'M&S Found', 'red', 'Valle Central', 'Maule', 'Chili', '["País"]', '{"tannins":4,"acidity":7,"body":4,"fruit":7,"oak":1,"minerality":5,"butteriness":0,"sweetness":1}', true),
    ('Found Nerello Mascalese', 'M&S Found', 'red', 'Sicilia', 'Sicile', 'Italie', '["Nerello Mascalese"]', '{"tannins":6,"acidity":8,"body":5,"fruit":7,"oak":2,"minerality":8,"butteriness":0,"sweetness":1}', true),
    ('Found Xinomavro', 'M&S Found', 'red', 'Naoussa', 'Macédoine', 'Grèce', '["Xinomavro"]', '{"tannins":8,"acidity":8,"body":6,"fruit":6,"oak":3,"minerality":6,"butteriness":0,"sweetness":1}', true),
    ('Found Garnacha', 'M&S Found', 'red', 'Calatayud', 'Aragon', 'Espagne', '["Garnacha"]', '{"tannins":5,"acidity":6,"body":6,"fruit":8,"oak":2,"minerality":4,"butteriness":0,"sweetness":1}', true),
    ('Collection Châteauneuf-du-Pape', 'M&S Collection', 'red', 'Châteauneuf-du-Pape', 'Vallée du Rhône', 'France', '["Grenache","Syrah","Mourvèdre"]', '{"tannins":7,"acidity":5,"body":8,"fruit":8,"oak":5,"minerality":5,"butteriness":0,"sweetness":1}', true),
    ('Collection Amarone della Valpolicella', 'M&S Collection', 'red', 'Amarone della Valpolicella', 'Vénétie', 'Italie', '["Corvina","Rondinella"]', '{"tannins":7,"acidity":6,"body":9,"fruit":9,"oak":6,"minerality":4,"butteriness":0,"sweetness":2}', true),
    ('Collection Chablis Premier Cru', 'M&S Collection', 'white', 'Chablis Premier Cru', 'Bourgogne', 'France', '["Chardonnay"]', '{"tannins":0,"acidity":8,"body":5,"fruit":6,"oak":1,"minerality":9,"butteriness":2,"sweetness":1}', true),
    ('Collection Pouilly-Fumé', 'M&S Collection', 'white', 'Pouilly-Fumé', 'Vallée de la Loire', 'France', '["Sauvignon Blanc"]', '{"tannins":0,"acidity":9,"body":4,"fruit":6,"oak":0,"minerality":9,"butteriness":0,"sweetness":1}', true),
    ('Collection Rioja Gran Reserva', 'M&S Collection', 'red', 'Rioja', 'Rioja', 'Espagne', '["Tempranillo"]', '{"tannins":6,"acidity":6,"body":7,"fruit":6,"oak":8,"minerality":5,"butteriness":0,"sweetness":1}', true),
    ('Collection Champagne Brut', 'M&S Collection', 'sparkling', 'Champagne', 'Champagne', 'France', '["Chardonnay","Pinot Noir","Meunier"]', '{"tannins":0,"acidity":9,"body":4,"fruit":6,"oak":1,"minerality":8,"butteriness":4,"sweetness":1}', true),

    -- ── Waitrose / Tesco Finest / Sainsbury''s TTD (UK) ──────────────────────────
    ('No.1 Rioja Gran Reserva', 'Waitrose', 'red', 'Rioja', 'Rioja', 'Espagne', '["Tempranillo"]', '{"tannins":6,"acidity":6,"body":7,"fruit":6,"oak":8,"minerality":4,"butteriness":0,"sweetness":1}', true),
    ('No.1 Chablis', 'Waitrose', 'white', 'Chablis', 'Bourgogne', 'France', '["Chardonnay"]', '{"tannins":0,"acidity":8,"body":4,"fruit":5,"oak":0,"minerality":9,"butteriness":1,"sweetness":1}', true),
    ('No.1 Côtes de Provence Rosé', 'Waitrose', 'rose', 'Côtes de Provence', 'Provence', 'France', '["Grenache","Cinsault"]', '{"tannins":1,"acidity":7,"body":3,"fruit":7,"oak":0,"minerality":6,"butteriness":0,"sweetness":1}', true),
    ('No.1 Valpolicella Ripasso', 'Waitrose', 'red', 'Valpolicella Ripasso', 'Vénétie', 'Italie', '["Corvina","Rondinella"]', '{"tannins":6,"acidity":6,"body":7,"fruit":8,"oak":5,"minerality":4,"butteriness":0,"sweetness":2}', true),
    ('No.1 Gavi', 'Waitrose', 'white', 'Gavi', 'Piémont', 'Italie', '["Cortese"]', '{"tannins":0,"acidity":8,"body":3,"fruit":6,"oak":0,"minerality":8,"butteriness":0,"sweetness":1}', true),
    ('Blueprint Chablis', 'Waitrose Blueprint', 'white', 'Chablis', 'Bourgogne', 'France', '["Chardonnay"]', '{"tannins":0,"acidity":8,"body":4,"fruit":5,"oak":0,"minerality":9,"butteriness":1,"sweetness":1}', true),
    ('Blueprint Sancerre', 'Waitrose Blueprint', 'white', 'Sancerre', 'Vallée de la Loire', 'France', '["Sauvignon Blanc"]', '{"tannins":0,"acidity":9,"body":4,"fruit":6,"oak":0,"minerality":9,"butteriness":0,"sweetness":1}', true),
    ('Blueprint Beaujolais Villages', 'Waitrose Blueprint', 'red', 'Beaujolais-Villages', 'Beaujolais', 'France', '["Gamay"]', '{"tannins":3,"acidity":7,"body":4,"fruit":8,"oak":0,"minerality":5,"butteriness":0,"sweetness":1}', true),
    ('Blueprint Côtes du Rhône', 'Waitrose Blueprint', 'red', 'Côtes du Rhône', 'Vallée du Rhône', 'France', '["Grenache","Syrah"]', '{"tannins":6,"acidity":5,"body":6,"fruit":7,"oak":2,"minerality":4,"butteriness":0,"sweetness":1}', true),
    ('Finest Marlborough Sauvignon Blanc', 'Tesco Finest', 'white', 'Marlborough', 'Marlborough', 'Nouvelle-Zélande', '["Sauvignon Blanc"]', '{"tannins":0,"acidity":9,"body":4,"fruit":8,"oak":0,"minerality":7,"butteriness":0,"sweetness":1}', true),
    ('Finest Rioja Reserva', 'Tesco Finest', 'red', 'Rioja', 'Rioja', 'Espagne', '["Tempranillo"]', '{"tannins":6,"acidity":6,"body":7,"fruit":6,"oak":7,"minerality":4,"butteriness":0,"sweetness":1}', true),
    ('Finest Chablis', 'Tesco Finest', 'white', 'Chablis', 'Bourgogne', 'France', '["Chardonnay"]', '{"tannins":0,"acidity":8,"body":4,"fruit":5,"oak":0,"minerality":9,"butteriness":1,"sweetness":1}', true),
    ('Finest Argentine Malbec', 'Tesco Finest', 'red', 'Mendoza', 'Mendoza', 'Argentine', '["Malbec"]', '{"tannins":6,"acidity":5,"body":7,"fruit":8,"oak":4,"minerality":3,"butteriness":0,"sweetness":1}', true),
    ('Finest Prosecco DOC', 'Tesco Finest', 'sparkling', 'Prosecco', 'Vénétie', 'Italie', '["Glera"]', '{"tannins":0,"acidity":7,"body":3,"fruit":7,"oak":0,"minerality":4,"butteriness":1,"sweetness":3}', true),
    ('Finest Côtes du Rhône Villages', 'Tesco Finest', 'red', 'Côtes du Rhône Villages', 'Vallée du Rhône', 'France', '["Grenache","Syrah","Mourvèdre"]', '{"tannins":6,"acidity":5,"body":7,"fruit":7,"oak":3,"minerality":4,"butteriness":0,"sweetness":1}', true),
    ('Finest Saint-Émilion', 'Tesco Finest', 'red', 'Saint-Émilion', 'Bordeaux', 'France', '["Merlot","Cabernet Franc"]', '{"tannins":7,"acidity":6,"body":7,"fruit":7,"oak":5,"minerality":5,"butteriness":0,"sweetness":1}', true),
    ('Finest Picpoul de Pinet', 'Tesco Finest', 'white', 'Picpoul de Pinet', 'Languedoc', 'France', '["Piquepoul"]', '{"tannins":0,"acidity":9,"body":3,"fruit":6,"oak":0,"minerality":8,"butteriness":0,"sweetness":1}', true),
    ('Finest Vouvray', 'Tesco Finest', 'white', 'Vouvray', 'Vallée de la Loire', 'France', '["Chenin Blanc"]', '{"tannins":0,"acidity":8,"body":4,"fruit":7,"oak":0,"minerality":7,"butteriness":1,"sweetness":3}', true),
    ('Finest Gavi di Gavi', 'Tesco Finest', 'white', 'Gavi', 'Piémont', 'Italie', '["Cortese"]', '{"tannins":0,"acidity":8,"body":3,"fruit":6,"oak":0,"minerality":8,"butteriness":0,"sweetness":1}', true),
    ('Taste the Difference Prosecco Conegliano', 'Sainsbury''s', 'sparkling', 'Prosecco Superiore', 'Vénétie', 'Italie', '["Glera"]', '{"tannins":0,"acidity":7,"body":3,"fruit":7,"oak":0,"minerality":5,"butteriness":1,"sweetness":3}', true),
    ('Taste the Difference Albariño', 'Sainsbury''s', 'white', 'Rías Baixas', 'Galice', 'Espagne', '["Albariño"]', '{"tannins":0,"acidity":8,"body":4,"fruit":7,"oak":0,"minerality":8,"butteriness":0,"sweetness":1}', true),
    ('Taste the Difference Rioja Reserva', 'Sainsbury''s', 'red', 'Rioja', 'Rioja', 'Espagne', '["Tempranillo"]', '{"tannins":6,"acidity":6,"body":7,"fruit":6,"oak":7,"minerality":4,"butteriness":0,"sweetness":1}', true),
    ('Taste the Difference Côtes du Rhône', 'Sainsbury''s', 'red', 'Côtes du Rhône', 'Vallée du Rhône', 'France', '["Grenache","Syrah"]', '{"tannins":6,"acidity":5,"body":6,"fruit":7,"oak":2,"minerality":4,"butteriness":0,"sweetness":1}', true),
    ('Taste the Difference Gavi', 'Sainsbury''s', 'white', 'Gavi', 'Piémont', 'Italie', '["Cortese"]', '{"tannins":0,"acidity":8,"body":3,"fruit":6,"oak":0,"minerality":8,"butteriness":0,"sweetness":1}', true),
    ('Taste the Difference Pinot Noir', 'Sainsbury''s', 'red', 'Marlborough', 'Marlborough', 'Nouvelle-Zélande', '["Pinot Noir"]', '{"tannins":4,"acidity":7,"body":5,"fruit":8,"oak":3,"minerality":5,"butteriness":0,"sweetness":1}', true),
    ('Taste the Difference Picpoul de Pinet', 'Sainsbury''s', 'white', 'Picpoul de Pinet', 'Languedoc', 'France', '["Piquepoul"]', '{"tannins":0,"acidity":9,"body":3,"fruit":6,"oak":0,"minerality":8,"butteriness":0,"sweetness":1}', true),

    -- ── Vallée du Rhône & Provence (FR + UK) ─────────────────────────────────────
    ('Côtes du Rhône Rouge', 'E. Guigal', 'red', 'Côtes du Rhône', 'Vallée du Rhône', 'France', '["Syrah","Grenache","Mourvèdre"]', '{"tannins":6,"acidity":5,"body":7,"fruit":7,"oak":4,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Côtes du Rhône Blanc', 'E. Guigal', 'white', 'Côtes du Rhône', 'Vallée du Rhône', 'France', '["Viognier","Roussanne","Marsanne"]', '{"tannins":0,"acidity":5,"body":6,"fruit":7,"oak":1,"minerality":4,"butteriness":3,"sweetness":1}', false),
    ('Côtes du Rhône Rosé', 'E. Guigal', 'rose', 'Côtes du Rhône', 'Vallée du Rhône', 'France', '["Grenache","Cinsault","Syrah"]', '{"tannins":1,"acidity":6,"body":4,"fruit":7,"oak":0,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Crozes-Hermitage Rouge', 'E. Guigal', 'red', 'Crozes-Hermitage', 'Vallée du Rhône', 'France', '["Syrah"]', '{"tannins":7,"acidity":6,"body":7,"fruit":7,"oak":5,"minerality":6,"butteriness":0,"sweetness":1}', false),
    ('Gigondas', 'E. Guigal', 'red', 'Gigondas', 'Vallée du Rhône', 'France', '["Grenache","Syrah","Mourvèdre"]', '{"tannins":8,"acidity":6,"body":8,"fruit":8,"oak":5,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Châteauneuf-du-Pape', 'E. Guigal', 'red', 'Châteauneuf-du-Pape', 'Vallée du Rhône', 'France', '["Grenache","Syrah","Mourvèdre"]', '{"tannins":7,"acidity":5,"body":8,"fruit":8,"oak":6,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Belleruche Côtes du Rhône Rouge', 'M. Chapoutier', 'red', 'Côtes du Rhône', 'Vallée du Rhône', 'France', '["Grenache","Syrah"]', '{"tannins":5,"acidity":5,"body":6,"fruit":7,"oak":2,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Belleruche Côtes du Rhône Blanc', 'M. Chapoutier', 'white', 'Côtes du Rhône', 'Vallée du Rhône', 'France', '["Grenache Blanc","Roussanne","Viognier"]', '{"tannins":0,"acidity":6,"body":5,"fruit":7,"oak":0,"minerality":5,"butteriness":1,"sweetness":1}', false),
    ('Belleruche Côtes du Rhône Rosé', 'M. Chapoutier', 'rose', 'Côtes du Rhône', 'Vallée du Rhône', 'France', '["Grenache","Cinsault","Syrah"]', '{"tannins":1,"acidity":7,"body":3,"fruit":7,"oak":0,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Les Meysonniers Crozes-Hermitage', 'M. Chapoutier', 'red', 'Crozes-Hermitage', 'Vallée du Rhône', 'France', '["Syrah"]', '{"tannins":6,"acidity":6,"body":7,"fruit":7,"oak":3,"minerality":6,"butteriness":0,"sweetness":1}', false),
    ('Les Vignes de Bila-Haut', 'M. Chapoutier', 'red', 'Côtes du Roussillon Villages', 'Roussillon', 'France', '["Syrah","Grenache","Carignan"]', '{"tannins":6,"acidity":6,"body":7,"fruit":8,"oak":2,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Parallèle 45 Rouge', 'Paul Jaboulet Aîné', 'red', 'Côtes du Rhône', 'Vallée du Rhône', 'France', '["Grenache","Syrah"]', '{"tannins":5,"acidity":6,"body":6,"fruit":7,"oak":2,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Parallèle 45 Blanc', 'Paul Jaboulet Aîné', 'white', 'Côtes du Rhône', 'Vallée du Rhône', 'France', '["Grenache Blanc","Marsanne","Viognier"]', '{"tannins":0,"acidity":6,"body":5,"fruit":7,"oak":0,"minerality":5,"butteriness":1,"sweetness":1}', false),
    ('La Vieille Ferme Rouge', 'Famille Perrin', 'red', 'Ventoux', 'Vallée du Rhône', 'France', '["Carignan","Cinsault","Grenache","Syrah"]', '{"tannins":4,"acidity":6,"body":5,"fruit":8,"oak":0,"minerality":3,"butteriness":0,"sweetness":1}', false),
    ('La Vieille Ferme Blanc', 'Famille Perrin', 'white', 'Luberon', 'Vallée du Rhône', 'France', '["Bourboulenc","Grenache Blanc","Ugni Blanc"]', '{"tannins":0,"acidity":7,"body":4,"fruit":6,"oak":0,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('La Vieille Ferme Rosé', 'Famille Perrin', 'rose', 'Luberon', 'Vallée du Rhône', 'France', '["Cinsault","Grenache","Syrah"]', '{"tannins":1,"acidity":7,"body":3,"fruit":7,"oak":0,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Côtes du Rhône Réserve', 'Famille Perrin', 'red', 'Côtes du Rhône', 'Vallée du Rhône', 'France', '["Grenache","Mourvèdre","Syrah"]', '{"tannins":6,"acidity":5,"body":7,"fruit":7,"oak":3,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Whispering Angel', 'Château d''Esclans', 'rose', 'Côtes de Provence', 'Provence', 'France', '["Grenache","Cinsault","Rolle"]', '{"tannins":1,"acidity":7,"body":3,"fruit":8,"oak":0,"minerality":6,"butteriness":0,"sweetness":1}', false),
    ('The Pale', 'Château d''Esclans', 'rose', 'Vin de Pays du Var', 'Provence', 'France', '["Grenache","Cinsault","Syrah"]', '{"tannins":1,"acidity":7,"body":3,"fruit":7,"oak":0,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('M de Minuty', 'Château Minuty', 'rose', 'Côtes de Provence', 'Provence', 'France', '["Grenache","Cinsault","Syrah"]', '{"tannins":1,"acidity":7,"body":3,"fruit":8,"oak":0,"minerality":6,"butteriness":0,"sweetness":1}', false),
    ('Minuty Prestige', 'Château Minuty', 'rose', 'Côtes de Provence', 'Provence', 'France', '["Grenache","Syrah","Cinsault"]', '{"tannins":1,"acidity":8,"body":3,"fruit":7,"oak":0,"minerality":8,"butteriness":0,"sweetness":1}', false),
    ('Miraval Rosé', 'Château Miraval', 'rose', 'Côtes de Provence', 'Provence', 'France', '["Cinsault","Grenache","Syrah","Rolle"]', '{"tannins":1,"acidity":8,"body":3,"fruit":7,"oak":0,"minerality":7,"butteriness":0,"sweetness":1}', false),
    ('By.Ott Rosé', 'Domaines Ott', 'rose', 'Côtes de Provence', 'Provence', 'France', '["Grenache","Cinsault","Syrah","Mourvèdre"]', '{"tannins":1,"acidity":7,"body":4,"fruit":7,"oak":0,"minerality":7,"butteriness":0,"sweetness":1}', false),
    ('Côte des Roses Rosé', 'Gérard Bertrand', 'rose', 'Languedoc', 'Languedoc', 'France', '["Grenache","Syrah","Cinsault"]', '{"tannins":1,"acidity":7,"body":3,"fruit":8,"oak":0,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Côte des Roses Chardonnay', 'Gérard Bertrand', 'white', 'Pays d''Oc', 'Languedoc', 'France', '["Chardonnay"]', '{"tannins":0,"acidity":6,"body":5,"fruit":7,"oak":2,"minerality":4,"butteriness":3,"sweetness":1}', false),
    ('Côte des Roses Pinot Noir', 'Gérard Bertrand', 'red', 'Pays d''Oc', 'Languedoc', 'France', '["Pinot Noir"]', '{"tannins":3,"acidity":7,"body":4,"fruit":8,"oak":2,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Gris Blanc', 'Gérard Bertrand', 'rose', 'Pays d''Oc', 'Languedoc', 'France', '["Grenache Gris"]', '{"tannins":0,"acidity":8,"body":2,"fruit":7,"oak":0,"minerality":7,"butteriness":0,"sweetness":1}', false),
    ('Art de Vivre Rouge', 'Gérard Bertrand', 'red', 'Languedoc', 'Languedoc', 'France', '["Syrah","Grenache","Mourvèdre"]', '{"tannins":6,"acidity":6,"body":7,"fruit":7,"oak":3,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Classic', 'Domaine Tariquet', 'white', 'Côtes de Gascogne', 'Sud-Ouest', 'France', '["Ugni Blanc","Colombard","Sauvignon Blanc"]', '{"tannins":0,"acidity":8,"body":3,"fruit":8,"oak":0,"minerality":6,"butteriness":0,"sweetness":1}', false),
    ('Premières Grives', 'Domaine Tariquet', 'white', 'Côtes de Gascogne', 'Sud-Ouest', 'France', '["Gros Manseng"]', '{"tannins":0,"acidity":7,"body":5,"fruit":9,"oak":0,"minerality":3,"butteriness":0,"sweetness":6}', false),
    ('N°3 Sauvignon', 'Domaine Uby', 'white', 'Côtes de Gascogne', 'Sud-Ouest', 'France', '["Colombard","Sauvignon Blanc"]', '{"tannins":0,"acidity":8,"body":3,"fruit":8,"oak":0,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('N°4 Doux', 'Domaine Uby', 'white', 'Côtes de Gascogne', 'Sud-Ouest', 'France', '["Gros Manseng","Petit Manseng"]', '{"tannins":0,"acidity":6,"body":5,"fruit":9,"oak":0,"minerality":2,"butteriness":0,"sweetness":7}', false),

    -- ── Bordeaux, Bourgogne, Alsace, Loire (FR + UK) ─────────────────────────────
    ('Mouton Cadet Rouge', 'Baron Philippe de Rothschild', 'red', 'Bordeaux', 'Bordeaux', 'France', '["Merlot","Cabernet Sauvignon","Cabernet Franc"]', '{"tannins":6,"acidity":6,"body":6,"fruit":6,"oak":4,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Mouton Cadet Blanc', 'Baron Philippe de Rothschild', 'white', 'Bordeaux', 'Bordeaux', 'France', '["Sauvignon Blanc","Sémillon"]', '{"tannins":0,"acidity":8,"body":4,"fruit":7,"oak":0,"minerality":6,"butteriness":0,"sweetness":1}', false),
    ('Mouton Cadet Rosé', 'Baron Philippe de Rothschild', 'rose', 'Bordeaux', 'Bordeaux', 'France', '["Merlot","Cabernet Franc"]', '{"tannins":1,"acidity":7,"body":3,"fruit":7,"oak":0,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Mouton Cadet Réserve Médoc', 'Baron Philippe de Rothschild', 'red', 'Médoc', 'Bordeaux', 'France', '["Merlot","Cabernet Sauvignon"]', '{"tannins":7,"acidity":6,"body":7,"fruit":6,"oak":5,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Mouton Cadet Réserve Saint-Émilion', 'Baron Philippe de Rothschild', 'red', 'Saint-Émilion', 'Bordeaux', 'France', '["Merlot","Cabernet Franc"]', '{"tannins":7,"acidity":6,"body":7,"fruit":7,"oak":5,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Mouton Cadet Réserve Graves', 'Baron Philippe de Rothschild', 'white', 'Graves', 'Bordeaux', 'France', '["Sémillon","Sauvignon Blanc"]', '{"tannins":0,"acidity":7,"body":5,"fruit":7,"oak":2,"minerality":6,"butteriness":2,"sweetness":1}', false),
    ('Bourgogne Pinot Noir', 'Louis Jadot', 'red', 'Bourgogne', 'Bourgogne', 'France', '["Pinot Noir"]', '{"tannins":4,"acidity":7,"body":5,"fruit":7,"oak":3,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Bourgogne Chardonnay', 'Louis Jadot', 'white', 'Bourgogne', 'Bourgogne', 'France', '["Chardonnay"]', '{"tannins":0,"acidity":7,"body":5,"fruit":6,"oak":3,"minerality":6,"butteriness":3,"sweetness":1}', false),
    ('Chablis', 'Louis Jadot', 'white', 'Chablis', 'Bourgogne', 'France', '["Chardonnay"]', '{"tannins":0,"acidity":8,"body":4,"fruit":5,"oak":0,"minerality":9,"butteriness":1,"sweetness":1}', false),
    ('Mâcon-Villages', 'Louis Jadot', 'white', 'Mâcon-Villages', 'Bourgogne', 'France', '["Chardonnay"]', '{"tannins":0,"acidity":6,"body":5,"fruit":7,"oak":1,"minerality":6,"butteriness":3,"sweetness":1}', false),
    ('Beaujolais-Villages', 'Louis Jadot', 'red', 'Beaujolais-Villages', 'Beaujolais', 'France', '["Gamay"]', '{"tannins":3,"acidity":7,"body":4,"fruit":8,"oak":0,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Chablis', 'Joseph Drouhin', 'white', 'Chablis', 'Bourgogne', 'France', '["Chardonnay"]', '{"tannins":0,"acidity":8,"body":4,"fruit":5,"oak":0,"minerality":9,"butteriness":1,"sweetness":1}', false),
    ('Laforêt Bourgogne Pinot Noir', 'Joseph Drouhin', 'red', 'Bourgogne', 'Bourgogne', 'France', '["Pinot Noir"]', '{"tannins":4,"acidity":7,"body":4,"fruit":7,"oak":2,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Laforêt Bourgogne Chardonnay', 'Joseph Drouhin', 'white', 'Bourgogne', 'Bourgogne', 'France', '["Chardonnay"]', '{"tannins":0,"acidity":7,"body":5,"fruit":6,"oak":2,"minerality":6,"butteriness":2,"sweetness":1}', false),
    ('Pouilly-Fuissé', 'Joseph Drouhin', 'white', 'Pouilly-Fuissé', 'Bourgogne', 'France', '["Chardonnay"]', '{"tannins":0,"acidity":6,"body":6,"fruit":7,"oak":4,"minerality":6,"butteriness":5,"sweetness":1}', false),
    ('Grand Ardèche Chardonnay', 'Louis Latour', 'white', 'Ardèche', 'Vallée du Rhône', 'France', '["Chardonnay"]', '{"tannins":0,"acidity":6,"body":6,"fruit":7,"oak":5,"minerality":5,"butteriness":5,"sweetness":1}', false),
    ('Mâcon-Lugny Les Genièvres', 'Louis Latour', 'white', 'Mâcon-Lugny', 'Bourgogne', 'France', '["Chardonnay"]', '{"tannins":0,"acidity":7,"body":5,"fruit":7,"oak":1,"minerality":6,"butteriness":3,"sweetness":1}', false),
    ('Chablis', 'William Fèvre', 'white', 'Chablis', 'Bourgogne', 'France', '["Chardonnay"]', '{"tannins":0,"acidity":8,"body":4,"fruit":5,"oak":0,"minerality":9,"butteriness":1,"sweetness":1}', false),
    ('Riesling', 'Trimbach', 'white', 'Alsace', 'Alsace', 'France', '["Riesling"]', '{"tannins":0,"acidity":9,"body":4,"fruit":6,"oak":0,"minerality":9,"butteriness":0,"sweetness":1}', false),
    ('Pinot Gris Réserve', 'Trimbach', 'white', 'Alsace', 'Alsace', 'France', '["Pinot Gris"]', '{"tannins":0,"acidity":6,"body":6,"fruit":7,"oak":0,"minerality":5,"butteriness":1,"sweetness":2}', false),
    ('Gewurztraminer', 'Trimbach', 'white', 'Alsace', 'Alsace', 'France', '["Gewurztraminer"]', '{"tannins":0,"acidity":5,"body":6,"fruit":9,"oak":0,"minerality":4,"butteriness":0,"sweetness":3}', false),
    ('Classic Riesling', 'Hugel', 'white', 'Alsace', 'Alsace', 'France', '["Riesling"]', '{"tannins":0,"acidity":9,"body":4,"fruit":6,"oak":0,"minerality":8,"butteriness":0,"sweetness":1}', false),
    ('Gentil', 'Hugel', 'white', 'Alsace', 'Alsace', 'France', '["Sylvaner","Pinot Blanc","Riesling","Gewurztraminer"]', '{"tannins":0,"acidity":7,"body":4,"fruit":7,"oak":0,"minerality":6,"butteriness":0,"sweetness":2}', false),
    ('Riesling', 'Wolfberger', 'white', 'Alsace', 'Alsace', 'France', '["Riesling"]', '{"tannins":0,"acidity":8,"body":4,"fruit":6,"oak":0,"minerality":7,"butteriness":0,"sweetness":1}', false),
    ('Sancerre', 'Henri Bourgeois', 'white', 'Sancerre', 'Vallée de la Loire', 'France', '["Sauvignon Blanc"]', '{"tannins":0,"acidity":9,"body":4,"fruit":6,"oak":0,"minerality":9,"butteriness":0,"sweetness":1}', false),
    ('Les Baronnes Sancerre', 'Henri Bourgeois', 'white', 'Sancerre', 'Vallée de la Loire', 'France', '["Sauvignon Blanc"]', '{"tannins":0,"acidity":9,"body":4,"fruit":6,"oak":0,"minerality":9,"butteriness":0,"sweetness":1}', false),
    ('Pouilly-Fumé', 'Domaine de Ladoucette', 'white', 'Pouilly-Fumé', 'Vallée de la Loire', 'France', '["Sauvignon Blanc"]', '{"tannins":0,"acidity":9,"body":4,"fruit":6,"oak":0,"minerality":9,"butteriness":0,"sweetness":1}', false),
    ('Brouilly', 'Georges Duboeuf', 'red', 'Brouilly', 'Beaujolais', 'France', '["Gamay"]', '{"tannins":3,"acidity":7,"body":4,"fruit":8,"oak":0,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Fleurie', 'Georges Duboeuf', 'red', 'Fleurie', 'Beaujolais', 'France', '["Gamay"]', '{"tannins":3,"acidity":7,"body":4,"fruit":8,"oak":0,"minerality":6,"butteriness":0,"sweetness":1}', false),

    -- ── Nouvelle-Zélande, Australie, Amériques ───────────────────────────────────
    ('Private Bin Sauvignon Blanc', 'Villa Maria', 'white', 'Marlborough', 'Marlborough', 'Nouvelle-Zélande', '["Sauvignon Blanc"]', '{"tannins":0,"acidity":9,"body":4,"fruit":9,"oak":0,"minerality":7,"butteriness":0,"sweetness":1}', false),
    ('Private Bin Pinot Noir', 'Villa Maria', 'red', 'Marlborough', 'Marlborough', 'Nouvelle-Zélande', '["Pinot Noir"]', '{"tannins":4,"acidity":7,"body":5,"fruit":8,"oak":3,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Private Bin Pinot Grigio', 'Villa Maria', 'white', 'East Coast', 'Hawke''s Bay', 'Nouvelle-Zélande', '["Pinot Gris"]', '{"tannins":0,"acidity":7,"body":4,"fruit":7,"oak":0,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Sauvignon Blanc', 'Oyster Bay', 'white', 'Marlborough', 'Marlborough', 'Nouvelle-Zélande', '["Sauvignon Blanc"]', '{"tannins":0,"acidity":9,"body":4,"fruit":9,"oak":0,"minerality":7,"butteriness":0,"sweetness":1}', false),
    ('Chardonnay', 'Oyster Bay', 'white', 'Marlborough', 'Marlborough', 'Nouvelle-Zélande', '["Chardonnay"]', '{"tannins":0,"acidity":7,"body":5,"fruit":7,"oak":3,"minerality":5,"butteriness":4,"sweetness":1}', false),
    ('Pinot Noir', 'Oyster Bay', 'red', 'Marlborough', 'Marlborough', 'Nouvelle-Zélande', '["Pinot Noir"]', '{"tannins":4,"acidity":7,"body":5,"fruit":8,"oak":3,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Sauvignon Blanc', 'Brancott Estate', 'white', 'Marlborough', 'Marlborough', 'Nouvelle-Zélande', '["Sauvignon Blanc"]', '{"tannins":0,"acidity":9,"body":4,"fruit":8,"oak":0,"minerality":7,"butteriness":0,"sweetness":1}', false),
    ('Sauvignon Blanc', 'Cloudy Bay', 'white', 'Marlborough', 'Marlborough', 'Nouvelle-Zélande', '["Sauvignon Blanc"]', '{"tannins":0,"acidity":9,"body":4,"fruit":9,"oak":0,"minerality":8,"butteriness":0,"sweetness":1}', false),
    ('Sauvignon Blanc', 'Mud House', 'white', 'Marlborough', 'Marlborough', 'Nouvelle-Zélande', '["Sauvignon Blanc"]', '{"tannins":0,"acidity":9,"body":4,"fruit":9,"oak":0,"minerality":6,"butteriness":0,"sweetness":1}', false),
    ('Sauvignon Blanc', 'Yealands', 'white', 'Marlborough', 'Marlborough', 'Nouvelle-Zélande', '["Sauvignon Blanc"]', '{"tannins":0,"acidity":9,"body":4,"fruit":9,"oak":0,"minerality":8,"butteriness":0,"sweetness":1}', false),
    ('Sauvignon Blanc', 'Greywacke', 'white', 'Marlborough', 'Marlborough', 'Nouvelle-Zélande', '["Sauvignon Blanc"]', '{"tannins":0,"acidity":9,"body":4,"fruit":8,"oak":1,"minerality":8,"butteriness":0,"sweetness":1}', false),
    ('Reserve Malbec', 'Trivento', 'red', 'Mendoza', 'Mendoza', 'Argentine', '["Malbec"]', '{"tannins":6,"acidity":5,"body":7,"fruit":8,"oak":5,"minerality":3,"butteriness":0,"sweetness":1}', false),
    ('Golden Reserve Malbec', 'Trivento', 'red', 'Luján de Cuyo', 'Mendoza', 'Argentine', '["Malbec"]', '{"tannins":7,"acidity":5,"body":8,"fruit":8,"oak":6,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Malbec', 'Catena', 'red', 'Mendoza', 'Mendoza', 'Argentine', '["Malbec"]', '{"tannins":7,"acidity":6,"body":8,"fruit":8,"oak":6,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Malbec', 'Alamos', 'red', 'Mendoza', 'Mendoza', 'Argentine', '["Malbec"]', '{"tannins":6,"acidity":5,"body":7,"fruit":8,"oak":4,"minerality":3,"butteriness":0,"sweetness":1}', false),
    ('Malbec Barrel Select', 'Bodega Norton', 'red', 'Mendoza', 'Mendoza', 'Argentine', '["Malbec"]', '{"tannins":6,"acidity":5,"body":7,"fruit":8,"oak":5,"minerality":3,"butteriness":0,"sweetness":1}', false),
    ('Cabernet Sauvignon', 'Casillero del Diablo', 'red', 'Valle Central', 'Valle Central', 'Chili', '["Cabernet Sauvignon"]', '{"tannins":7,"acidity":6,"body":7,"fruit":7,"oak":5,"minerality":3,"butteriness":0,"sweetness":1}', false),
    ('Carmenere', 'Casillero del Diablo', 'red', 'Valle Central', 'Valle Central', 'Chili', '["Carménère"]', '{"tannins":6,"acidity":5,"body":7,"fruit":7,"oak":5,"minerality":3,"butteriness":0,"sweetness":1}', false),
    ('Malbec', 'Casillero del Diablo', 'red', 'Rapel Valley', 'Valle Central', 'Chili', '["Malbec"]', '{"tannins":6,"acidity":5,"body":7,"fruit":8,"oak":4,"minerality":3,"butteriness":0,"sweetness":1}', false),
    ('Sauvignon Blanc', 'Casillero del Diablo', 'white', 'Casablanca Valley', 'Casablanca', 'Chili', '["Sauvignon Blanc"]', '{"tannins":0,"acidity":8,"body":4,"fruit":8,"oak":0,"minerality":6,"butteriness":0,"sweetness":1}', false),
    ('Bicicleta Pinot Noir', 'Cono Sur', 'red', 'Valle Central', 'Valle Central', 'Chili', '["Pinot Noir"]', '{"tannins":3,"acidity":7,"body":4,"fruit":8,"oak":2,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Bicicleta Viognier', 'Cono Sur', 'white', 'Colchagua Valley', 'Valle Central', 'Chili', '["Viognier"]', '{"tannins":0,"acidity":5,"body":6,"fruit":8,"oak":0,"minerality":3,"butteriness":2,"sweetness":1}', false),
    ('120 Cabernet Sauvignon', 'Santa Rita', 'red', 'Valle Central', 'Valle Central', 'Chili', '["Cabernet Sauvignon"]', '{"tannins":6,"acidity":5,"body":6,"fruit":7,"oak":3,"minerality":3,"butteriness":0,"sweetness":1}', false),
    ('Red Blend', '19 Crimes', 'red', 'South Eastern Australia', 'Australie-Méridionale', 'Australie', '["Shiraz","Cabernet Sauvignon","Grenache"]', '{"tannins":5,"acidity":4,"body":8,"fruit":9,"oak":6,"minerality":2,"butteriness":0,"sweetness":3}', false),
    ('Cali Red', '19 Crimes', 'red', 'California', 'Californie', 'États-Unis', '["Petite Sirah","Zinfandel"]', '{"tannins":5,"acidity":4,"body":8,"fruit":9,"oak":6,"minerality":2,"butteriness":0,"sweetness":3}', false),
    ('Shiraz', 'Yellow Tail', 'red', 'South Eastern Australia', 'Australie-Méridionale', 'Australie', '["Syrah"]', '{"tannins":4,"acidity":4,"body":7,"fruit":8,"oak":4,"minerality":2,"butteriness":0,"sweetness":3}', false),
    ('Pinot Grigio', 'Yellow Tail', 'white', 'South Eastern Australia', 'Australie-Méridionale', 'Australie', '["Pinot Grigio"]', '{"tannins":0,"acidity":6,"body":3,"fruit":7,"oak":0,"minerality":3,"butteriness":0,"sweetness":2}', false),
    ('Koonunga Hill Shiraz', 'Penfolds', 'red', 'South Australia', 'Australie-Méridionale', 'Australie', '["Syrah"]', '{"tannins":7,"acidity":5,"body":8,"fruit":8,"oak":6,"minerality":3,"butteriness":0,"sweetness":1}', false),
    ('Bin 28 Shiraz', 'Penfolds', 'red', 'South Australia', 'Australie-Méridionale', 'Australie', '["Syrah"]', '{"tannins":8,"acidity":5,"body":9,"fruit":9,"oak":7,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Bin 389 Cabernet Shiraz', 'Penfolds', 'red', 'South Australia', 'Australie-Méridionale', 'Australie', '["Cabernet Sauvignon","Syrah"]', '{"tannins":8,"acidity":6,"body":9,"fruit":8,"oak":8,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Chardonnay', 'Bread & Butter', 'white', 'California', 'Californie', 'États-Unis', '["Chardonnay"]', '{"tannins":0,"acidity":4,"body":7,"fruit":7,"oak":8,"minerality":2,"butteriness":9,"sweetness":2}', false),
    ('Pinot Noir', 'Bread & Butter', 'red', 'California', 'Californie', 'États-Unis', '["Pinot Noir"]', '{"tannins":3,"acidity":5,"body":6,"fruit":8,"oak":6,"minerality":2,"butteriness":0,"sweetness":2}', false),
    ('Cabernet Sauvignon', 'Bread & Butter', 'red', 'California', 'Californie', 'États-Unis', '["Cabernet Sauvignon"]', '{"tannins":6,"acidity":5,"body":8,"fruit":8,"oak":7,"minerality":2,"butteriness":0,"sweetness":2}', false),
    ('Apothic Red', 'Apothic', 'red', 'California', 'Californie', 'États-Unis', '["Zinfandel","Syrah","Merlot","Cabernet Sauvignon"]', '{"tannins":4,"acidity":4,"body":8,"fruit":9,"oak":6,"minerality":1,"butteriness":0,"sweetness":4}', false),
    ('Cabernet Sauvignon', 'Dark Horse', 'red', 'California', 'Californie', 'États-Unis', '["Cabernet Sauvignon"]', '{"tannins":6,"acidity":5,"body":8,"fruit":8,"oak":6,"minerality":2,"butteriness":0,"sweetness":2}', false),
    ('Vintner''s Reserve Chardonnay', 'Kendall-Jackson', 'white', 'California', 'Californie', 'États-Unis', '["Chardonnay"]', '{"tannins":0,"acidity":5,"body":7,"fruit":8,"oak":7,"minerality":3,"butteriness":7,"sweetness":2}', false),
    ('Cabernet Sauvignon', 'Josh Cellars', 'red', 'California', 'Californie', 'États-Unis', '["Cabernet Sauvignon"]', '{"tannins":6,"acidity":5,"body":8,"fruit":8,"oak":6,"minerality":2,"butteriness":0,"sweetness":2}', false),

    -- ── Espagne, Italie, Portugal, Allemagne ─────────────────────────────────────
    ('Tempranillo', 'Campo Viejo', 'red', 'Rioja', 'Rioja', 'Espagne', '["Tempranillo"]', '{"tannins":5,"acidity":6,"body":6,"fruit":7,"oak":4,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Reserva', 'Campo Viejo', 'red', 'Rioja', 'Rioja', 'Espagne', '["Tempranillo","Graciano","Mazuelo"]', '{"tannins":6,"acidity":6,"body":7,"fruit":6,"oak":7,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Gran Reserva', 'Campo Viejo', 'red', 'Rioja', 'Rioja', 'Espagne', '["Tempranillo","Graciano","Mazuelo"]', '{"tannins":6,"acidity":6,"body":7,"fruit":6,"oak":8,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Reserva', 'Marqués de Riscal', 'red', 'Rioja', 'Rioja', 'Espagne', '["Tempranillo","Graciano"]', '{"tannins":7,"acidity":6,"body":7,"fruit":6,"oak":8,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Rueda Verdejo', 'Marqués de Riscal', 'white', 'Rueda', 'Castille-et-León', 'Espagne', '["Verdejo"]', '{"tannins":0,"acidity":8,"body":4,"fruit":7,"oak":0,"minerality":7,"butteriness":0,"sweetness":1}', false),
    ('Crianza', 'Marqués de Cáceres', 'red', 'Rioja', 'Rioja', 'Espagne', '["Tempranillo","Garnacha"]', '{"tannins":6,"acidity":6,"body":6,"fruit":7,"oak":5,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Crianza', 'Ramón Bilbao', 'red', 'Rioja', 'Rioja', 'Espagne', '["Tempranillo"]', '{"tannins":6,"acidity":6,"body":7,"fruit":7,"oak":6,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Crianza', 'Cune', 'red', 'Rioja', 'Rioja', 'Espagne', '["Tempranillo","Garnacha","Mazuelo"]', '{"tannins":6,"acidity":6,"body":6,"fruit":7,"oak":5,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Faustino I Gran Reserva', 'Bodegas Faustino', 'red', 'Rioja', 'Rioja', 'Espagne', '["Tempranillo","Graciano","Mazuelo"]', '{"tannins":6,"acidity":6,"body":7,"fruit":6,"oak":8,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Faustino VII', 'Bodegas Faustino', 'red', 'Rioja', 'Rioja', 'Espagne', '["Tempranillo"]', '{"tannins":5,"acidity":6,"body":5,"fruit":7,"oak":3,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Sangre de Toro', 'Torres', 'red', 'Catalunya', 'Catalogne', 'Espagne', '["Garnacha","Cariñena"]', '{"tannins":6,"acidity":5,"body":7,"fruit":8,"oak":4,"minerality":3,"butteriness":0,"sweetness":1}', false),
    ('Viña Sol', 'Torres', 'white', 'Catalunya', 'Catalogne', 'Espagne', '["Parellada","Garnacha Blanca"]', '{"tannins":0,"acidity":8,"body":3,"fruit":7,"oak":0,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Celeste Crianza', 'Torres', 'red', 'Ribera del Duero', 'Castille-et-León', 'Espagne', '["Tempranillo"]', '{"tannins":7,"acidity":6,"body":8,"fruit":8,"oak":6,"minerality":4,"butteriness":0,"sweetness":1}', false),
    ('Cordon Negro Brut', 'Freixenet', 'sparkling', 'Cava', 'Catalogne', 'Espagne', '["Macabeo","Xarel-lo","Parellada"]', '{"tannins":0,"acidity":8,"body":3,"fruit":6,"oak":0,"minerality":5,"butteriness":2,"sweetness":1}', false),
    ('Prosecco DOC', 'Freixenet', 'sparkling', 'Prosecco', 'Vénétie', 'Italie', '["Glera"]', '{"tannins":0,"acidity":7,"body":3,"fruit":7,"oak":0,"minerality":4,"butteriness":1,"sweetness":3}', false),
    ('Villa Antinori Rosso', 'Marchesi Antinori', 'red', 'Toscana', 'Toscane', 'Italie', '["Sangiovese","Cabernet Sauvignon","Merlot"]', '{"tannins":7,"acidity":6,"body":7,"fruit":7,"oak":6,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Villa Antinori Bianco', 'Marchesi Antinori', 'white', 'Toscana', 'Toscane', 'Italie', '["Trebbiano","Malvasia","Pinot Grigio"]', '{"tannins":0,"acidity":7,"body":4,"fruit":6,"oak":0,"minerality":6,"butteriness":0,"sweetness":1}', false),
    ('Chianti', 'Ruffino', 'red', 'Chianti', 'Toscane', 'Italie', '["Sangiovese"]', '{"tannins":5,"acidity":7,"body":5,"fruit":6,"oak":2,"minerality":5,"butteriness":0,"sweetness":1}', false),
    ('Riserva Ducale Chianti Classico', 'Ruffino', 'red', 'Chianti Classico', 'Toscane', 'Italie', '["Sangiovese"]', '{"tannins":7,"acidity":7,"body":7,"fruit":6,"oak":6,"minerality":6,"butteriness":0,"sweetness":1}', false),
    ('Pinot Grigio Valdadige', 'Santa Margherita', 'white', 'Valdadige', 'Haut-Adige', 'Italie', '["Pinot Grigio"]', '{"tannins":0,"acidity":8,"body":4,"fruit":6,"oak":0,"minerality":7,"butteriness":0,"sweetness":1}', false),
    ('Nipozzano Chianti Rufina Riserva', 'Frescobaldi', 'red', 'Chianti Rufina', 'Toscane', 'Italie', '["Sangiovese"]', '{"tannins":7,"acidity":7,"body":7,"fruit":6,"oak":6,"minerality":6,"butteriness":0,"sweetness":1}', false),
    ('Campofiorin', 'Masi', 'red', 'Veneto', 'Vénétie', 'Italie', '["Corvina","Rondinella","Molinara"]', '{"tannins":6,"acidity":6,"body":7,"fruit":8,"oak":5,"minerality":4,"butteriness":0,"sweetness":2}', false),
    ('Prosecco DOC', 'La Marca', 'sparkling', 'Prosecco', 'Vénétie', 'Italie', '["Glera"]', '{"tannins":0,"acidity":7,"body":3,"fruit":7,"oak":0,"minerality":4,"butteriness":1,"sweetness":3}', false),
    ('Prosecco Brut', 'Mionetto', 'sparkling', 'Prosecco', 'Vénétie', 'Italie', '["Glera"]', '{"tannins":0,"acidity":7,"body":3,"fruit":7,"oak":0,"minerality":4,"butteriness":1,"sweetness":2}', false),
    ('Bottega Gold Prosecco', 'Bottega', 'sparkling', 'Prosecco', 'Vénétie', 'Italie', '["Glera"]', '{"tannins":0,"acidity":7,"body":3,"fruit":8,"oak":0,"minerality":4,"butteriness":1,"sweetness":3}', false),
    ('Prosecco', 'Martini', 'sparkling', 'Prosecco', 'Vénétie', 'Italie', '["Glera"]', '{"tannins":0,"acidity":7,"body":3,"fruit":7,"oak":0,"minerality":3,"butteriness":1,"sweetness":3}', false),
    ('Asti', 'Martini', 'sparkling', 'Asti', 'Piémont', 'Italie', '["Moscato"]', '{"tannins":0,"acidity":5,"body":3,"fruit":9,"oak":0,"minerality":2,"butteriness":0,"sweetness":8}', false),
    ('Mateus Rosé', 'Sogrape', 'rose', 'Vinho', 'Douro', 'Portugal', '["Baga","Rufete"]', '{"tannins":1,"acidity":7,"body":3,"fruit":7,"oak":0,"minerality":3,"butteriness":0,"sweetness":3}', false),
    ('Casal Garcia Vinho Verde', 'Aveleda', 'white', 'Vinho Verde', 'Minho', 'Portugal', '["Loureiro","Trajadura","Arinto"]', '{"tannins":0,"acidity":9,"body":2,"fruit":7,"oak":0,"minerality":7,"butteriness":0,"sweetness":2}', false),
    ('Six Grapes Reserve Port', 'Graham''s', 'fortified', 'Porto', 'Douro', 'Portugal', '["Touriga Nacional","Touriga Franca"]', '{"tannins":7,"acidity":5,"body":10,"fruit":9,"oak":5,"minerality":3,"butteriness":0,"sweetness":9}', false),
    ('Fine Ruby Port', 'Taylor''s', 'fortified', 'Porto', 'Douro', 'Portugal', '["Touriga Nacional","Tinta Roriz"]', '{"tannins":6,"acidity":5,"body":9,"fruit":9,"oak":4,"minerality":3,"butteriness":0,"sweetness":9}', false),
    ('Special Reserve Port', 'Cockburn''s', 'fortified', 'Porto', 'Douro', 'Portugal', '["Touriga Nacional","Touriga Franca"]', '{"tannins":6,"acidity":5,"body":9,"fruit":9,"oak":5,"minerality":3,"butteriness":0,"sweetness":9}', false),
    ('Dr. L Riesling', 'Dr. Loosen', 'white', 'Mosel', 'Moselle', 'Allemagne', '["Riesling"]', '{"tannins":0,"acidity":9,"body":3,"fruit":8,"oak":0,"minerality":8,"butteriness":0,"sweetness":4}', false),

    -- ── Champagnes & Crémants de linéaire ────────────────────────────────────────
    ('Impérial Brut', 'Moët & Chandon', 'sparkling', 'Champagne', 'Champagne', 'France', '["Pinot Noir","Meunier","Chardonnay"]', '{"tannins":0,"acidity":8,"body":4,"fruit":6,"oak":1,"minerality":7,"butteriness":4,"sweetness":2}', false),
    ('Rosé Impérial', 'Moët & Chandon', 'sparkling', 'Champagne', 'Champagne', 'France', '["Pinot Noir","Meunier","Chardonnay"]', '{"tannins":0,"acidity":8,"body":4,"fruit":8,"oak":1,"minerality":6,"butteriness":3,"sweetness":2}', false),
    ('Yellow Label Brut', 'Veuve Clicquot', 'sparkling', 'Champagne', 'Champagne', 'France', '["Pinot Noir","Chardonnay","Meunier"]', '{"tannins":0,"acidity":8,"body":5,"fruit":6,"oak":1,"minerality":7,"butteriness":5,"sweetness":2}', false),
    ('Brut Réserve', 'Taittinger', 'sparkling', 'Champagne', 'Champagne', 'France', '["Chardonnay","Pinot Noir","Meunier"]', '{"tannins":0,"acidity":9,"body":4,"fruit":6,"oak":0,"minerality":8,"butteriness":4,"sweetness":1}', false),
    ('Special Cuvée Brut', 'Bollinger', 'sparkling', 'Champagne', 'Champagne', 'France', '["Pinot Noir","Chardonnay","Meunier"]', '{"tannins":0,"acidity":8,"body":6,"fruit":6,"oak":4,"minerality":7,"butteriness":7,"sweetness":1}', false),
    ('Brut Réserve', 'Pol Roger', 'sparkling', 'Champagne', 'Champagne', 'France', '["Pinot Noir","Chardonnay","Meunier"]', '{"tannins":0,"acidity":9,"body":5,"fruit":6,"oak":1,"minerality":8,"butteriness":5,"sweetness":1}', false),
    ('Collection', 'Louis Roederer', 'sparkling', 'Champagne', 'Champagne', 'France', '["Chardonnay","Pinot Noir","Meunier"]', '{"tannins":0,"acidity":9,"body":5,"fruit":6,"oak":2,"minerality":8,"butteriness":5,"sweetness":1}', false),
    ('R de Ruinart', 'Ruinart', 'sparkling', 'Champagne', 'Champagne', 'France', '["Chardonnay","Pinot Noir","Meunier"]', '{"tannins":0,"acidity":9,"body":4,"fruit":6,"oak":1,"minerality":8,"butteriness":5,"sweetness":1}', false),
    ('Blanc de Blancs', 'Ruinart', 'sparkling', 'Champagne', 'Champagne', 'France', '["Chardonnay"]', '{"tannins":0,"acidity":9,"body":4,"fruit":7,"oak":0,"minerality":9,"butteriness":5,"sweetness":1}', false),
    ('La Cuvée Brut', 'Laurent-Perrier', 'sparkling', 'Champagne', 'Champagne', 'France', '["Chardonnay","Pinot Noir","Meunier"]', '{"tannins":0,"acidity":9,"body":4,"fruit":6,"oak":0,"minerality":8,"butteriness":3,"sweetness":1}', false),
    ('Cuvée Rosé', 'Laurent-Perrier', 'sparkling', 'Champagne', 'Champagne', 'France', '["Pinot Noir"]', '{"tannins":0,"acidity":8,"body":4,"fruit":8,"oak":0,"minerality":7,"butteriness":3,"sweetness":1}', false),
    ('Cuvée Brut', 'Piper-Heidsieck', 'sparkling', 'Champagne', 'Champagne', 'France', '["Pinot Noir","Meunier","Chardonnay"]', '{"tannins":0,"acidity":8,"body":5,"fruit":7,"oak":1,"minerality":6,"butteriness":4,"sweetness":2}', false),
    ('Brut Réserve', 'Charles Heidsieck', 'sparkling', 'Champagne', 'Champagne', 'France', '["Pinot Noir","Chardonnay","Meunier"]', '{"tannins":0,"acidity":8,"body":6,"fruit":7,"oak":2,"minerality":7,"butteriness":7,"sweetness":1}', false),
    ('Réserve Exclusive Brut', 'Nicolas Feuillatte', 'sparkling', 'Champagne', 'Champagne', 'France', '["Meunier","Pinot Noir","Chardonnay"]', '{"tannins":0,"acidity":8,"body":4,"fruit":7,"oak":0,"minerality":6,"butteriness":3,"sweetness":2}', false),
    ('Cordon Rouge', 'G.H. Mumm', 'sparkling', 'Champagne', 'Champagne', 'France', '["Pinot Noir","Chardonnay","Meunier"]', '{"tannins":0,"acidity":8,"body":5,"fruit":6,"oak":1,"minerality":6,"butteriness":4,"sweetness":2}', false),
    ('Brut Royal', 'Pommery', 'sparkling', 'Champagne', 'Champagne', 'France', '["Chardonnay","Pinot Noir","Meunier"]', '{"tannins":0,"acidity":9,"body":4,"fruit":6,"oak":0,"minerality":7,"butteriness":3,"sweetness":2}', false),
    ('Le Black Label Brut', 'Lanson', 'sparkling', 'Champagne', 'Champagne', 'France', '["Pinot Noir","Chardonnay","Meunier"]', '{"tannins":0,"acidity":9,"body":4,"fruit":6,"oak":0,"minerality":8,"butteriness":2,"sweetness":2}', false),
    ('Brut Classic', 'Deutz', 'sparkling', 'Champagne', 'Champagne', 'France', '["Pinot Noir","Chardonnay","Meunier"]', '{"tannins":0,"acidity":8,"body":5,"fruit":6,"oak":1,"minerality":7,"butteriness":5,"sweetness":1}', false),
    ('Brut Rosé', 'Billecart-Salmon', 'sparkling', 'Champagne', 'Champagne', 'France', '["Chardonnay","Meunier","Pinot Noir"]', '{"tannins":0,"acidity":9,"body":4,"fruit":8,"oak":0,"minerality":8,"butteriness":4,"sweetness":1}', false),
    ('Grand Brut', 'Perrier-Jouët', 'sparkling', 'Champagne', 'Champagne', 'France', '["Meunier","Pinot Noir","Chardonnay"]', '{"tannins":0,"acidity":8,"body":4,"fruit":7,"oak":0,"minerality":7,"butteriness":4,"sweetness":2}', false),
    ('Saphir Brut', 'Bouvet Ladubay', 'sparkling', 'Crémant de Loire', 'Vallée de la Loire', 'France', '["Chenin Blanc","Chardonnay"]', '{"tannins":0,"acidity":8,"body":4,"fruit":6,"oak":0,"minerality":7,"butteriness":3,"sweetness":1}', false),
    ('Crémant de Bourgogne Brut', 'Bailly Lapierre', 'sparkling', 'Crémant de Bourgogne', 'Bourgogne', 'France', '["Pinot Noir","Chardonnay","Gamay"]', '{"tannins":0,"acidity":8,"body":4,"fruit":6,"oak":0,"minerality":7,"butteriness":3,"sweetness":1}', false),
    ('Crémant d''Alsace Brut', 'Arthur Metz', 'sparkling', 'Crémant d''Alsace', 'Alsace', 'France', '["Pinot Blanc","Pinot Gris","Riesling"]', '{"tannins":0,"acidity":8,"body":3,"fruit":6,"oak":0,"minerality":6,"butteriness":2,"sweetness":2}', false),
    ('Crémant de Bordeaux Brut', 'Calvet', 'sparkling', 'Crémant de Bordeaux', 'Bordeaux', 'France', '["Sémillon","Cabernet Franc"]', '{"tannins":0,"acidity":8,"body":3,"fruit":6,"oak":0,"minerality":6,"butteriness":2,"sweetness":2}', false)
)
INSERT INTO public.catalogue_rayons_communautaire (
  cle_vin, nom, producteur, millesime, type_vin, appellation, region, pays,
  cepages, metriques, est_mdd, nb_observations, vu_premiere_fois, vu_derniere_fois
)
SELECT
  left(public._normaliser_cle_rayon_tmp(s.producteur) || '|' || public._normaliser_cle_rayon_tmp(s.nom) || '||' || s.type_vin, 220),
  left(s.nom, 180),
  left(s.producteur, 140),
  NULL,
  s.type_vin,
  s.appellation,
  s.region,
  s.pays,
  s.cepages::jsonb,
  s.metriques::jsonb,
  s.est_mdd,
  2,
  now(),
  now()
FROM seeds s
ON CONFLICT (cle_vin) DO NOTHING;

-- Backfill idempotent depuis `public.wines` (zéro donnée personnelle, uniquement vins fiables).
INSERT INTO public.catalogue_rayons_communautaire (
  cle_vin, nom, producteur, millesime, type_vin, appellation, region, pays,
  cepages, metriques, est_mdd, nb_observations, vu_premiere_fois, vu_derniere_fois
)
SELECT DISTINCT ON (cle)
  cle,
  nom,
  producteur,
  millesime,
  type_vin,
  appellation,
  region,
  pays,
  cepages,
  metriques,
  FALSE,
  1,
  now(),
  now()
FROM (
  SELECT
    left(
      public._normaliser_cle_rayon_tmp(w.producer) || '|' ||
      public._normaliser_cle_rayon_tmp(w.name) || '|' ||
      coalesce(CASE WHEN w.vintage BETWEEN 1900 AND 2035 THEN w.vintage::text ELSE '' END, '') || '|' ||
      CASE WHEN lower(coalesce(w.wine_type, '')) IN ('red', 'white', 'rose', 'sparkling', 'dessert', 'fortified')
           THEN lower(w.wine_type) ELSE 'red' END,
      220
    ) AS cle,
    left(trim(w.name), 180) AS nom,
    NULLIF(left(trim(coalesce(w.producer, '')), 140), '') AS producteur,
    CASE WHEN w.vintage BETWEEN 1900 AND 2035 THEN w.vintage ELSE NULL END AS millesime,
    CASE WHEN lower(coalesce(w.wine_type, '')) IN ('red', 'white', 'rose', 'sparkling', 'dessert', 'fortified')
         THEN lower(w.wine_type) ELSE 'red' END AS type_vin,
    NULLIF(left(trim(coalesce(w.appellation, '')), 120), '') AS appellation,
    NULLIF(left(trim(coalesce(w.region, '')), 100), '') AS region,
    NULLIF(left(trim(coalesce(w.country, '')), 80), '') AS pays,
    CASE WHEN w.grapes IS NOT NULL AND jsonb_typeof(w.grapes) = 'array' THEN w.grapes ELSE '[]'::jsonb END AS cepages,
    CASE WHEN w.sensory_vector IS NOT NULL AND jsonb_typeof(w.sensory_vector) = 'object' THEN w.sensory_vector ELSE NULL END AS metriques
  FROM public.wines w
  WHERE length(trim(coalesce(w.name, ''))) >= 3
    AND public.est_nom_vin_rayon_fiable(w.name, w.producer)
) sub
WHERE length(cle) >= 3
ON CONFLICT (cle_vin) DO NOTHING;

DROP FUNCTION IF EXISTS public._normaliser_cle_rayon_tmp(TEXT);
