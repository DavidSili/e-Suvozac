import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SavedView {
  const SavedView(this.center, this.zoom, this.rotation);
  final LatLng center;
  final double zoom;
  final double rotation;

  static const fallback = SavedView(LatLng(44.815, 20.46), 16, 0);
  static const _key = 'map.view';

  Future<void> save(SharedPreferencesAsync prefs) => prefs.setStringList(
    _key,
    [
      center.latitude,
      center.longitude,
      zoom,
      rotation,
    ].map((n) => n.toString()).toList(),
  );

  static Future<SavedView> load(SharedPreferencesAsync prefs) async {
    try {
      final parts = await prefs.getStringList(_key);
      if (parts == null || parts.length != 4) return fallback;
      final v = parts.map(double.parse).toList();
      if (v.any((x) => !x.isFinite) ||
          v[0].abs() > 90 ||
          v[1].abs() > 180 ||
          v[2] < 0 ||
          v[2] > 19) {
        return fallback;
      }
      return SavedView(LatLng(v[0], v[1]), v[2], v[3]);
    } catch (_) {
      return fallback;
    }
  }
}
