-- A QuizHungary hivatalos profilja és 30 induló kvíze, a meglévő kérdésbankból válogatva.
-- A fióknak nincs jelszava, bejelentkezni nem lehet vele. Többszöri futtatás sem duplikál.
insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at, confirmation_token, recovery_token,
    email_change, email_change_token_new, email_change_token_current, phone_change, phone_change_token, reauthentication_token)
  values ('00000000-0000-0000-0000-000000000000', 'a0000000-0000-4000-8000-000000000001', 'authenticated', 'authenticated',
    'hivatalos-kvizek@quizhungary.com', '', now(), '{"provider":"email","providers":["email"]}',
    '{"username":"QuizHungary"}', now(), now(), '', '', '', '', '', '', '', '')
  on conflict (id) do nothing;
update public.profiles set is_official = true, avatar_color = '#e8192c',
    bio = 'A QuizHungary hivatalos kvízei. Kövess, és szólunk, ha új érkezik!'
  where id = 'a0000000-0000-4000-8000-000000000001';

-- Egy sor egy kérdés: kérdés|válasz|válasz|válasz|helyes válasz indexe
insert into public.user_quizzes (id, author_id, title, description, category, questions, status, published_at)
select ('a0000000-0000-4000-8000-0000000001' || lpad(n::text, 2, '0'))::uuid, 'a0000000-0000-4000-8000-000000000001',
  title, description, category,
  (select jsonb_agg(jsonb_build_object('q', f[1], 'img', null, 'o', jsonb_build_array(f[2], f[3], f[4]), 'a', f[5]::int) order by i)
   from regexp_split_to_table(lines, E'\n') with ordinality l(line, i), string_to_array(line, '|') f),
  'published', now() - n * interval '1 second'
from (values
  (1, 'Ismered Magyarországot?', 'Tájak, folyók és városok itthonról.', 'foldrajz', 'Hány szomszédos országa van Magyarországnak?|5|7|9|1
Melyik hegység csúcsa a Kékes?|Bükk|Mátra|Mecsek|1
Melyik hegységben van Lillafüred?|Mátra|Bükk|Zemplén|1
Melyik városban van a Hősök tere?|Szeged|Budapest|Debrecen|1
Hol ered a Tisza?|Ukrajnában|Romániában|Szlovákiában|0
Melyik alföldi város híres a barackpálinkájáról?|Kecskemét|Békéscsaba|Szolnok|0
Melyik nemzeti park védi a Fertő tavat?|Fertő-Hanság NP|Őrségi NP|Balaton-felvidéki NP|0
Melyik alföldi település határában áll a Kilenclyukú híd, az ország leghosszabb közúti kőhídja?|Hortobágy|Karcag|Balmazújváros|0
Melyik magyar település a legmagasabban fekvő?|Mátraszentimre|Kékestető|Galyatető|0
Mekkora Magyarország lakossága megközelítőleg?|8,5 millió|9,6 millió|10,8 millió|1'),
  (2, 'Európa-kvíz: átmész a vizsgán?', 'Országok és tájak a kontinensünkről.', 'foldrajz', 'Melyik ország fővárosa Párizs?|Olaszország|Franciaország|Spanyolország|1
Melyik ország fővárosa Bécs?|Svájc|Ausztria|Németország|1
Melyik ország alakja csizmára hasonlít?|Görögország|Olaszország|Portugália|1
Melyik félszigeten fekszik Spanyolország?|Appennini|Ibériai|Balkán|1
Melyik a leghosszabb folyó Európában?|Duna|Volga|Rajna|1
Melyik két kontinensen fekszik Isztambul?|Európa és Ázsia|Ázsia és Afrika|Európa és Afrika|0
Melyik aktív vulkán van Szicílián?|Vezúv|Etna|Stromboli|1
Mi Izland fővárosa?|Reykjavík|Nuuk|Tórshavn|0
Melyik szigetcsoporthoz tartozik Mallorca?|Kanári-szigetek|Baleár-szigetek|Azori-szigetek|1
Hány hivatalos nyelve van Svájcnak?|2|4|6|1'),
  (3, 'Fővárosok villámkvíze', 'Melyik országnak mi a fővárosa?', 'foldrajz', 'Mi Olaszország fővárosa?|Milánó|Róma|Nápoly|1
Mi Egyiptom fővárosa?|Alexandria|Kairó|Luxor|1
Mi Horvátország fővárosa?|Split|Zágráb|Fiume|1
Mi Kanada fővárosa?|Toronto|Ottawa|Vancouver|1
Mi Hollandia fővárosa?|Rotterdam|Amszterdam|Hága|1
Mi Dél-Afrika közigazgatási fővárosa?|Johannesburg|Pretoria|Fokváros|1
Mi Ukrajna fővárosa?|Harkiv|Kijev|Odessza|1
Mi Indonézia fővárosa?|Bali|Jakarta|Surabaya|1
Mi Kazahsztán fővárosa?|Almati|Asztana|Simkent|1
Mi Sri Lanka törvényhozási fővárosa?|Colombo|Sri Jayawardenepura Kotte|Kandy|1'),
  (4, 'Óceánok, tengerek, szigetek', 'Merülj el a vizek világában!', 'foldrajz', 'Melyik tenger van Olaszország és Horvátország között?|Adriai-tenger|Fekete-tenger|Égei-tenger|0
Melyik óceán van Európa és Amerika között?|Csendes|Atlanti|Indiai|1
Melyik csatorna köti össze a Földközi- és a Vörös-tengert?|Panama-csatorna|Szuezi-csatorna|Korinthoszi-csatorna|1
Melyik óceánban van a Nagy-korallzátony?|Indiai|Csendes|Atlanti|1
Hol találhatók a Maldív-szigetek?|Csendes-óceán|Indiai-óceán|Atlanti-óceán|1
Melyik tenger fekszik Svédország és Finnország között?|Északi-tenger|Balti-tenger|Norvég-tenger|1
Mi a korallzátonyokat felépítő élőlény?|Alga|Korallpolip|Kagyló|1
Melyik ország partjainál van a Nagy-korallzátony?|Indonézia|Ausztrália|Fülöp-szigetek|1
Melyik tenger "tenger partok nélkül"?|Sargasso-tenger|Korall-tenger|Tasman-tenger|0
Mennyi a világóceán átlagos mélysége?|Kb. 1 500 m|Kb. 3 700 m|Kb. 6 000 m|1'),
  (5, 'A világ csodái', 'Extrém helyek és természeti csodák.', 'foldrajz', 'Melyik ázsiai országban épült a világ leghosszabb ókori védőfala?|Japán|Kína|Mongólia|1
Melyik sivatag a világ legnagyobb forró sivataga?|Góbi|Szahara|Kalahári|1
Melyik a világ leghosszabb hegylánca a felszínen?|Himalája|Andok|Sziklás-hegység|1
Melyik vízesés a világ legmagasabbja?|Niagara|Angel-vízesés|Iguazú|1
Melyik országhoz tartozik Grönland?|Kanada|Dánia|Norvégia|1
Melyik a világ legnagyobb esőerdője?|Kongói|Amazonasi|Borneói|1
Melyik gejzírekről híres nemzeti park van az USA-ban?|Yosemite|Yellowstone|Zion|1
Melyik ország területén van az Amazonas legnagyobb része?|Peru|Brazília|Kolumbia|1
Melyik folyó vízhozama a legnagyobb a világon?|Nílus|Amazonas|Kongó|1
Hány "nyolcezres" hegycsúcs van a Földön?|10|14|18|1'),
  (6, 'Magyar történelem: 10 kérdés', 'A honfoglalástól napjainkig.', 'tortenelem', 'Ki írta a Nemzeti dalt?|Arany János|Petőfi Sándor|Vörösmarty Mihály|1
Melyik csatában győzte le a török a magyar sereget 1526-ban?|Nándorfehérvári|Mohácsi|Egri|1
Melyik évben volt a kiegyezés?|1848|1867|1896|1
Melyik évben volt a tatárjárás?|1141-42|1241-42|1341-42|1
Ki volt a magyar szabadságharc kormányzója 1849-ben?|Kossuth Lajos|Görgei Artúr|Batthyány Lajos|0
Ki volt Magyarország kormányzója 1920-1944 között?|Horthy Miklós|Bethlen István|Teleki Pál|0
Melyik magyar király uralkodott a leghosszabb ideig?|I. Ferenc József|Zsigmond|Mátyás|0
Hol kötötték meg a Rákóczi-szabadságharcot lezáró békét?|Szatmáron|Pozsonyban|Kassán|0
Melyik évben halt ki az Árpád-ház?|1290|1301|1310|1
Melyik évben avatták szentté István királyt?|1083|1183|1000|0'),
  (7, 'Fáraók, istenek, gladiátorok', 'Utazás az ókorba.', 'tortenelem', 'Kiről kapta nevét Athén városa?|Athéné istennőről|Zeuszról|Apollónról|0
Melyik városban rendezték az ókori olimpiákat?|Athén|Olümpia|Spárta|1
Ki volt a híres egyiptomi királynő, Caesar szövetségese?|Nofretete|Kleopátra|Hatsepszut|1
Melyik hadvezér kelt át elefántokkal az Alpokon?|Hannibál|Scipio|Nagy Sándor|0
Melyik vulkán pusztította el Pompejit Kr. u. 79-ben?|Etna|Vezúv|Stromboli|1
Ki volt a perzsa király a thermopülai csatában?|Dareiosz|Xerxész|Kürosz|1
Melyik uralkodóhoz kötik Babilon függőkertjeit?|Hammurapi|II. Nabú-kudurri-uszur|Sargon|1
Ki fedezte fel Tróját?|Howard Carter|Heinrich Schliemann|Flinders Petrie|1
Melyik kő segített megfejteni a hieroglifákat?|A rosette-i kő|A moábi kő|A behisztuni felirat|0
Melyik egyiptomi fáraó uralkodott a leghosszabb ideig?|II. Ramszesz|Tutanhamon|Ehnaton|0'),
  (8, 'Lovagok és várak kora', 'Mennyit tudsz a középkorról?', 'tortenelem', 'Ki vezette a frankokat a 800-as koronázásakor?|Nagy Károly|Barbarossa Frigyes|Klodvig|0
Melyik stílusban épültek a csúcsíves katedrálisok?|Román|Gótikus|Barokk|1
Ki győzött a hastingsi csatában, és lett Anglia normann királya 1066-ban?|Hódító Vilmos|Dán Kanut|Harold|0
Ki volt az "orléans-i szűz"?|Jeanne d''Arc|Sziénai Katalin|Genovéva|0
Ki alapította a mongol birodalmat?|Batu kán|Dzsingisz kán|Timur Lenk|1
Melyik pápa hirdette meg az első keresztes hadjáratot?|II. Orbán|VII. Gergely|III. Ince|0
Ki volt Barbarossa (Rőtszakállú) Frigyes?|Német-római császár|Francia király|Angol király|0
Ki alapította a prédikátorok (dominikánus) szerzetesrendjét a 13. században?|Szent Domonkos|Assisi Szent Ferenc|Szent Benedek|0
Melyik angol dinasztiák vívták a rózsák háborúját?|York és Lancaster|Tudor és Stuart|Plantagenet és Windsor|0
Melyik ország alkotmányos alapdokumentuma a Magna Carta?|Anglia|Franciaország|Németország|0'),
  (9, 'A 20. század nagy pillanatai', 'Háborúk, fordulatok, emberek.', 'tortenelem', 'Melyik ország vezetője volt Sztálin?|Szovjetunió|Németország|Kína|0
Kit gyilkoltak meg Szarajevóban 1914-ben?|Ferenc Ferdinándot|Ferenc Józsefet|II. Vilmost|0
Melyik szervezet alakult 1945-ben a béke védelmére?|A NATO|Az ENSZ|Az EU|1
Ki volt az első ember a világűrben?|Jurij Gagarin|Neil Armstrong|German Tyitov|0
Melyik nap volt a "D-nap"?|1944. június 6.|1945. május 8.|1943. július 10.|0
Melyik rendszer volt az apartheid?|Faji elkülönítés Dél-Afrikában|Kínai kulturális forradalom|Szovjet tervgazdaság|0
Melyik évben mondott le Nixon?|1972|1974|1976|1
Melyik ország vált ketté 1993-ban békésen?|Csehszlovákia|Jugoszlávia|Szovjetunió|0
Ki volt Kína kommunista vezetője 1949-től?|Mao Ce-tung|Teng Hsziao-ping|Csou En-laj|0
Melyik szerződés tiltotta be a vegyi fegyvereket 1925-ben?|Genfi jegyzőkönyv|Hágai egyezmény|Versailles-i béke|0'),
  (10, 'Mennyire ismered a tested?', 'Szervek, csontok, érdekességek.', 'tudomany', 'Melyik szerv szűri a vért?|Máj|Vese|Tüdő|1
Melyik a legnagyobb emberi szerv?|Máj|Bőr|Tüdő|1
Melyik a leghosszabb csont a testben?|Combcsont|Sípcsont|Felkarcsont|0
Hány pár bordája van az embernek?|10|12|14|1
Melyik testrészben van a legtöbb csont?|Kéz|Lábfej|Koponya|0
Melyik a leghosszabb ideg az emberi testben?|Ülőideg|Látóideg|Bolygóideg|0
Melyik mirigy a "karmester mirigy"?|Agyalapi mirigy|Pajzsmirigy|Mellékvese|0
Mi a diasztolé?|A szív elernyedése|A szív összehúzódása|A pulzus|0
Melyik szerv tárolja és bontja le a glikogént?|Máj|Lép|Vese|0
Melyik hormon szabályozza a vércukorszintet lefelé?|Inzulin|Glukagon|Adrenalin|0'),
  (11, 'Irány a világűr!', 'Bolygók, csillagok és galaxisok.', 'tudomany', 'Mi a Föld egyetlen természetes égi kísérője?|A Hold|A Nap|A Mars|0
Melyik galaxisban élünk?|Androméda|Tejútrendszer|Triangulum|1
Melyik bolygó forog "az oldalán"?|Uránusz|Neptunusz|Mars|0
Mi a Nap fő energiaforrása?|Magfúzió|Égés|Maghasadás|0
Mi a Nagy Vörös Folt?|Vihar a Jupiteren|Kráter a Marson|Folt a Napon|0
Melyik csillagkép tartalmazza a Sarkcsillagot?|Kis Medve|Nagy Medve|Orion|0
Mi a Hubble-törvény témája?|A világegyetem tágulása|A csillagok fúziója|A holdfázisok|0
Mi a sötét anyag?|Nem sugárzó, de gravitáló anyag|Fekete lyuk|Antianyag|0
Mi a Hertzsprung-Russell diagram témája?|Csillagok fényessége és hőmérséklete|Bolygópályák|Holdfázisok|0
Mi a fúzió során felszabaduló energia forrása?|Tömegdefektus|Súrlódás|Kémiai kötés|0'),
  (12, 'Fizika, de szórakoztatóan', 'Erők, energia és mozgás.', 'tudomany', 'Melyik erő húz mindent a Föld felé?|Mágnesesség|Gravitáció|Súrlódás|1
Milyen gyorsan gyorsul egy szabadon eső test (g)?|kb. 9,8 m/s²|kb. 1 m/s²|kb. 100 m/s²|0
Ki alkotta a relativitáselméletet?|Isaac Newton|Albert Einstein|Niels Bohr|1
Milyen energia a magasban lévő test energiája?|Helyzeti|Mozgási|Kémiai|0
Mi az elektromos feszültség mértékegysége?|Volt|Amper|Watt|0
Melyik bolygó gravitációja a legnagyobb a Naprendszerben?|Jupiter|Föld|Mars|0
Melyik erő tartja a bolygókat pályán?|Gravitáció|Mágnesesség|Súrlódás|0
Melyik elmélet írja le a fekete lyukakat?|Általános relativitáselmélet|Kvantummechanika|Newton-mechanika|0
Melyik részecske közvetíti az elektromágneses kölcsönhatást?|Foton|Gluon|Graviton|0
Melyik kísérlet bizonyította a fény hullámtermészetét?|Kétréses kísérlet|Fotoelektromos hatás|Millikan-kísérlet|0'),
  (13, 'Focikvíz szurkolóknak', 'Klubok, legendák, tornák.', 'sport', 'Meddig tart egy focimeccs (két félidő)?|60 perc|90 perc|120 perc|1
Melyik argentin sztár nyerte a 2022-es vb-t?|Lionel Messi|Diego Maradona|Ángel Di María|0
Melyik ország nyerte a legtöbb vb-t?|Németország|Brazília|Olaszország|1
Melyik magyar csapat a "Fradi"?|Ferencváros|Újpest|Honvéd|0
Melyik évben nyert Németország legutóbb vb-t?|2014|2010|2006|0
Ki a német válogatott legtöbbször gólt szerző játékosa?|Miroslav Klose|Gerd Müller|Lothar Matthäus|0
Melyik évben rendezték az első labdarúgó vb-t?|1930|1950|1928|0
Melyik döntőben kapott ki Magyarország 1954-ben?|NSZK ellen|Uruguay ellen|Brazília ellen|0
Ki tartja a vb-gólrekordot egy tornán régóta?|Just Fontaine|Pelé|Gerd Müller|0
Melyik afrikai válogatott jutott elsőként vb-elődöntőbe?|Marokkó|Ghána|Kamerun|0'),
  (14, 'Olimpiai kvíz', 'Öt karika, tíz kérdés.', 'sport', 'Mit gyújtanak meg ünnepélyesen az olimpia megnyitóján?|Az olimpiai lángot|Egy máglyát|Tűzijátékot|0
Melyik ország nyerte a legtöbb olimpiai érmet összesen?|USA|Kína|Oroszország|0
Hány méteres a leghosszabb olimpiai medence?|50 m|25 m|100 m|0
Melyik olimpián vezették be a maratont?|1896 Athén|1900 Párizs|1924 Párizs|0
Melyik sport a "királynő" az olimpián?|Atlétika|Úszás|Torna|0
Melyik olimpiát rendezték Sydney-ben?|2000|1996|2004|0
Melyik magyar kajakos nyert olimpiai aranyat Athénban 2004-ben?|Kammerer Zoltán|Cseh László|Gyurta Dániel|0
Melyik olimpiát rendezték először a déli féltekén (1956)?|Melbourne|Sydney|Buenos Aires|0
Melyik olimpián nyert Jesse Owens 4 aranyat (1936)?|Berlin|Los Angeles|Amszterdam|0
Melyik évben rendezik a következő nyári olimpiát Los Angelesben?|2028|2026|2032|0'),
  (15, 'Magyar sportsikerek', 'Bajnokok, akikre büszkék vagyunk.', 'sport', 'Milyen sportban jeleskedik Hosszú Katinka?|Úszás|Torna|Vívás|0
Melyik magyar úszó beceneve "Iron Lady"?|Hosszú Katinka|Egerszegi Krisztina|Risztov Éva|0
Milyen sportban lett olimpiai bajnok Berki Krisztián?|Torna|Úszás|Vívás|0
Milyen sportban versenyzett Cseh László?|Úszás|Vívás|Torna|0
Melyik sportágban volt világklasszis Görbicz Anita?|Kézilabda|Úszás|Torna|0
Melyik sportágban volt olimpiai bajnok Németh Imre?|Kalapácsvetés|Úszás|Vívás|0
Melyik magyar kardvívó nyert Tokióban 2020-ban?|Szilágyi Áron|Gémesi Csanád|Decsi Tamás|0
Melyik magyar vízilabda-kapitány vezette aranyra a csapatot 2000, 2004, 2008?|Kemény Dénes|Benedek Tibor|Märcz Tamás|0
Melyik sportágban sikeres a magyar Kopasz Bálint?|Kajak-kenu|Úszás|Vívás|0
Melyik magyar úszó nyert Párizsban 2024 200 m háton?|Kós Hubert|Milák Kristóf|Verrasztó Dávid|0'),
  (16, 'Filmklasszikusok', 'Alkotások, amelyeket mindenki ismer. Vagy mégsem?', 'film', 'Melyik filmben mondják: "May the Force be with you"?|Star Wars|Star Trek|Alien|0
Ki rendezte a Star Wars eredeti trilógiáját?|George Lucas|Steven Spielberg|Stanley Kubrick|0
Ki rendezte a Psycho című klasszikust?|Alfred Hitchcock|Stanley Kubrick|John Ford|0
Melyik évben készült az Elfújta a szél?|1939|1949|1929|0
Melyik film híres zuhany-jelenetéről?|Psycho|Cápa|Alien|0
Melyik Kurosawa-filmből készült A hét mesterlövész remake?|A hét szamuráj|Rashomon|Ran|0
Ki rendezte a Casablanca című klasszikust?|Michael Curtiz|John Ford|Howard Hawks|0
Melyik regény ihlette az Apokalipszis mostot?|A sötétség mélyén|1984|Ulysses|0
Melyik film nyerte az első legjobb film Oscart?|Szárnyak|Ben-Hur|Casablanca|0
Melyik évben mutatták be az Aranypolgárt?|1941|1951|1935|0'),
  (17, 'Rajzfilmrajongók előnyben', 'Animációs filmek gyerekeknek és felnőtteknek.', 'film', 'Melyik cég készítette a Jégvarázst?|Disney|Pixar|DreamWorks|0
Melyik cég készítette a Shreket?|DreamWorks|Pixar|Disney|0
Melyik Pixar-film egy szemetet gyűjtő robotról szól?|WALL-E|Verdák|RON|0
Melyik Disney-film játszódik a mexikói halottak napján?|Coco|Vaiana|Encanto|0
Melyik Pixar-film szörnyekről szól, akik gyerekeket ijesztgetnek?|Szörny Rt.|Toy Story|Verdák|0
Melyik Disney-film az első egész estés rajzfilm?|Hófehérke|Pinokkió|Bambi|0
Melyik Disney-film Oscar-díjas dala a "Let It Go"?|Jégvarázs|Aranyhaj|Vaiana|0
Melyik animációs technika a "stop-motion" (Coraline)?|Bábanimáció|Számítógépes 3D|Kézi rajz|0
Melyik Disney-film Encanto helyszíne?|Kolumbia|Mexikó|Peru|0
Melyik animációs film nyert 2024-ben Oscart?|A fiú és a szürke gém|Elemental|Nimona|0'),
  (18, 'Sorozatfüggők kvíze', 'Kultikus sorozatok és hőseik.', 'film', 'Hány főszereplője van a Jóbarátoknak?|4|6|8|1
Ki írta a Trónok harca könyveket?|George R. R. Martin|J. R. R. Tolkien|Andrzej Sapkowski|0
Melyik brit sorozat a királyi családról szól?|A korona|Downton Abbey|Bridgerton|0
Melyik sorozat főhőse Michael Scott?|The Office|Parks and Rec|Brooklyn 99|0
Melyik német Netflix-sorozat az időutazásról?|Dark|1899|Babylon Berlin|0
Melyik sorozat a Trónok harca előzménye?|House of the Dragon|The Rings of Power|Vikings|0
Melyik történelmi sorozat főhőse Ragnar Lothbrok, a legendás skandináv harcos?|Vikingek|The Last Kingdom|Barbarok|0
Melyik sorozat FBI-profilozókról szól a 70-es években?|Mindhunter|Criminal Minds|The Fall|0
Melyik sorozat a Peaky Blinders helyszíne?|Birmingham, Anglia|London|Manchester|0
Melyik sorozat főhőse Joel és Ellie?|The Last of Us|The Walking Dead|Sweet Home|0'),
  (19, 'Magyar zene: felismered?', 'Előadók és dalok itthonról.', 'zene', 'Melyik magyar rockegyüttes a hazai progresszív rock úttörője, amelynek nevét egy görög betű adja?|Omega|Illés|Metró|0
Ki Zorán régi zenésztársa, számos dalának szerzője?|Presser Gábor|Demjén Ferenc|Bródy János|0
Melyik magyar énekes a "Charlie"?|Horváth Károly|Presser Gábor|Zorán|0
Melyik magyar zeneszerző az operett műfaj magyar mestere?|Kálmán Imre|Bartók Béla|Kodály Zoltán|0
Milyen műfaj előadója Zséda (Zsédenyi Adrienn)?|Popénekesnő|Operaénekesnő|Népdalénekes|0
Melyik magyar popénekes beceneve volt "a Király"?|Zámbó Jimmy|Charlie|Demjén Ferenc|0
Ki írta a Szózat versét?|Vörösmarty Mihály|Kölcsey Ferenc|Arany János|0
Melyik magyar zeneszerző a világhírű "Kékszakállú herceg vára" alkotója?|Bartók Béla|Kodály Zoltán|Liszt Ferenc|0
Melyik műfajban ismert a magyar Halott Pénz együttes?|Hiphop|Opera|Népzene|0
Melyik magyar zeneszerző műveit játsszák a Zeneakadémián, névadó?|Liszt Ferenc|Bartók Béla|Kodály Zoltán|0'),
  (20, 'Rock-kvíz hangosan', 'Zenekarok, lemezek, legendák.', 'zene', 'Melyik együttes a "Smoke on the Water" előadója?|Deep Purple|Led Zeppelin|AC/DC|0
Melyik együttes a "Highway to Hell" előadója?|AC/DC|Metallica|Guns N'' Roses|0
Melyik gitáros a Queen tagja?|Brian May|Slash|Jimmy Page|0
Melyik együttes a "Comfortably Numb" előadója?|Pink Floyd|Genesis|Yes|0
Melyik együttes a "Hotel California" előadója?|Eagles|Lynyrd Skynyrd|Doobie Brothers|0
Melyik együttes a "Chop Suey!" előadója?|System of a Down|Slipknot|Disturbed|0
Ki volt a Genesis énekese, majd sikeres szólóénekes?|Phil Collins|Freddie Mercury|Mick Jagger|0
Melyik grunge-együttes énekese volt Chris Cornell?|Soundgarden|Nirvana|Pearl Jam|0
Melyik együttes konceptalbuma a "The Wall"?|Pink Floyd|Genesis|The Who|0
Melyik évben halt meg Kurt Cobain?|1994|1997|1991|0'),
  (21, 'Magyar irodalom érettségi nélkül', 'Költők, írók, művek.', 'irodalom', 'Melyik magyar költő tűnt el a segesvári csatában?|Petőfi Sándor|Arany János|Ady Endre|0
Ki írta a Szózatot?|Vörösmarty Mihály|Kölcsey Ferenc|Petőfi Sándor|0
Ki írta az Édes Anna című regényt?|Kosztolányi Dezső|Móricz Zsigmond|Babits Mihály|0
Ki írta Az ember tragédiáját?|Madách Imre|Katona József|Vörösmarty Mihály|0
Ki írta az Iskola a határon című regényt?|Ottlik Géza|Márai Sándor|Németh László|0
Ki írta A Noszty fiú esete Tóth Marival?|Mikszáth Kálmán|Móricz Zsigmond|Jókai Mór|0
Ki írta a Szigeti veszedelem eposzt?|Zrínyi Miklós|Gyöngyösi István|Balassi Bálint|0
Melyik évben kapott Kertész Imre Nobel-díjat?|2002|1996|2010|0
Ki írta a Sátántangó regényt?|Krasznahorkai László|Nádas Péter|Esterházy Péter|0
Melyik a legrégibb fennmaradt magyar nyelvű vers?|Ómagyar Mária-siralom|A walesi bárdok|A Szózat|0'),
  (22, 'Gyerekkorunk könyvei', 'Mesék és ifjúsági regények.', 'irodalom', 'Ki írta a Harry Potter könyveket?|J. K. Rowling|J. R. R. Tolkien|C. S. Lewis|0
Ki írta a Narnia krónikáit?|C. S. Lewis|J. R. R. Tolkien|J. K. Rowling|0
Ki a főhőse Az éhezők viadalának?|Katniss Everdeen|Tris|Bella|0
Ki írta a Kincskereső kisködmön című művet?|Móra Ferenc|Fekete István|Gárdonyi Géza|0
Ki írta az Alice Csodaországban című művet?|Lewis Carroll|J. M. Barrie|A. A. Milne|0
Ki írta a Micimackó (Winnie the Pooh) történeteit?|A. A. Milne|Kenneth Grahame|Lewis Carroll|0
Melyik kapitány a Nautilus tengeralattjáró parancsnoka?|Nemo kapitány|Ahab|Hook|0
Melyik mitológián alapul a Percy Jackson?|Görög|Egyiptomi|Skandináv|0
Ki alkotta a Múmin-völgy szereplőit?|Tove Jansson|Astrid Lindgren|Hans Christian Andersen|0
Ki írta A rút kiskacsa és A rendíthetetlen ólomkatona meséket?|Hans Christian Andersen|Grimm testvérek|Charles Perrault|0'),
  (23, 'Nagymama konyhája', 'Magyar ételek és hozzávalók.', 'gasztro', 'Melyik magyar étel a töltött káposzta?|Húsos-rizses káposzta|Egy leves|Egy sütemény|0
Milyen étel a túrós csusza?|Túrós-tepertős tészta|Édes sütemény|Leves|0
Melyik magyar étel a "lecsó" fő hozzávalója?|Paprika és paradicsom|Krumpli|Rizs|0
Melyik magyar étel a "paprikás csirke" kísérője gyakran?|Nokedli|Rizs|Sült krumpli|0
Melyik magyar sütemény a "Rákóczi túrós"?|Túrós-baracklekváros sütemény|Csokis torta|Fánk|0
Milyen péksüteményből készül a mákos guba?|Kifli|Kenyér|Zsemle|0
Melyik magyar étel a "slambuc"/"öhön" pásztorétel?|Bográcsos tésztás étel|Sütemény|Saláta|0
Melyik magyar sütemény az "isler"?|Csokiba mártott linzer|Krémes|Fánk|0
Hány puttonyos lehet legfeljebb hagyományosan a tokaji aszú?|6|3|9|0
Melyik francia desszertre hasonlít leginkább a magyar krémes?|Mille-feuille|Macaron|Éclair|0'),
  (24, 'Ízek a világ körül', 'Melyik étel honnan származik?', 'gasztro', 'Melyik országhoz köthető leginkább a croissant?|Franciaország|Olaszország|Görögország|0
Melyik ország levese a "ramen"?|Japán|Kína|Vietnám|0
Melyik ország étele a "bratwurst"?|Németország|Ausztria|Svájc|0
Melyik ország étele a "risotto"?|Olaszország|Spanyolország|Franciaország|0
Melyik kelet-európai leves készül céklából?|Borscs|Gulyás|Minestrone|0
Melyik dél-amerikai ország jellegzetes étele az empanada?|Argentína|Japán|Norvégia|0
Melyik ország étele a "bibimbap"?|Korea|Japán|Kína|0
Melyik ország étele a "gado-gado" salátája?|Indonézia|Thaiföld|Malajzia|0
Melyik ország étele a "bouillabaisse" halleves?|Franciaország|Olaszország|Spanyolország|0
Melyik ország étele a "mole" csokoládés-csípős szósz?|Mexikó|Spanyolország|Peru|0'),
  (25, 'Édesszájúak kvíze', 'Sütik, csokik, desszertek.', 'gasztro', 'Melyik osztrák torta csokoládés, barackos?|Sachertorta|Dobostorta|Eszterházy|0
Melyik leveles tésztájú, vaníliás töltelékű, porcukros tetejű klasszikus sütemény?|Krémes|Macaron|Éclair|0
Melyik olasz sütemény ropogós, ricottával töltött?|Cannoli|Panettone|Biscotti|0
Melyik desszert spanyol, fahéjas rúd?|Churros|Flan|Turrón|0
Melyik magyar sütemény diós-lekváros-csokis rétegelt?|Zserbó|Bejgli|Rétes|0
Melyik török édesség zselés kocka?|Lokum|Baklava|Künefe|0
Melyik francia sütemény kagyló alakú, vajas?|Madeleine|Macaron|Financier|0
Melyik desszert mexikói, három tejes piskóta?|Tres leches|Flan|Churros|0
Melyik japán édesség rizslisztes, tölthető?|Mochi|Dango|Taiyaki|0
Melyik híres budapesti cukrászdináról nevezték el a diós-baracklekváros, csokoládémázas szeletet?|Gerbeaud|Auguszt|Ruszwurm|0'),
  (26, 'Emlősök A-tól Z-ig', 'A denevértől a bálnáig.', 'termeszet', 'Melyik állat a "sivatag hajója"?|Teve|Ló|Szamár|0
Melyik a Föld legnagyobb élő állata?|Kék bálna|Afrikai elefánt|Zsiráf|0
Melyik állat a legnagyobb macskaféle?|Tigris|Oroszlán|Jaguár|0
Melyik a leglassabban mozgó emlős?|Lajhár|Gepárd|Nyúl|0
Melyik emlős tájékozódik ultrahangos visszhang alapján?|Denevér|Ló|Medve|0
Melyik ausztrál állat erszényes?|Kenguru|Delfin|Denevér|0
Melyik állat "sörénye" a hím dísze?|Oroszlán|Tigris|Leopárd|0
Melyik állat a leghosszabb agyarú?|Narvál|Rozmár|Víziló|0
Hány gyomorrésze van egy kérődzőnek (pl. tehén)?|4|2|6|0
Milyen az emlősök testhőmérséklet-szabályozása?|Állandó testhőmérsékletűek|Változó testhőmérsékletűek|Nincs testhőmérsékletük|0'),
  (27, 'A mélység lakói', 'Élet a tengerekben.', 'termeszet', 'Melyik a legnagyobb hal?|Cetcápa|Fehér cápa|Tonhal|0
Melyik a leggyorsabb hal?|Vitorláshal|Cápa|Tonhal|0
Melyik cápa a legnagyobb ragadozó cápa?|Fehér cápa|Kalapácsfejű|Tigriscápa|0
Melyik a legnagyobb puhatestű?|Kolosszális tintahal|Polip|Kagyló|0
Melyik tengeri állat a "Nemo" a rajzfilmben?|Bohóchal|Kardhal|Aranyhal|0
Melyik állat képes felfújni magát tüskésen?|Gömbhal|Cápa|Rája|0
Melyik állatcsoportban gyakori az ivarváltás az egyedfejlődés során?|Korallzátonyi halak|Cetfélék|Tengeri teknősök|0
Melyik tengeri lény biolumineszcenciát csalira használ?|Mélytengeri horgászhal|Lazac|Ponty|0
Melyik hideg tengeráramlat teszi halbővé Dél-Amerika nyugati partját?|Humboldt-áramlat|Golf-áramlat|Kuroshio|0
Melyik tengeri emlős csoportja a szirének?|Lamantin és dugong|Fóka|Delfin|0'),
  (28, 'Autós kvíz', 'Márkák, modellek, érdekességek.', 'technika', 'Hány kereke van egy motorkerékpárnak?|2|3|4|0
Melyik autómárka logója négy karika?|Audi|BMW|Opel|0
Melyik autómárka japán?|Toyota|Fiat|Renault|0
Melyik motorrész gyújtja be az üzemanyagot benzinesnél?|Gyújtógyertya|Injektor csak|Turbó|0
Melyik autórész tárolja az elektromos energiát elektromosnál?|Akkumulátor|Tank|Radiátor|0
Melyik rész hűti a motort?|Radiátor|Kipufogó|Generátor|0
Melyik F1-versenyző rekordbajnok?|Lewis Hamilton és Michael Schumacher|Csak Ayrton Senna|Csak Alain Prost|0
Melyik motorelrendezésben fekszenek vízszintesen, egymással szemben a dugattyúk (Porsche, Subaru)?|Boxer|V-motor|Soros|0
Melyik aerodinamikai elem növeli a leszorítóerőt?|Hátsó szárny|Kipufogó|Ablaktörlő|0
Melyik autonómiaszint a teljes önvezetés?|5. szint|2. szint|0. szint|0'),
  (29, 'Számítógépes alapismeretek', 'Hardver, szoftver, internet.', 'technika', 'Mit jelent a "WWW"?|World Wide Web|Wide World Web|Web World Wide|0
Melyik a bináris számrendszer alapja?|2|8|10|0
Mit tárol a RAM?|Ideiglenes futó adatokat|Végleges fájlokat|A tápellátást|0
Mit jelent a "URL"?|Uniform Resource Locator|Universal Resource Link|User Read Line|0
Melyik protokoll az e-mail küldésé?|SMTP|HTTP|FTP|0
Melyik cég készíti a ChatGPT-t?|OpenAI|Google|Meta|0
Mit jelent a "cloud computing"?|Felhőalapú számítástechnika|Időjárás-előrejelzés|Vezeték nélküli töltés|0
Melyik nyelvet használják gyakran rendszerprogramozáshoz?|C|HTML|SQL|0
Melyik adatszerkezet "LIFO" (utoljára be, először ki)?|Verem|Sor|Lista|0
Melyik réteg a hálózati modell (OSI) alja?|Fizikai réteg|Alkalmazási réteg|Szállítási réteg|0'),
  (30, 'Videojáték-kvíz', 'Konzolok, hősök, klasszikusok.', 'gaming', 'Melyik a legtöbbet eladott videójáték?|Minecraft|Tetris|GTA V|0
Melyik országból ered a Tetris?|Szovjetunió|Japán|USA|0
Melyik cég készítette a Half-Life-ot?|Valve|id Software|Blizzard|0
Melyik Nintendo-kalandsorozat főhőse Link, aki Zelda hercegnőt és Hyrule földjét menti?|The Legend of Zelda|Final Fantasy|Metroid|0
Melyik lengyel stúdió készítette a Witchert?|CD Projekt Red|Ubisoft|Bethesda|0
Melyik játékműfajba tartozik a League of Legends?|MOBA|FPS|Autóverseny|0
Melyik farmszimulátor indie-siker?|Stardew Valley|Terraria|Hades|0
Ki írta az Elden Ring világának hátterét?|George R. R. Martin|J. R. R. Tolkien|Andrzej Sapkowski|0
Melyik Nvidia-technológia növeli a felbontást AI-alapú felskálázással?|DLSS|8-bit|MIDI|0
Melyik játékdizájn-fogalom a "gameplay loop"?|Az ismétlődő alaptevékenység|A grafika|A zene|0')
) v(n, title, description, category, lines)
on conflict (id) do nothing;
