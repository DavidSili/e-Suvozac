# e-Suvozač

Flutter prototip za Android. Isprobaj ga dok si parkiran. Aplikacija nije proverena za upotrebu u saobraćaju.

## Pokretanje na Windowsu

U ovom radnom prostoru Flutter je u .tools/flutter. Taj direktorijum se ne šalje u Git. Na drugom računaru instaliraj Flutter stable (ovde je korišćen 3.50.4) i preskoči prvi red ako već imaš flutter na PATH-u.

Instaliraj Android Studio sa Android SDK-om, Platform Tools i Command-line Tools. Pokreni emulator ili poveži telefon sa uključenim USB debugging opcijom. Pregledaj licence koje traži Android SDK.

```powershell
$env:Path = "$PWD\.tools\flutter\bin;$env:Path"
flutter doctor --android-licenses
flutter doctor -v
flutter pub get
dart analyze lib test
flutter test
flutter devices
flutter run -d ID_UREĐAJA
```

Zameni ID_UREĐAJA vrednošću iz flutter devices. U VS Code možeš izabrati .tools/flutter komandom Flutter: Change SDK.

## Prva proba

1. Mapa počinje u Beogradu. Dodirni dugme za lokaciju i dozvoli preciznu lokaciju tokom korišćenja aplikacije.
2. Dugim pritiskom na mapu unesi ograničenje, zonu škole, rupu ili drugi znak. Ponovo otvori aplikaciju i proveri spisak Oznake.
3. U emulatoru simuliraj vožnju prema oznaci. U krugu od 150 m udaljenost se prikazuje dok prilaziš oznaci i nestaje nakon prolaska. Udaljenost je pravolinijska pa se može pojaviti i oznaka iz paralelne ulice. Aktivna ograničenja prate se nezavisno. Dodir na znak u zaglavlju otvara detalje o proceni za Srbiju.
4. Dodirni rupu na mapi ili u spisku. Posle sedam dana spisak je izdvaja za proveru. „Još postoji” ponovo pokreće rok. „Da, ukloni” briše oznaku.

Oznake se čuvaju lokalno u SharedPreferences. Nema naloga ni servera za oznake. Mapa preko interneta traži pločice za prikazano područje od OpenStreetMap servera. [Autori i licenca](https://www.openstreetmap.org/copyright) · [Uslovi korišćenja servera](https://operations.osmfoundation.org/policies/tiles/).

## Kako da učiš kroz projekat

- lib/road_mark.dart prikazuje enum, klase, JSON i sortiranje. Probaj da promeniš radijus i prilagodiš test u test/widget_test.dart.
- lib/mark_form.dart prikazuje StatefulWidget, proveru unosa i vraćanje rezultata kroz Navigator.
- lib/main.dart povezuje GPS tok, setState, mapu i lokalno čuvanje. Brzina je procena iz GPS-a. Uzorke starije od 10 sekundi ili sa prijavljenom greškom preko 50 m odbacujemo.

## Zone škole u Srbiji

Dugim pritiskom odredi mesto znaka. Izaberi „Zona škole” i „Početak” ili „Kraj”. Samo za početak izaberi položaj u naselju ili van njega. Naziv i uparivanje nisu potrebni.

Drugi dodir određuje samo smer. Za početak dodirni ulicu ispred vozila nakon ulaska, a za kraj mesto odakle vozilo prilazi znaku. Strelica pokazuje smer vožnje. Svaki znak se čuva zasebno. Stare deonice i tačkaste oznake zadržavaju prethodno ponašanje.

Prema [članu 163 ZOBS](https://www.paragraf.rs/propisi/zakon_o_bezbednosti_saobracaja_na_putevima.html) prikazujemo 30 km/h u naselju ili 50 km/h van naselja svakog dana od 07:00 do 21:00 po vremenu u Srbiji. Dodatni oprez kreće u 06:55. Za detektovan ulazak pre 21:00 traje do izlaska ili do 21:05, šta nastupi prvo. Znak na putu može propisati drugačije vreme. Aplikacija još ne prepoznaje takve izuzetke.

Za ručne zone i deonice označene kao `zone:maxspeed=RS:school` prednost ima zakonska satnica, uključujući vikende, praznike i raspuste. Indeks koristi podatke o brzini po smeru za procenu položaja u naselju ili van njega. Ako osnovna brzina nedostaje, u školskom terminu prikazuje se oprezna procena od 30 km/h, a izvan termina brzina ostaje nepoznata. Niža stalna ograničenja ostaju na snazi u prikazu. Bez oznake škole vremenski uslovljena brzina sama ne potvrđuje školsku zonu.

GPS procenjuje prolazak pored sačuvanog znaka u smeru strelice. Početak uključuje stanje zone, a bilo koji kraj u smeru vožnje ga isključuje. Skretanje i prekid GPS-a ne brišu stanje. Ponovno pokretanje procesa aplikacije resetuje stanje. Kamera još nije povezana.

Ako aplikacija propusti izlaz, procena zone prestaje kada GPS pokaže udaljenost od najmanje 2 km vazdušnom linijom od prvog ulaznog znaka. U meniju Podešavanja → Zona škole možeš promeniti prag. Aplikacija čuva izbor na uređaju i proverava ga sa sledećim GPS očitavanjem čija je prijavljena greška do 20 m. Prag ne potvrđuje stvarni kraj zone.

## Procena ograničenja u Srbiji

Za putnički automobil bez dodatnih ograničenja, opšte brzine su 50 km/h u naselju i 80 km/h na ostalim putevima van naselja, odnosno 100 na motoputu i 130 na auto-putu van naselja. Vidi [članove 43–45 ZOBS-a](https://www.paragraf.rs/propisi/zakon_o_bezbednosti_saobracaja_na_putevima.html). Prati saobraćajne znakove. Oznaka „Procena” ne potvrđuje pravo na vožnju prikazanom brzinom.

GPS se poredi sa obližnjim segmentima iz lokalnog indeksa. Za ovo poređenje telefon ne šalje koordinate serveru. Podloga mape se i dalje učitava preko interneta.

- „OSM · deonica” označava broj upisan u podatke o putu. Ako se ograničenja razlikuju po smeru, potrebna je pouzdana procena smera.
- Dodir na znak sa satom prikazuje detalje režima. Za deonice bez prepoznate školske zone indeks podržava svakodnevna smanjenja od 07:00 do 21:00 sa 40 ili 50 na 30 i sa 60 ili 80 na 50 km/h. Za smanjenje sa 50 na 30 podržani su i svakodnevni termin od 07:00 do 15:00 i termini od ponedeljka do petka od 06:00 ili 07:00 do 21:00.
- Satnica se računa po vremenu u Srbiji. Aplikacija prikazuje nižu brzinu pet minuta ranije i do pet minuta nakon završetka ako je raniji ulazak neprekidno praćen. To je dodatni oprez aplikacije. Izuzeci za praznike i školske raspuste, sneg i mokar put ostaju nepoznati.
- Kada broj nedostaje, koriste se podaci o režimu puta. Kategorija OSM `trunk` sama po sebi ne potvrđuje motoput.
- „Moguće naselje” i „Moguć otvoren put” su grube procene na osnovu vrste puta, stambenih površina i okolnih zgrada. Ovi podaci ne određuju pravne granice naselja. Naročito su nepouzdani blizu ulaza u naselje i u slabo mapiranim mestima.
- Ako se brzine na dva podjednako verovatna puta razlikuju, prijavljena greška GPS-a prelazi 20 m ili je u podacima označeno uslovno ograničenje koje aplikacija ne tumači, prikaz je „Nepoznato”. Školska zona se procenjuje odvojeno i zadržava se niža vrednost.
- Aplikacija ne obrađuje privremene radove i posebna pravila za probne dozvole i druge kategorije vozila.

### Ulazak u naselje i izlazak iz naselja

Aplikacija koristi usmerene oznake III-24 i III-24.1 iz OpenStreetMap-a. Table III-23 i III-23.1 sa nazivom mesta ne pokreću promenu. Vidi [Pravilnik o saobraćajnoj signalizaciji](https://www.paragraf.rs/propisi/pravilnik-o-saobracajnoj-signalizaciji.html).

GPS mora da zabeleži položaje sa obe strane znaka u odgovarajućem smeru, uz prijavljenu grešku do 10 m. Dodir na prikazano ograničenje otvara detalje o poslednjem prepoznatom prolasku. Ulaz koriguje samo grubu procenu puta na 50 km/h. Posebno upisana ograničenja i nepoznate vrednosti ostaju nepromenjeni. Izlaz vraća procenu prema deonici, bez automatskog izbora 80 km/h.

Uticaj znaka prestaje i pri prekidu GPS-a, slaboj preciznosti ili udaljavanju preko 300 m vazdušnom linijom. To je prag aplikacije, a stvarna granica naselja može biti mnogo dalje. Mapa nema sve znakove i bliske paralelne ulice mogu izazvati greške.

### Aktivni znakovi i raskrsnice

Dok si parkiran, dugim pritiskom unesi ograničenje brzine, kraj tog ograničenja (sa brojem na znaku), zabranu preticanja, njen kraj ili kraj svih zabrana. Drugim dodirom odredi smer vožnje. Starim ograničenjima bez smera dodaj smer preko detalja oznake. Kamera još ne čita znakove.

GPS uzorci pre i posle znaka u zadatom smeru aktiviraju ručnu oznaku. Prepoznata raskrsnica uklanja obično ručno ograničenje i zabranu preticanja. Zona škole ima nezavisno stanje. Novi znak posle raskrsnice može ponovo aktivirati ograničenje. Pri proceni se prikazuje niža brzina između aktivne ručne oznake, lokalnog indeksa i procene školske zone. Zbog toga posle prestanka ručne zabrane na ekranu može ostati isti broj. Dodir na broj prikazuje izvor.

Indeks traži zajednički čvor sa najmanje tri kraka na odabranim vrstama ulica i puteva. Aplikacija prati prilazak i odlazak drugim krakom. Servisni putevi, privatni prilazi, auto-putevi i priključne rampe izostavljeni su iz te procene. Složene raskrsnice, razdvojeni kolovozi, paralelne ulice i netačan GPS mogu dovesti do propuštenog ili pogrešno prepoznatog prolaska. Posle prekida praćenja ili nepouzdanih uzoraka procena običnih ručnih zabrana se resetuje. Nestanak ikonice ne potvrđuje da je preticanje dozvoljeno. Proveri signalizaciju na putu.

Brzina iznad prikazanog ograničenja je istaknuta žutom bojom. Posle dva uzastopna očitavanja iznad praga aktivira se kratak zvuk na kanalu za medije. U Podešavanjima možeš da isključiš zvuk. Provera se obavlja dok je aplikacija aktivna.

### Obnavljanje podataka

Indeks `assets/serbia.roads` je izvedena baza podataka © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright), dostupna pod [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Izvor je [Geofabrik Srbija](https://download.geofabrik.de/europe/serbia.html), izvod od 26.12.2026. Licenca izvornog koda ne menja licencu baze. Indeks se distribuira i u samom APK-u, u `assets/flutter_assets/assets/serbia.roads`.

Za osvežavanje preuzmi novi `serbia-latest.osm.pbf` sa Geofabrika u lokalni direktorijum `.tools`. U Python okruženju sa paketima iz zaglavlja skripte pokreni sledeće komande i ažuriraj datum izvoda.

```powershell
python tool/roads.py .tools/serbia-latest.osm.pbf assets/serbia.roads
python tool/junctions.py .tools/serbia-latest.osm.pbf assets/serbia.junctions
python tool/settlements.py .tools/serbia-latest.osm.pbf assets/serbia.settlements
flutter test
flutter build apk --debug
```

Isti izvor, datum i ODbL licenca važe za izvedene indekse raskrsnica i znakova naselja, `assets/serbia.junctions` i `assets/serbia.settlements`. Oba su u APK-u u direktorijumu `assets/flutter_assets/assets/`.

## Probno čitanje znakova na Androidu

### Kamera uživo na mapi

Dok si parkiran dodirni kameru u gornjem levom uglu mape. „Samo pregled” obrađuje kadrove bez upisa u zbirku. „Uključi i čuvaj” uključuje čuvanje samo za tu sesiju, nezavisno od prekidača za pojedinačne fotografije. Dozvoli pristup kameri. Mikrofon se ne koristi.

Oko skriva ili prikazuje poslednji obrađeni kadar. Žuti okviri označavaju kandidate, a upitnik nepročitan broj. FPS označava učestalost analize, najviše četiri kadra u sekundi. Prikazano vreme obuhvata konverziju, detekciju i čitanje broja. Rezultati ne menjaju upozorenja ni ograničenje na mapi. Crveno dugme zaustavlja kameru. Otvaranje podešavanja i odlazak u pozadinu takođe prekidaju sesiju.

U režimu čuvanja ponovljeni kandidat sličnog položaja pokreće upis celog kadra i svih njegovih isečaka uz svežu GPS poziciju ako je dostupna. Posle prekida dužeg od 1,6 sekundi isti znak može ponovo pokrenuti upis. Ovo je približna procena prolaska. Brzo pomeranje, različiti znakovi na istom mestu i zaklanjanje mogu izazvati duplikate ili propuštene znakove. Video se ne snima. Za pregled i izvoz otvori Podešavanja → Proba čitanja znakova → Zbirka i izvoz.

### Pojedinačne fotografije

Dok si parkiran, otvori Podešavanja → Proba čitanja znakova. Dugme „Isprobaj na primeru” šalje nacrtani znak 50 kroz istu obradu kao fotografiju. Možeš i da fotografišeš znak ili izabereš sliku iz galerije. Vreme u milisekundama obuhvata traženje krugova i čitanje brojeva posle učitavanja slike.

Aplikacija lokalno traži do pet najvećih crvenih prstenova na svetloj podlozi i koristi ML Kit za čitanje cifara od 10 do 130 u koracima od 10. Udaljeni, zaklonjeni i kosi znakovi mogu izostati. Moguća su pogrešna očitavanja. Rezultat ne menja mapu, upozorenja ni sačuvane oznake. Fotografija se ne šalje serveru aplikacije.

### Razvojna zbirka i pregled na računaru

1. U „Probi čitanja znakova” uključi „Čuvaj za učenje”. Izbor ostaje sačuvan. Ugrađeni primer se preskače. Čuvaju se i kadrovi bez rezultata za naknadno označavanje propuštenih znakova.
2. „Zbirka i izvoz” prikazuje kadrove, isečke i procene. Možeš obrisati pojedinačan kadar sa svim njegovim podacima. Limit je 2 GB. Kada nema mesta, nova slika se ne dodaje. Zbirka je u privatnoj Android fascikli bez automatske rezervne kopije i briše se deinstalacijom.
3. Dugmetom ZIP izvezi zbirku, prenesi je na računar i raspakuj u zasebnu privatnu fasciklu izvan javnog web direktorijuma. Arhiva nije šifrovana i može sadržati koordinate, lica i tablice. Brisanje na telefonu ne uklanja već izvezene kopije.
4. Otvori [tool/review.html](tool/review.html) lokalno u Chrome-u ili Edge-u. Izaberi raspakovanu fasciklu koja sadrži direktorijume `frame-…` i dozvoli upis. Izaberi kandidata iz liste, potvrdi, ispravi ili odbaci procenu. Za propušten znak prevuci okvir preko slike i unesi oznaku. Za znak i dopunsku tablu možeš uneti istu grupu.
5. Klikni „Sačuvaj pregled kadra” pre prelaska na sledeću sliku. Sačuvaj i proverene kadrove bez znakova. Panel piše zaseban `review.json` u fasciklu kadra. Sačuvaj tu fasciklu sa ispravkama, jer ih izvorni ZIP nema.

Svaki zapis verzije 1 ima `frame.png` (obrađeni kadar do 1600 px), `sample.json` i po jedan PNG za svakog kandidata telefona. Okvir je [x, y, širina, visina] u pikselima od gornjeg levog ugla. Predviđanje sadrži oznaku, atribute, sirovo očitavanje i pouzdanost ako je dostupna. Nepoznati kandidati imaju oznaku `UNKNOWN`. Ručno dodati okviri u pregledu imaju `id: null`. Izvorna procena ostaje neizmenjena.

Za kameru se beleži poslednja GPS pozicija vozila pre otvaranja kamere ako je mlađa od 10 sekundi. To nije tačan položaj znaka. Za galeriju se ne beleži lokacija. Vreme označava početak postupka izbora ili snimanja. Panel podržava proizvoljne kategorije, ali automatski čitač još traži samo crvene krugove sa brojem. Ispravke se ne koriste automatski za treniranje.

## Sledeći razvoj

Kada telefon nema pouzdan smer, aplikacija procenjuje smer iz dva uzastopna pomeranja sa razlikom do 25°. Potrebna je brzina od najmanje 1,5 m/s i prijavljena greška do 10 m. Svako pomeranje mora biti najmanje 8 m i najmanje 2 m duže od zbira grešaka oba položaja. Dok nema dovoljno podataka, izbor deonice se obavlja bez smera.

Kada je smer poznat i prijavljena greška do 10 m, aplikacija do pet sekundi pamti poslednju jednoznačnu deonicu. Ako GPS zatim odgovara i paralelnoj ulici, prednost može dobiti ista deonica ili njen direktan nastavak u smeru vožnje, uključujući skretanje. Taj izbor ne sme da poveća procenu brzine u odnosu na druge kandidate niti da potisne nepoznato ograničenje. Veza se procenjuje po zaokruženim koordinatama krajeva segmenata. Kratki međusegmenti, nadvožnjaci i složene raskrsnice mogu zbuniti procenu.

Na snimcima sa lokalnih puteva porediti modele za evropske znakove, uključujući YOLO. Meriti pogrešna očitavanja broja, propuštene znakove, kašnjenje i zagrevanje telefona. Pre povezivanja sa prikazom proveriti smer, dopunske table i ponovljene detekcije.
