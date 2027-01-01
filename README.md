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

Dok je aplikacija u prvom planu ekran ostaje uključen. Prelazak u pozadinu vraća uobičajeno vreme gašenja ekrana. Telefon možeš ručno da zaključaš.

Plavo dugme ispod kompasa označava praćenje vozila. Prevlačenje mape ili dodir na plavo dugme uključuje slobodan pregled. Dodir na belo dugme vraća mapu na trenutnu lokaciju i ponovo uključuje praćenje. Zumiranje prstima, točkićem, dvostrukim dodirom ili slajderom zadržava izabrani režim. Pregled ostaje aktivan i kad se vratiš u aplikaciju dok ista sesija radi.

1. Mapa počinje u Beogradu. Dodirni dugme za lokaciju i dozvoli preciznu lokaciju tokom korišćenja aplikacije.
2. Dugim pritiskom na mapu unesi ograničenje, zonu škole, rupu ili drugi znak. Ponovo otvori aplikaciju i proveri spisak Oznake.
3. U emulatoru simuliraj vožnju prema oznaci. U krugu od 150 m udaljenost se prikazuje dok prilaziš oznaci i nestaje nakon prolaska. Udaljenost je pravolinijska pa se može pojaviti i oznaka iz paralelne ulice. Aktivna ograničenja prate se nezavisno. Dodir na znak u zaglavlju otvara detalje o proceni za Srbiju.
4. Dodirni rupu na mapi ili u spisku. Posle sedam dana spisak je izdvaja za proveru. „Još postoji” ponovo pokreće rok. „Da, ukloni” briše oznaku.

Oznake se čuvaju lokalno u SharedPreferences. Nema naloga ni servera za oznake. Mapa preko interneta traži pločice za prikazano područje od OpenStreetMap servera. [Autori i licenca](https://www.openstreetmap.org/copyright) · [Uslovi korišćenja servera](https://operations.osmfoundation.org/policies/tiles/).

## Kako da učiš kroz projekat

- lib/road_mark.dart prikazuje enum, klase, JSON i sortiranje. Probaj da promeniš radijus i prilagodiš test u test/widget_test.dart.
- lib/mark_form.dart prikazuje StatefulWidget, proveru unosa i vraćanje rezultata kroz Navigator.
- lib/main.dart povezuje GPS tok, setState, mapu i lokalno čuvanje. Brzina je procena iz GPS-a. Uzorke starije od 10 sekundi ili sa prijavljenom greškom preko 50 m odbacujemo.
- Na Androidu tražimo ažuriranja na 500 ms. Učestalost zavisi od uređaja. Strelica prati smer vožnje. Između očitavanja mapa procenjuje položaj na 50 ms, do 2 s i najviše 35 m. Siva oznaka predstavlja zaustavljenu procenu. Upozorenja i podaci uz slike koriste samo primljene lokacije.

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

### Izbor detektora

Otvori Podešavanja → Proba čitanja znakova, pa izaberi detektor na vrhu ekrana. Izbor važi za galeriju, fotografisanje i sledeću sesiju kamere uživo. Model se preuzima sa Hugging Face-a na telefon samo na zahtev. Alternativno, preuzmi navedeni ONNX fajl na računar, prenesi ga na telefon i izaberi „Uvezi ONNX”. Aplikacija proverava dužinu i SHA-256 pre korišćenja. Podržava samo navedene verzije. Analiza radi lokalno. Ponderi modela nisu deo APK-a ili repozitorijuma.

- **Krugovi + OCR** je početni izbor. Radi bez dodatnog preuzimanja.
- **[YOLO26s · kenantabak](https://huggingface.co/kenantabak/yolo26s-highway-traffic-signs-23class-tr)** · [best.onnx](https://huggingface.co/kenantabak/yolo26s-highway-traffic-signs-23class-tr/resolve/main/best.onnx?download=true), 38,1 MB. Aplikacija koristi 21 od 23 klase, bez vozila i ljudi. Obuhvata STOP, ustupanje prvenstva, zabranu ulaska i preticanja, radove, krivine, crveno i zeleno svetlo i brzine 30, 50, 60, 70, 80, 100 i 120. Jednosmerna ulica i žuto svetlo nisu podržani. Slike se obrađuju na 768 × 768, video na 512 × 512. Za fotografije i video detekcije zabrane ulaska dodatno se proverava tekst STOP na crvenoj podlozi. Model kartica navodi CC BY 4.0, a metapodaci ONNX fajla AGPL-3.0. Proveriti uslove pre redistribucije.
- **[D-FINE nano · tinylens](https://huggingface.co/tinylens/traffic-sign-light-detector-small)** · [model_quantized.onnx](https://huggingface.co/tinylens/traffic-sign-light-detector-small/resolve/main/onnx/model_quantized.onnx?download=true), 7,1 MB, Apache-2.0. Odvojena opcija za prikupljanje nepoznatih znakova i semafora. Ne čita broj ni boju svetla.

Na fotografiji brojevi okvira odgovaraju redosledu rezultata. Procenat predstavlja ocenu detektora. Ni visoka ocena ne garantuje ispravnu klasifikaciju. U probama je YOLO ponekad mešao STOP sa zabranom ulaska. Aplikacija ne utvrđuje da li se signal odnosi na tvoju traku. Nijedan od ovih rezultata ne utiče na procenu brzine, upozorenja ili odluke na raskrsnici.

### Učenje semafora

U meniju kamere izaberi model koji razlikuje boje semafora, na primer svoj YOLO11n, pa **Učenje semafora**. Režim radi do ručnog zaustavljanja ili prekida sesije. Bez detekcije semafora ne čuva fotografije. Istorija ciklusa koristi isti postupak povezivanja sa raskrsnicom kao testna ruta. Snimanje slika radi i bez GPS-a. U ovom režimu ne nastaju predlozi drugih znakova na mapi.

Prvi kadar, potvrđena promena boje i nova dopunska strelica čuvaju se u punom kadru. Za ostale zapise telefon čuva oblast sa semaforima i pojedinačne PNG isečke. Pri kretanju ili bez podatka o brzini razmak je približno sekunda, a pri brzini ispod 3 km/h deset sekundi. Za crveno i žuto zajedno čuvaju se svi dostupni obrađeni kadrovi, do četiri u sekundi. Promena pokreće i upis do dve sekunde prethodnih kadrova sa semaforom i jedne sekunde posle promene. Ako upis zaostane, broj slika u memoriji je ograničen. Izveštaj navodi preskočene kadrove. Važi postojeća kvota zbirke.

Izvezi zbirku kao ZIP, kopiraj je u projektni folder `temp` i u **Priprema za trening** izaberi **Uvezi ZIP iz /temp/**. U filteru prikaza kadrova izaberi **Semafori · sve po vremenu** ili **Semafori · samo promene**. Vremenska traka prikazuje susedne zapise iste sesije u rasponu od dve sekunde pre i posle kadra. Klik na susedni kadar izvan filtera otvara hronološki pregled. Predlozi telefona čekaju proveru kao i ostale oznake. Na celim kadrovima proveri i ostale znakove pre završetka.

### Istorija i analiza ciklusa semafora

U režimima **Testna ruta** i **Prepoznavanje i čuvanje** telefon lokalno čuva do 1.200 početnih opažanja i promena svetla. Za pregled posle vožnje izaberi **Oznake → Ciklusi semafora**. Pregled zaustavlja kameru. Otvori red da vidiš poslednjih 20 zapisa, trajanje opaženog čekanja i izmerene cikluse. Možeš otvoriti lokaciju na mapi ili obrisati istoriju izabranog signala. Ikonica semafora ozna?ava raskrsnicu za koju postoje zapisi. Boja ikonice ne predstavlja stanje svetla.

Procena koristi jednoznačnu raskrsnicu iz lokalnog indeksa na 5–65 m ispred vozila, smer prilaza i GPS sa prijavljenom greškom do 12 m. Za zaključivanje o prilazu potreban je smer iz kretanja. Pri stajanju se pamti poslednji prilaz. U složenim raskrsnicama može doći do izostanka ili pogrešnog povezivanja. Opšti signal i svaka smerna strelica imaju odvojene istorije. Dopunske strelice i nejasni kadrovi ne daju fazu. Filter prikaza ne menja beleženje.

Prvo opažanje zelenog u novom snimanju ne računa se kao promena na zeleno. Prekid opažanja duži od 2,5 s prekida merenje. Pun ciklus se meri od prelaska na zeleno do narednog prelaska na zeleno uz crveno između njih. Prikazuje se medijana poslednjih najviše sedam punih ciklusa ako su zabeležena bar tri i svaki odstupa najviše tri sekunde od medijane. Kratka čekanja iz različitih vožnji se ne sabiraju. Analiza je eksperimentalna i ne predviđa trenutno svetlo.

### Semafori u prikazu kamere

Pre pokretanja kamere možeš izabrati sve smerove, levo, pravo ili desno. Izbor važi za jednu sesiju i utiče samo na prikaz. Za prikupljanje podataka ostaju sve detekcije. Kamera ne zna u kojoj si traci i ne daje uputstvo za prolazak.

Plavi okvir ističe stabilno očitanje u izabranom smeru ili opšti signal bez prepoznate strelice. Ostali semafori imaju siv okvir. Boja opšteg signala i dopunska strelica prikazuju se odvojeno. Ako za isti smer postoje protivrečne boje, piše „nejasno”. Filter odbacuje vrlo uske, sitne i periferne kandidate, pa može preskočiti i semafor koji je važan za tvoju traku. Tačnost prepoznavanja pojedinih smerova zavisi od primera na kojima je model treniran.

### Zvučna i glasovna upozorenja

Dok si parkiran, otvori **Podešavanja → Prilazak znakovima i rupama**. Izaberi kratak ton ili govor na srpskom, dodirni **Isprobaj upozorenje** i sačuvaj izbor. Podrazumevano su najave isključene. Ako Android nema dostupan lokalni glas za srpski, aplikacija koristi ton. Proveri jačinu zvuka za medije. Zvuk za prekoračenje brzine podešava se zasebno.

Najave rade u prvom planu za sačuvane rupe, STOP, ograničenja brzine, zabrane preticanja i početak ili kraj školske zone. Predlozi kamere čekaju tvoju potvrdu. Prag za najavu je oko šest sekundi vožnje, između 45 i 140 m. Aplikacija traži svež GPS, poznat smer, približavanje i brzinu od najmanje 5 km/h. Razmak između najava je najmanje četiri sekunde. Za ponovnu najavu iste oznake potrebno je udaljiti se preko 180 m. Bliske oznake i nepouzdana lokacija mogu dovesti do propuštenih najava.

### Predlozi znakova sa kamere

„Testna ruta” i „Prepoznavanje i čuvanje” na telefonu beleže predloge za ograničenje brzine, početak i kraj zone škole, STOP i zabranu preticanja. Potrebna je ponovljena detekcija, brzina bar 6 km/h, poznat smer i GPS očitavanje staro do 3 sekunde sa prijavljenom greškom do 15 m. „Samo prepoznavanje” i „Dijagnostika” ne dodaju predloge.

Ljubičasta kamera označava položaj vozila u trenutku prepoznavanja. Dok si parkiran, dodirni je ili otvori **Oznake**. Proveri smer strelice, dodirni stvarnu lokaciju znaka na maloj mapi i izaberi **Potvrdi**. Za početak zone škole odaberi i da li je u naselju. Pogrešan predlog odbaci ili ostavi za kasnije. Samo potvrđene oznake ulaze u redovna upozorenja. Brisanje kadrova iz zbirke ne briše ove zasebne GPS zapise.

Isti znak u krugu od 35 m sa razlikom smera do 35° broji se jednom po pokretanju kamere. Broj sesija i najviša ocena modela služe za pregled. Ponovno pokretanje kamere tokom iste vožnje računa se kao nova sesija. Bliske paralelne ulice mogu dovesti do pogrešnog spajanja.

### Preciziranje predloga tokom vožnji

Kamera na poleđini telefona treba da gleda pravo napred kroz vetrobran. Aplikacija koristi GPS smer kretanja kao smer kamere, bez obzira na rotaciju ekrana. Snimanje puta iza vozila za sada nije podržano.

Ljubičasta oznaka prelazi u žutu kada se najmanje dve sesije i većina upotrebljivih procena slažu u krugu od 10 m. Žuta tačka predstavlja procenu duž puta. Prag od 10 m meri međusobno slaganje, bez garancije da je znak toliko blizu. Proveri mesto i smer pre potvrđivanja. Potvrđene oznake se ne pomeraju automatski.

Za svaki predlog telefon čuva do 12 poslednjih sesija sa položajem, vremenom, preciznošću GPS-a, brzinom, smerom, veličinom i horizontalnim položajem detekcije. Iz jedne sesije koristi se najviše jedan par kadrova istog praćenog znaka. Procena koristi rast znaka i pređeni put pri približavanju. Brzo skretanje, slab rast i zastarela GPS očitavanja isključuju par. Veću težinu imaju precizniji GPS, veći rast i viša ocena modela. Položaj kamere treba da ostane stabilan, bez promene zuma. Bočni položaj znaka se ne procenjuje.

### Kamera uživo na mapi

U sva tri rasporeda u gornjoj traci pod ?Kamera? ostaje poslednji potvr?eni broj dok kamera ne potvrdi novi broj, dok se ne promeni prikazano ograni?enje na mapi ili dok se kamera ne isklju?i. ?uta boja ozna?ava razliku. Razli?iti brojevi u istom kadru ili detekcija kraja ograni?enja odnosno svih zabrana uklanjaju o?itanje. Kamera ne menja aktivno ograni?enje i ne odre?uje na koju traku se znak odnosi.

Dok si parkiran dodirni kameru u gornjem levom uglu mape. „Samo prepoznavanje” obrađuje kadrove bez upisa u zbirku. „Prepoznavanje i čuvanje” uključuje čuvanje samo za tu sesiju, nezavisno od prekidača za pojedinačne fotografije. Dozvoli pristup kameri. Mikrofon se ne koristi.

Oko skriva ili prikazuje poslednji obrađeni kadar. Žuti okviri označavaju kandidate, a upitnik nepročitan broj. FPS označava učestalost analize, najviše četiri kadra u sekundi. Prikazano vreme obuhvata konverziju, detekciju i čitanje broja. Rezultati ne menjaju upozorenja ni ograničenje na mapi. Crveno dugme zaustavlja kameru. Otvaranje podešavanja i odlazak u pozadinu takođe prekidaju sesiju.

U režimu čuvanja ponovljeni kandidat sličnog položaja pokreće upis celog kadra i svih njegovih isečaka uz svežu GPS poziciju ako je dostupna. Posle prekida dužeg od 1,6 sekundi isti znak može ponovo pokrenuti upis. Ovo je približna procena prolaska. Brzo pomeranje, različiti znakovi na istom mestu i zaklanjanje mogu izazvati duplikate ili propuštene znakove. Video se ne snima. Za pregled i izvoz otvori Podešavanja → Proba čitanja znakova → Zbirka i izvoz.

„Dijagnostika” pokreće zasebnu probu. Čuva najviše jedan kadar u sekundi, uključujući one bez detekcija, uz dostupan GPS. Kamera se posle jednog minuta isključuje. Možeš je ranije zaustaviti crvenim dugmetom. U zbirci ovi kadrovi nose oznaku „Test”. Režim pomaže pri pregledu promašaja, posebno u sumrak i noću. Analiza i dalje traži crvenu boju i prsten od najmanje 40 piksela. Pri slabom osvetljenju koristi blaži prag svetline, što može povećati broj pogrešnih detekcija.

U meniju kamere vidiš izabrani model i zauzeće zbirke. „Promeni” otvara izbor modela koji važi i za pojedinačne fotografije i za kameru na mapi. Broj kategorija označava veličinu kataloga modela, bez garancije da je za svaku kategoriju bilo primera na treningu.

Kada ručno zaustaviš režim sa čuvanjem, otvara se izveštaj. Posle automatskog zaustavljanja otvori „Poslednji izveštaj” u meniju kamere dok si parkiran. Od druge sačuvane vožnje dostupna je i „Istorija vožnji”. Telefon pamti najnovijih 20 izveštaja nezavisno od zbirke fotografija. „Samo prepoznavanje” ne dodaje izveštaj.

Izveštaj razdvaja kadrove bez kandidata, kadrove sa kandidatima bez potvrde i kadrove sa bar jednom potvrdom. FPS meri obrađene kadrove u sekundi. Ponovljena očitavanja istog praćenog znaka broje se jednom. Promena svetla ili ponovna detekcija posle gubitka praćenja može se brojati kao novi događaj. „Tok vožnje” prikazuje vreme prvih 200 potvrda od početka sesije. Zbir obuhvata celu sesiju. Potvrda znači da je detekcija prošla filter kroz više kadrova. Za procenu tačnosti potreban je pregled snimaka.

### Testna ruta

Kada model prijavi zeleno svetlo na glavnom semaforu, aplikacija proverava raspored i boju svetla u uspravnom okviru. Ako ne može da potvrdi boju, prikazuje „Semafor · boja nepoznata”. Pri promeni rezultata izvorni kod i ocena modela ostaju u atributima snimka. Provera je eksperimentalna i ne daje dozvolu za prolazak.

Dok si parkiran izaberi kameru → „Testna ruta”. Prvi obrađeni kadar čuva se odmah. Sledeća provera je posle dve sekunde ili ranije pri detekciji. Svaka provera ponovo pokreće interval. Ako se oba uslova poklope, kadar se čuva jednom. GPS filter duplikata između vožnji se preskače. Postojeća kvota zbirke i dalje važi.

„Testna ruta” i „Prepoznavanje i čuvanje” porede umanjenu sliku sa poslednjom sačuvanom u toj sesiji. Do 3 km/h dozvoljene su veće razlike zbog podrhtavanja. Bez brzine koristi se srednja tolerancija. Tokom kretanja preskaču se samo skoro identični kadrovi. Nova potvrđena oznaka, promena prepoznatog svetla ili broja ograničenja prolaze filter sličnosti. Promena koju detektor propusti može se izgubiti ako ostali delovi slike miruju. Za ispitivanje takvih slučajeva „Dijagnostika” zadržava periodično snimanje bez ovog filtera.

Bez detekcija očekuj do oko 150 kadrova za pet minuta i 300 za deset. Sporija obrada može smanjiti broj kadrova. Uz detekcije ih može biti više. Sesiju završi crvenim dugmetom kad se parkiraš. Svaka nova sesija dobija svoj `routeId`. Polje `captureReason` razlikuje `interval` i `detection`.

U lokalnoj laboratoriji otvori raspakovani izvoz i klikni „Pronađi vožnje u izvozu”. Izaberi vožnju po datumu i vremenu. Potvrda prenosa uvek proverava ceo izvoz. Za sopstvene fotografije i video možeš da sačuvaš prikazani originalni kadar u posebnu fasciklu na računaru.

1. Proveri sve predloge i dodaj propuštene znakove i semafore. Izaberi „Potpuno pregledan · sačuvaj i nastavi”. Isto uradi ako na kadru zaista nema znakova. Za starije sačuvane preglede potvrdi da su potpuni pre uključivanja u test.
2. Podesi prag u laboratoriji i izaberi „Testiraj rutu”. Oba modela obrađuju iste originalne kadrove. Nepotpuni pregledi se preskaču. Rezultati se odnose na obrađene kadrove, pa se isti znak može brojati više puta. Detekcije mogu biti zastupljenije od promašaja jer same pokreću čuvanje.
3. Otvori „Poredi pragove od 5% do 95%”. Svaki red prikazuje koliko je objekata svaki model pronašao, propustio, dodao ili pogrešno označio. Klikni na prag ili pomeri klizač za detaljan pregled bez ponovne analize slika. Rezultati koriste oznake sa početka testa. Posle ispravljanja oznaka ponovi test.
4. Otvori grešku klikom na stavku ispod tabele. Preuzmi JSON izveštaj za kasnije poređenje. Sadrži identifikatore modela, izabrani prag, poređenje 19 pragova, okvire, rezultate, vremena i razloge preskakanja kadrova. Promena praga u laboratoriji ne menja postavke telefona.

### Poređenje po osvetljenju

Posle testa rute izaberi „Tamno”, „Umereno” ili „Svetlo”. Tabela, greške i svih 19 pragova se ažuriraju bez ponovnog pokretanja modela. Grupe se zasnivaju na prosečnoj svetlini kadra. Na primer, dnevni snimak iz tunela može pripasti tamnoj grupi. Panel koristi oznaku sa telefona kada postoji, a inače je procenjuje na računaru iz kadra pripremljenog za analizu. JSON zadržava celu rutu, rezultate po grupama (`byLighting`), izabrani filter i izvor procene za svaki kadar.

Za svaki model panel predlaže prag sa najvećim F1 za pronalaženje objekata u prikazanom uzorku. Pri jednakom F1 prednost imaju veći broj pogodaka, zatim prag bliži 40%. Bez pogodaka nema predloga. Klik menja zajednički prag samo u laboratoriji. Pogrešno očitan broj može imati tačan okvir, zato pogledaj i kolonu „Tačna oznaka”.

„Samo periodični kadrovi” uključuje samo zapise sa `captureReason=interval`. Detekcije pomeraju sledeći periodični upis, pa i ova grupa može imati manje znakova. Uporedi je sa celom rutom i proveri predlog na drugoj vožnji. JSON sadrži predloge za obe grupe i pojedinačne nivoe osvetljenja.

### Rezultati po vrsti znaka

Ispod rezultata testa otvori „Rezultati po vrsti znaka”. Ako je na znaku 30 km/h, a YOLO pročita 50 km/h, red za 30 km/h prikazuje pronađen okvir i pogrešnu oznaku. Kolona „Pročitano kao” navodi broj takvih zamena. Višak predstavlja detekcije bez odgovarajućeg označenog objekta. D-FINE se ocenjuje samo za razliku između znaka i semafora.

Klik na oznaku sa greškama izdvaja kadrove za taj model i oznaku. „Prikaži sve greške” vraća celu listu. JSON polje `bySign` sadrži rezultate oba modela za izabrani prag, osvetljenje i grupu kadrova.

### Provera pragova na drugoj vožnji

1. Testiraj prvu vožnju i preuzmi JSON. Ako je uključen filter „Samo periodični kadrovi”, za predloge će se koristiti samo ta grupa.
2. Testiraj drugu vožnju sa istim modelima. Ispod tabele pragova izaberi „Proveri pragove iz druge vožnje” i učitaj prvi JSON.
3. Za svaki model i osvetljenje uporedi broj promašaja, višak i pogrešne oznake na drugoj vožnji. Levo je stalni prag od 40%, desno predlog iz prve vožnje. Klizač laboratorije ne menja ovu tabelu. Ako za neko osvetljenje nema predloga, odgovarajući red ostaje bez poređenja.
4. Ponovo preuzmi JSON druge vožnje da sačuvaš poređenje u polju `validation`.

Panel proverava identifikatore kadrova i dostupne identifikatore vožnji. Kopije slika pod novim identifikatorima mogu proći tu proveru. Za pouzdaniju ocenu snimi dve odvojene vožnje.

### Pojedinačne fotografije

Dok si parkiran, otvori Podešavanja → Proba čitanja znakova. Dugme „Isprobaj na primeru” šalje nacrtani znak 50 kroz istu obradu kao fotografiju. Možeš i da fotografišeš znak ili izabereš sliku iz galerije. Vreme u milisekundama obuhvata traženje krugova i čitanje brojeva posle učitavanja slike.

Aplikacija lokalno traži do pet najvećih crvenih prstenova na svetloj podlozi i koristi ML Kit za čitanje cifara od 10 do 130 u koracima od 10. Udaljeni, zaklonjeni i kosi znakovi mogu izostati. Moguća su pogrešna očitavanja. Rezultat ne menja mapu, upozorenja ni sačuvane oznake. Fotografija se ne šalje serveru aplikacije.

### Razvojna zbirka i pregled na računaru

1. U „Probi čitanja znakova” uključi „Čuvaj pojedinačne slike za učenje”. Izbor ostaje sačuvan. Ugrađeni primer se preskače. Čuvaju se i kadrovi bez rezultata za naknadno označavanje propuštenih znakova.
2. „Zbirka i izvoz” prikazuje kadrove, isečke i procene. Ikonica gore desno otvara limit i GPS filter. Početni limit je 2 GB. Izaberi 1, 2, 5, 10 ili 20 GB ili upiši svoju vrednost. Kada nema mesta, nova slika se ne dodaje. Smanjivanje limita ne briše snimke. Zbirka je u privatnoj Android fascikli bez automatske rezervne kopije i briše se deinstalacijom.
3. Dugmetom ZIP izvezi zbirku, prenesi je na računar i raspakuj u zasebnu privatnu fasciklu izvan javnog web direktorijuma. Arhiva nije šifrovana i može sadržati koordinate, lica i tablice. Brisanje na telefonu ne uklanja već izvezene kopije.
4. Otvori [tool/review.html](tool/review.html) lokalno u Chrome-u ili Edge-u. Izaberi raspakovanu fasciklu koja sadrži direktorijume `frame-…` i dozvoli upis. Izaberi kandidata iz liste, potvrdi, ispravi ili odbaci procenu. Za propušten znak prevuci okvir preko slike i unesi oznaku. Za znak i dopunsku tablu možeš uneti istu grupu.
5. Klikni „Sačuvaj pregled kadra” pre prelaska na sledeću sliku. Sačuvaj i proverene kadrove bez znakova. Panel piše zaseban `review.json` u fasciklu kadra. Sačuvaj tu fasciklu sa ispravkama, jer ih izvorni ZIP nema.

6. Za opciono čišćenje izaberi „Potvrda prenosa” u panelu. Prenesi preuzeti `potvrda-prenosa.json` na telefon i otvori Zbirka i izvoz → Statistika i prenos → Učitaj potvrdu prenosa. Telefon poredi SHA-256 vrednosti svih fajlova kadra. Tek posle potvrde korisnika brišu se kadrovi koji se u celosti podudaraju. Pre brisanja proveri da je kopija i dalje na računaru. ZIP izvoz sam ne briše podatke.

Novi zapisi (verzija 2) koriste `frame.jpg` kvaliteta 90, `sample.json` i po jedan PNG za svakog kandidata telefona isečen pre JPEG kompresije. Podržani su i stari zapisi sa `frame.png`. Okvir je [x, y, širina, visina] u pikselima od gornjeg levog ugla. Predviđanje sadrži oznaku, atribute, sirovo očitavanje i pouzdanost ako je dostupna. Nepoznati kandidati imaju oznaku `UNKNOWN`. Ručno dodati okviri u pregledu imaju `id: null`. Izvorna procena ostaje neizmenjena.

GPS filter radi samo u režimu „Prepoznavanje i čuvanje”. Preskače ponovljeno očitavanje jednog broja ako u zbirci postoji zapis iste verzije detektora sa istom kategorijom osvetljenja, na udaljenosti do 20 m i uz razliku smera do 20°. Traži prijavljenu grešku do 10 m. Položaj vozila i prosečna svetlina kadra su približni pokazatelji. Ako se brišu preneti kadrovi, sledeća sesija ih više ne koristi za poređenje.

„Statistika i prenos” prikazuje prosečnu veličinu kompleta u zbirci. Brzina popunjavanja računa se iz sačuvanih bajtova i trajanja završenih sesija „Prepoznavanje i čuvanje”. Preostali sati procenjuju se prema limitu zbirke. Stvarno slobodan prostor na uređaju može biti manji.

Za kameru se beleži poslednja GPS pozicija vozila pre otvaranja kamere ako je mlađa od 10 sekundi. To nije tačan položaj znaka. Za galeriju se ne beleži lokacija. Vreme označava početak postupka izbora ili snimanja. Panel podržava proizvoljne kategorije, ali automatski čitač još traži samo crvene krugove sa brojem. Ispravke se ne koriste automatski za treniranje.

## Sledeći razvoj

Kada telefon nema pouzdan smer, aplikacija procenjuje smer iz dva uzastopna pomeranja sa razlikom do 25°. Potrebna je brzina od najmanje 1,5 m/s i prijavljena greška do 10 m. Svako pomeranje mora biti najmanje 8 m i najmanje 2 m duže od zbira grešaka oba položaja. Dok nema dovoljno podataka, izbor deonice se obavlja bez smera.

Kada je smer poznat i prijavljena greška do 10 m, aplikacija do pet sekundi pamti poslednju jednoznačnu deonicu. Ako GPS zatim odgovara i paralelnoj ulici, prednost može dobiti ista deonica ili njen direktan nastavak u smeru vožnje, uključujući skretanje. Taj izbor ne sme da poveća procenu brzine u odnosu na druge kandidate niti da potisne nepoznato ograničenje. Veza se procenjuje po zaokruženim koordinatama krajeva segmenata. Kratki međusegmenti, nadvožnjaci i složene raskrsnice mogu zbuniti procenu.

Na snimcima sa lokalnih puteva porediti modele za evropske znakove, uključujući YOLO. Meriti pogrešna očitavanja broja, propuštene znakove, kašnjenje i zagrevanje telefona. Pre povezivanja sa prikazom proveriti smer, dopunske table i ponovljene detekcije.

## Lokalna laboratorija za poređenje modela

### Priprema za trening u Brave-u, Chrome-u ili Edge-u

1. Kopiraj izvoz sa telefona u `temp/` pod originalnim imenom `e-Suvozac-….zip` i pokreni `tool/lab.cmd`. Otvara se [priprema za trening](http://127.0.0.1:8765/training.html). Ako prvi port koristi drugi program, koristi adresu iz prozora pokretača. U otvorenom panelu možeš kliknuti „Uvezi ZIP iz /temp/”. Originali ostaju sačuvani.
2. Slike se porede po SHA-256 sadržaja. Identična fotografija iz novog izvoza zadržava prvi zapis i postojeće ispravke. Vizuelno slične fotografije ostaju zasebni kadrovi. Novi snimci se lokalno analiziraju pomoću YOLO26s i D-FINE. Podrazumevani prikaz prvo nudi kadrove sa detekcijama od najmanje 40%. Predlozi modela su nacrti.
3. Klikni na žuti okvir ili stavku desno. **P** potvrđuje vrstu, **K** otvara pretraživ katalog, a **X** odbacuje lažnu detekciju. Katalog ima 56 radnih klasa sa pojednostavljenim simbolima. Za ograničenje visine izaberi klasu i unesi npr. „4,5 m”. Dodatni tekst se čuva uz oznaku i u manifestu. Za obučavanje detektora koristi se klasa, bez čitanja dodatnog teksta.
4. Prevuci okvir oko svakog propuštenog znaka. **N** omogućava crtanje preko postojećeg okvira. Pomeri okvir prevlačenjem ili promeni veličinu povlačenjem belog ugla. Zumiraj točkićem, pomeraj sliku držeći razmak. **Ctrl+Z** poništava poslednju izmenu na otvorenom kadru. **Esc** ili klik izvan prozora zatvara katalog.
5. **Enter** završava pregled i prelazi na sledeći nezavršen kadar. Potvrdi i slike na kojima zaista nema znakova. Strelice menjaju kadar bez završavanja. Nacrti se čuvaju automatski, a poslednji kadar u pregledaču. Izmena završenog kadra vraća ga u nacrte dok ponovo ne potvrdiš završetak.
6. „Statistika” prikazuje potvrđene oznake iz završenih kadrova. „Izvezi za YOLO” pravi zasebnu fasciklu za svaki izvoz cele završene kolekcije, uključujući prazne oznake za proverene negativne primere. Prva grupa ide u train, druga u val, treća u test. Kasniji izvozi zadržavaju raspodelu postojećih vožnji. Snimci bez identifikatora vožnje grupišu se po UTC datumu. Završi primere sa znakovima iz bar dve vožnje pre treninga i izdvoji treću za nezavisnu proveru.

Lokalna zbirka je u `.tools/training/`. Kopiraj je na sigurno mesto za rezervnu kopiju, posebno `reviews/` i `splits.json`. ZIP sa telefona ne sadrži naknadne ispravke. Fotografije mogu sadržati lica i tablice. U `exports/` su pripremljene fotografije, normalizovani YOLO okviri, `data.yaml` i `manifest.json`. Pokretanje obuke i postavljanje treniranog modela na telefon su odvojeni koraci. Podaci iz ove zbirke su zasebni od ručnog pregleda u staroj laboratoriji.

U „Statistika → Kvalitet skupa podataka” izaberi zvezdicom prioritetne znakove i podesi cilj za broj oznaka u treningu. Izbor ostaje u tom pregledaču. Panel pri otvaranju računa podelu završenih kadrova po pravilima sledećeg izvoza bez promene sačuvanih podela. Predlozi za sledeću vožnju daju prednost prioritetima sa najmanje primera. Novi kadrovi mogu pripasti i validaciji ili testu. Klik na znak otvara kadrove iz kolekcije, uključujući nacrte.

„Raznovrsnost” prikazuje grupe vožnji, približne lokacije kamere, osvetljenje, veličine oznaka i procenjeni broj sličnih kadrova. Lokacije se grupišu u krugu od 30 m, uz izostavljanje GPS očitavanja čija je prijavljena greška veća od 30 m. Za ranije uvoze GPS se čita iz dostupnih izvornih ZIP-ova. Lokalni keš `.tools/training/quality-v1.json` sadrži koordinate i umanjene prikaze slika. Preglednica dobija samo zbirne podatke.

Glavni semafor sa strelicama označi jednim okvirom oko sva tri polja i izaberi smer i trenutno svetlo. Za istovremeno crveno i žuto svetlo označi glavni semafor jednim okvirom. Dodatnu sekciju označi posebnim okvirom prema smeru zelene strelice ili kao ugašenu ako je jasno vidiš i nije upaljena.

### Replay vožnje

U „Priprema za trening” otvori „Replay vožnje”. Izaberi broj uvezenog ZIP paketa i dva različita završena modela. „Pokreni replay” obrađuje fotografije na računaru. Prozor možeš zatvoriti i kasnije otvoriti rezultat u „Sačuvana poređenja”. Za prikaz slika potrebna je originalna zbirka. Rezultati se čuvaju u `.tools/training/replays/`.

„Pusti” menja fotografiju svake sekunde. Filter za razlike poredi klase i broj pojavljivanja u kadru. Oznake i podela skupa odgovaraju izvozu desnog modela. „Van izvoza” izdvaja fotografije koje taj izvoz nije sadržao. Za pojedinačnu ispravku klikni „Otvori kadar za označavanje”. Replay ne menja oznake automatski.

Računar izvršava mobilne ONNX modele sa pragom od 40% na sačuvanim slikama. Naknadna provera boja semafora i obrada toka kamere na telefonu nisu uključene. Za zaseban lokalni HTML pregled poslednje dve povezane verzije možeš koristiti i `tool\replay.cmd 2` za paket 2.

### Trening, verzije i Android

„Maks. epoha” je gornja granica. Ultralytics podrazumevano zaustavlja trening posle 20 uzastopnih epoha bez poboljšanja validacionog mAP50–95 od prvog pozitivnog rezultata. Vrednost 0 isključuje automatsko zaustavljanje. U istoriji proveri najbolju epohu i broj epoha bez napretka. Rani završetak nastavlja na proveru i izvoz najboljih težina, dok „Prekini trening” otkazuje posao.

Na ovom računaru je radno okruženje pripremljeno. Na novom Windows računaru instaliraj Node.js i uv, pokreni `tool/setup-trainer.cmd`, a zatim `tool/lab.cmd`. Instalacija preuzima Python 3.12, PyTorch, Ultralytics i početni YOLO11n. Uz prepoznatu NVIDIA instalaciju preuzima se CUDA varijanta PyTorcha. Za sam trening računar koristi GPU kada je dostupan ili CPU. Instalacija i preuzimanje težina zahtevaju internet. Slike i oznake obrađuju se lokalno.

1. U „Priprema za trening” završi kadrove iz različitih vožnji. Pokušaj da u svakoj grupi imaš više primera istih vrsta znakova u različitim uslovima. Dodaj i proverene kadrove bez znakova. Izaberi „Izvezi za YOLO” za novi presek zbirke. Naknadne ispravke ulaze tek u sledeći izvoz.
2. Otvori „Trening i modeli”. Izaberi izvoz, početne težine i broj epoha. Za prvi trening koristi YOLO11n. Za dalje usavršavanje izaberi uspešnu verziju iz istorije. Podrazumevano je 30 epoha i grupa od 4 slike. Ako nema dovoljno GPU memorije, pokušaj grupu od 2 ili 1. Jedna epoha je jedan prolazak kroz trening skup. Slike se ne preslikavaju horizontalno jer to menja značenje strelica i brojeva.
3. Klikni „Pokreni trening”. Prati fazu, uređaj, broj epoha i metrike. Možeš zatvoriti dijalog ili karticu dok proces radi. Za prekid koristi dugme u panelu. Završenim verzijama se pristupa i posle ponovnog pokretanja laboratorije. Čuvaj `.tools/training/runs/` i `.tools/training/exports/` zajedno sa ostatkom zbirke. U fascikli verzije su `train.log`, konfiguracija, metrike, najbolje težine i mobilni paket.
4. „Sve kategorije” prikazuje rezultat na celom označenom skupu novog izvoza. Ako si izabrao prethodnu verziju i proširio katalog, „Zajedničke kategorije” ocenjuje obe verzije na istim kadrovima uz samo one oznake koje oba modela poznaju. Kod istog kataloga dovoljna je jedna tabela. Otvori „Poređenje po znakovima” za broj oznaka, AP50–95 obe verzije i promenu u procentnim poenima. Kategorije bez primera u skupu se izostavljaju. Ako test nema oznake, koristi se validacija koja je služila i izboru težina. Takvi rezultati nisu nezavisna procena kvaliteta. Prvi trening od osnovnog YOLO11n nema prethodni model sa našim klasama za poređenje.
5. Preuzmi `.esmodel` i prenesi ga na telefon ili izaberi „Kopiraj na USB telefon” za jedan povezan fizički uređaj sa odobrenim USB otklanjanjem grešaka i instaliranim ADB-om. Paket završava u fascikli Download. U aplikaciji otvori **Podešavanja → Proba čitanja znakova → Uvezi moj model**. Uvozi samo sopstvene pakete. Aplikacija proverava kontrolnu sumu, redosled klasa, oblik izlaza i probno izvršavanje. Kontrolna suma ne dokazuje poreklo paketa.
6. Kratki identifikator u listi na telefonu odgovara identifikatoru verzije u panelu. Izbor ranije verzije vraća taj model za fotografije i kameru uživo. Možeš ponovo izabrati ugrađene detektore. Kompatibilne verzije ESUV1 ne zahtevaju novi APK. Modeli su probni i ne menjaju ograničenja na mapi.

ESUV1 sadrži zaglavlje, SHA-256, redosled 76 klasa iz kataloga i ONNX sa ulazom 1 × 3 × 640 × 640 i izlazom 1 × 80 × 8400. Aplikacija prihvata i ranije modele sa 56, 57, 59, 60 ili 64 klase. Promena redosleda ili broja klasa zahteva usklađivanje sa telefonom. Za dokumentaciju pogledaj [Ultralytics izvoz](https://docs.ultralytics.com/modes/export/) i [događaje tokom treninga](https://docs.ultralytics.com/usage/callbacks/).

### Pokretanje i poređenje modela

Na Windows-u sa Node.js i npm pokreni [tool/lab.cmd](tool/lab.cmd). Pri prvom pokretanju skripta preuzima ONNX Runtime i dva modela u `.tools`. Server proverava SHA-256 oba modela. Pokretač otvara laboratoriju u podrazumevanom pregledaču i koristi postojeću instancu ako već radi. Ako drugi servis zauzima port 8765, pokretač pokušava sledeće portove zaključno sa 8775. Za rad sa fasciklama koristi Chrome ili Edge i adresu ispisanu u prozoru pokretača. Server se zaustavlja sa Ctrl+C u prozoru u kom je pokrenut.

Izaberi svoju sliku ili video, nalepi sliku preko Ctrl+V ili izaberi „Uzmi kadar iz pregleda” za otvoreni kadar sa telefona. Server obrađuje samo umanjene kadrove u memoriji na ovom računaru. Pauziraj video za pregled pojedinačnog kadra. Klizač filtrira postojeće detekcije, a promena svetline pokreće novu analizu. Zatamnjenje ne simulira šum, odsjaj i zamućenje noćne vožnje.

YOLO26s prepoznaje ograničen skup vrsta znakova. D-FINE razlikuje znak od semafora. Procenti su ocene pojedinačnog modela. Vremena obuhvataju pripremu tenzora, izvršavanje i čitanje rezultata na računaru. Android dodatno koristi OCR za STOP. Za kadar iz pregleda dugme „+ Za proveru” dodaje predlog ili bira postojeći okvir ako se preklapaju. Pregledaj predloge i sačuvaj izmene u panelu. Ovaj postupak ne pokreće trening.
