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
3. U emulatoru promeni GPS koordinate. Na udaljenosti do 150 m videćeš najbliže oznake. Rastojanje se računa pravolinijski, uključujući paralelne ulice i suprotni smer.
4. Dodirni rupu na mapi ili u spisku. Posle sedam dana spisak je izdvaja za proveru. „Još postoji” ponovo pokreće rok. „Da, ukloni” briše oznaku.

Oznake se čuvaju lokalno u SharedPreferences. Nema naloga ni servera za oznake. Mapa preko interneta traži pločice za prikazano područje od OpenStreetMap servera. [Autori i licenca](https://www.openstreetmap.org/copyright) · [Uslovi korišćenja servera](https://operations.osmfoundation.org/policies/tiles/).

## Kako da učiš kroz projekat

- lib/road_mark.dart prikazuje enum, klase, JSON i sortiranje. Probaj da promeniš radijus i prilagodiš test u test/widget_test.dart.
- lib/mark_form.dart prikazuje StatefulWidget, proveru unosa i vraćanje rezultata kroz Navigator.
- lib/main.dart povezuje GPS tok, setState, mapu i lokalno čuvanje. Brzina je procena iz GPS-a. Uzorke starije od 10 sekundi ili sa prijavljenom greškom preko 50 m odbacujemo.

## Zone škole u Srbiji

Dugim pritiskom odredi mesto znaka. Izaberi „Zona škole” i „Početak” ili „Kraj”. Samo za početak izaberi položaj u naselju ili van njega. Naziv i uparivanje nisu potrebni.

Drugi dodir određuje samo smer. Za početak dodirni ulicu ispred vozila nakon ulaska, a za kraj mesto odakle vozilo prilazi znaku. Strelica pokazuje smer vožnje. Svaki znak se čuva zasebno. Stare deonice i tačkaste oznake zadržavaju prethodno ponašanje.

Za standardno vreme prema [članu 163 ZOBS](https://www.paragraf.rs/propisi/zakon_o_bezbednosti_saobracaja_na_putevima.html) prikazujemo 30 km/h u naselju ili 50 km/h van naselja od 07:00 do 21:00 po vremenu u Srbiji. Dodatni oprez kreće u 06:55. Za detektovan ulazak pre 21:00 traje do izlaska ili do 21:05, šta nastupi prvo. Posebna vremena sa znakova nisu podržana.

GPS procenjuje prolazak pored sačuvanog znaka u smeru strelice. Početak uključuje stanje zone, a bilo koji kraj u smeru vožnje ga isključuje. Skretanje i prekid GPS-a ne brišu stanje. Ponovno pokretanje procesa aplikacije resetuje stanje. Kamera još nije povezana.

Ako aplikacija propusti izlaz, procena zone prestaje kada GPS pokaže udaljenost od najmanje 2 km vazdušnom linijom od prvog ulaznog znaka. U meniju Podešavanja → Zona škole možeš promeniti prag. Aplikacija čuva izbor na uređaju i proverava ga sa sledećim GPS očitavanjem čija je prijavljena greška do 20 m. Prag ne potvrđuje stvarni kraj zone.

## Procena ograničenja u Srbiji

Za putnički automobil bez dodatnih ograničenja, opšte brzine su 50 km/h u naselju i 80 km/h na ostalim putevima van naselja, odnosno 100 na motoputu i 130 na auto-putu van naselja. Vidi [članove 43–45 ZOBS-a](https://www.paragraf.rs/propisi/zakon_o_bezbednosti_saobracaja_na_putevima.html). Prati saobraćajne znakove. Oznaka „Procena” ne potvrđuje pravo na vožnju prikazanom brzinom.

GPS se poredi sa obližnjim segmentima iz lokalnog indeksa. Za ovo poređenje telefon ne šalje koordinate serveru. Podloga mape se i dalje učitava preko interneta.

- „OSM · deonica” označava broj upisan u podatke o putu. Ako se ograničenja razlikuju po smeru, potrebna je pouzdana procena smera.
- Podržan je i poseban dnevni režim 30 km/h od 07:00 do 21:00 uz osnovnih 50 km/h, kakav je zabeležen na delovima Maksima Gorkog u Subotici. Aplikacija prikazuje dodatni oprez od 06:55 i za neprekidno praćen raniji ulazak najduže do 21:05. Drugi vremenski režimi još nisu podržani.
- Kada broj nedostaje, koriste se podaci o režimu puta. Kategorija OSM `trunk` sama po sebi ne potvrđuje motoput.
- „Moguće naselje” i „Moguć otvoren put” su grube procene na osnovu vrste puta, stambenih površina i okolnih zgrada. Ovi podaci ne određuju pravne granice naselja. Naročito su nepouzdani blizu ulaza u naselje i u slabo mapiranim mestima.
- Ako se brzine na dva podjednako verovatna puta razlikuju, prijavljena greška GPS-a prelazi 20 m ili je u podacima označeno uslovno ograničenje koje aplikacija ne tumači, prikaz je „Nepoznato”. Školska zona se procenjuje odvojeno i zadržava se niža vrednost.
- Ručne oznake brzine ostaju upozorenja. Aplikacija još ne prepoznaje znak prestanka, privremene radove ni prestanak važenja na raskrsnici. Ne primenjuje posebna pravila za probne dozvole i druge kategorije vozila.

### Obnavljanje podataka

Indeks `assets/serbia.roads` je izvedena baza podataka © [OpenStreetMap contributors](https://www.openstreetmap.org/copyright), dostupna pod [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/). Izvor je [Geofabrik Srbija](https://download.geofabrik.de/europe/serbia.html), izvod od 26.12.2026. Licenca izvornog koda ne menja licencu baze. Indeks se distribuira i u samom APK-u, u `assets/flutter_assets/assets/serbia.roads`.

Za osvežavanje preuzmi novi `serbia-latest.osm.pbf` sa Geofabrika u lokalni direktorijum `.tools`. U Python okruženju sa paketima iz zaglavlja skripte pokreni sledeće komande i ažuriraj datum izvoda.

```powershell
python tool/roads.py .tools/serbia-latest.osm.pbf assets/serbia.roads
flutter test
flutter build apk --debug
```

## Sledeći razvoj

Sledeći korak je povezivanje uzastopnih GPS uzoraka sa rutom, prepoznavanje granica naselja i provera vremenski uslovljenih ograničenja.

Zatim na snimcima sa lokalnih puteva porediti modele za evropske znakove, uključujući YOLO. Meriti pogrešna očitavanja broja, propuštene znakove, kašnjenje i zagrevanje telefona. Pre povezivanja sa prikazom proveriti smer, dopunske table i ponovljene detekcije. Kamera i modeli još nisu uključeni.
