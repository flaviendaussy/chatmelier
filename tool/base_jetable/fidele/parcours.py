"""Le parcours complet à deux comptes, comme l'app et la page invitée le font, sur la base fidèle.

Chaque geste passe par les droits et les politiques réels (rôles `authenticated` et `anon`). Lancé par
`base_fidele.sh` ; sort en erreur au premier écart.
"""
import json, subprocess, sys, uuid
U="postgresql://supabase_admin@127.0.0.1:55433/postgres"
ids={}
import random; SUF=str(random.randint(1000,9999))
def sql(q, qui=None, anonyme=False, role='authenticated'):
    pre=''
    if qui is not None or role=='anon':
        sub = f"'{ids[qui]}'" if qui else 'NULL'
        pre=f"SELECT public.essai_session({sub}::uuid, {'true' if anonyme else 'false'});\nSET ROLE {role};\n"
    r=subprocess.run(['psql',U,'-X','-q','-A','-t','-v','ON_ERROR_STOP=1'],input=pre+q,capture_output=True,text=True)
    sortie=[l for l in r.stdout.strip().split('\n') if l]
    return (r.returncode==0, (sortie[-1] if sortie else ''), r.stderr.strip().split('\n')[0][:230])
ok=ko=0
def essai(nom,q,qui=None,attendu=True,**k):
    global ok,ko
    b,s,e=sql(q,qui,**k)
    bon=(b==attendu)
    ok+=bon; ko+=(not bon)
    if not bon: print(f"✗ {nom} [{qui}] → {e or s}")
    return s
def compte(nom,meta,email,anonyme=False):
    ids[nom]=str(uuid.uuid4())
    sql(f"INSERT INTO auth.users(id,email,is_anonymous,raw_user_meta_data) VALUES ('{ids[nom]}',{'NULL' if email is None else chr(39)+email+chr(39)},{str(anonyme).lower()},'{json.dumps(meta)}');")
compte('F',{'display_name':'FlavienT'},'ft'+SUF+'@x.fr'); compte('C',{'display_name':'CaroT'},'ct'+SUF+'@x.fr'); compte('A',{},'axel'+SUF+'@x.fr'); compte('I',{},None,True); compte('ADM',{'display_name':'Admin'},'adm'+SUF+'@x.fr')
sql(f"ALTER TABLE public.profiles DISABLE TRIGGER USER; UPDATE public.profiles SET is_admin=true WHERE id='{ids['ADM']}'; ALTER TABLE public.profiles ENABLE TRIGGER USER;")
V,V2=str(uuid.uuid4()),str(uuid.uuid4())
cave=essai('ma cave',f"SELECT id FROM public.cellars WHERE owner_id='{ids['F']}' LIMIT 1;",'F')
essai('vin',f"INSERT INTO public.wines(id,name,producer,vintage,wine_type,region,grapes) VALUES('{V}','Côtes du Rhône','Jamet',2024,'red','Rhône','[{{\"name\":\"Syrah\"}}]');",'F')
essai('bouteille',f"INSERT INTO public.bottles(cellar_id,wine_id,added_by,owner_id,quantity) VALUES('{cave}','{V}','{ids['F']}','{ids['F']}',2);",'F')
b=essai('id bouteille',f"SELECT id FROM public.bottles WHERE wine_id='{V}';",'F')
essai('modifier bouteille',f"UPDATE public.bottles SET quantity=3, rack='A' WHERE id='{b}';",'F')
essai('journal',f"INSERT INTO public.tasting_log(bottle_id,wine_id,user_id,cellar_id,rating,rating_scale) VALUES('{b}','{V}','{ids['F']}','{cave}',9.5,10);",'F')
essai('statistiques de cave',f"SELECT public.get_cellar_stats('{cave}');",'F')
essai('modifier sa note',f"UPDATE public.tasting_log SET rating=8 WHERE user_id='{ids['F']}';",'F')
# amis
essai('demande d\'ami',f"SELECT public.demander_amitie('{ids['C']}');",'F')
essai('accepter l\'ami',f"SELECT public.accepter_amitie('{ids['F']}');",'C')
essai('chercher un membre',"SELECT count(*) FROM public.chercher_des_membres('CaroT');",'F')
essai('demande d\'accès à la cave',f"SELECT public.request_friend_cellar_access('{ids['F']}','editor','{cave}','svp');",'C')
essai('invitation de cave',f"INSERT INTO public.cellar_invites(cellar_id,invited_by,invited_email,role) VALUES('{cave}','{ids['F']}','ct{SUF}@x.fr','editor');",'F')
code=essai('code de l\'invitation',f"SELECT invite_code FROM public.cellar_invites WHERE cellar_id='{cave}' LIMIT 1;",'F')
essai('accepter l\'invitation',f"SELECT public.accept_invite_by_code('{code}');",'C')
essai('Caro ajoute dans la cave partagée',f"INSERT INTO public.bottles(cellar_id,wine_id,added_by,owner_id) VALUES('{cave}','{V}','{ids['C']}','{ids['C']}');",'C')
essai('changer un rôle',f"SELECT public.update_member_role('{cave}','{ids['C']}','viewer');",'F')
essai('lecteur : pas d\'ajout',f"INSERT INTO public.bottles(cellar_id,wine_id,added_by,owner_id) VALUES('{cave}','{V}','{ids['C']}','{ids['C']}');",'C',attendu=False)
s=essai('Caro voit la note de Flavien (cave partagée)',f"SELECT count(*) FROM public.tasting_log WHERE user_id='{ids['F']}';",'C'); print('   journal de Caro : dégustations de Flavien visibles =',s)
# dégustations
essai('inviter à noter',f"SELECT public.inviter_a_noter('{ids['C']}','{{\"nom\":\"Côtes du Rhône\",\"producteur\":\"Jamet\",\"millesime\":2024,\"couleur\":\"red\"}}'::jsonb,'Chez nous');",'F')
essai('proposer une dégustation',f"SELECT public.proposer_degustation('{ids['C']}','{{\"nom\":\"Côtes du Rhône\",\"producteur\":\"Jamet\",\"millesime\":2024,\"couleur\":\"red\"}}'::jsonb,8.5,'{{}}'::jsonb);",'F')
d=essai('proposition reçue',f"SELECT data->>'degustation_id' FROM public.user_notifications WHERE user_id='{ids['C']}' AND type='degustation_a_accepter' LIMIT 1;",'C')
essai('accepter la dégustation',f"SELECT public.accepter_degustation('{d}');",'C')
# palais
essai('copie du palais',f"INSERT INTO public.palais_utilisateur(user_id,profils,preuves,historique) VALUES('{ids['F']}','[]','[]','[]') ON CONFLICT(user_id) DO UPDATE SET profils=EXCLUDED.profils;",'F')
essai('palais d\'un ami',f"SELECT public.palais_d_un_ami('{ids['F']}');",'C')
# table
c=essai('ouvrir une table',"SELECT code FROM public.open_table_session('Vagabond','{\"wines\":[]}'::jsonb);",'F')
essai('rejoindre (ami)',f"SELECT * FROM public.join_table_session('{c}','CaroT','{{}}'::jsonb);",'C')
essai('rejoindre (invité QR)',f"SELECT * FROM public.join_table_session('{c}','Camille','{{}}'::jsonb);",'I',anonyme=True)
essai('rejoindre (sans session)',f"SELECT * FROM public.join_table_session('{c}','Zoé','{{}}'::jsonb);",None,role='anon')
essai('rejoindre (compte e-mail sans nom)',f"SELECT * FROM public.join_table_session('{c}','Axel','{{}}'::jsonb);",'A')
essai('lire les convives',f"SELECT count(*) FROM public.read_table_session_guests('{c}');",None,role='anon')
essai('lire la carte',f"SELECT * FROM public.lire_carte_de_table('{c}');",None,role='anon')
essai('choisir des vins',f"SELECT public.choisir_vins_de_table('{c}','[]'::jsonb);",'F')
essai('publier le résultat',f"SELECT public.publier_resultat_table('{c}','{{}}'::jsonb);",'F')
essai('état de la table',f"SELECT * FROM public.lire_etat_table('{c}');",None,role='anon')
# invité : noter un verre, code de reprise
essai('invité : vin',f"INSERT INTO public.wines(id,name,wine_type) VALUES('{V2}','Verre','red');",'I',anonyme=True)
essai('invité : note un verre',f"INSERT INTO public.tasting_log(wine_id,user_id,rating,is_external) VALUES('{V2}','{ids['I']}',7,true);",'I',anonyme=True)
r=essai('invité : code de reprise',"SELECT public.creer_code_de_reprise();",'I',anonyme=True)
essai('invité : pas d\'amis',f"SELECT public.demander_amitie('{ids['F']}');",'I',attendu=False,anonyme=True)
compte('N',{},None,True)
s=essai('reprise sur un autre appareil',f"SELECT public.reprendre_avec_code('{r}');",'N',anonyme=True); print('   reprise :',s)
essai('quota d\'IA',"SELECT public.consommer_quota_ia('chat');",'A')
essai('carte du lieu',"SELECT public.deposer_carte('osm:node/123','Vagabond',51.46,-0.16,'{\"wines\":[{\"name\":\"x\"}]}'::jsonb,'fr');",'F')
essai('cartes proches',"SELECT count(*) FROM public.cartes_proches(51.46,-0.16,200);",'C')
essai('push',"SELECT public.enregistrer_appareil_push('jeton-d-essai-0123456789-0123456789','ios','fr',60,'{}'::jsonb,'1.16');",'A')
for f in ('admin_personnes(30)','admin_resume(30)','admin_retours(30)','admin_erreurs(7)','admin_economie(30)','admin_croissance(30)','admin_usages(30)','admin_versions(30)','admin_reglages()',"admin_erreurs_par_jour(30)","admin_metriques_quotidiennes(30)","admin_repartitions(30)"):
    essai('console : '+f, f"SELECT count(*) FROM (SELECT * FROM public.{f}) x;",'ADM')
essai('console : couper la pub',"SELECT public.admin_regler('politique_pub','{\"videos\":false,\"chat_offerts\":5,\"cote_offertes\":3,\"soiree_heures\":4,\"chat_par_video\":8,\"annonce_tous_les\":0,\"questions_carte_offertes\":3}'::jsonb);",'ADM')
essai('console interdite aux autres',"SELECT count(*) FROM public.admin_personnes(30);",'F',attendu=False)
essai('purge des invités anciens',"SELECT public.purge_comptes_anonymes(30);")
essai('supprimer son compte',"SELECT public.delete_user_account();",'A')
print(f"{ok} essais conformes, {ko} écart(s)")
sys.exit(1 if ko else 0)
