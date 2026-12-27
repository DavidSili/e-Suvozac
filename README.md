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

## Sledeći razvoj

Važeće ograničenje ostaje nepoznato. Prvo treba povezati GPS trag sa usmerenim deonicama puta, proveriti podatke maxspeed i uslovna ograničenja, pa obraditi početak i kraj zona. Za testove koristiti snimljene rute sa ručno proverenim očekivanim rezultatima.

Zatim na snimcima sa lokalnih puteva porediti modele za evropske znakove, uključujući YOLO. Meriti pogrešna očitavanja broja, propuštene znakove, kašnjenje i zagrevanje telefona. Pre povezivanja sa prikazom proveriti smer, dopunske table i ponovljene detekcije. Kamera i modeli još nisu uključeni.
