import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:track360/features/google_maps_page.dart';

void main() {
  test('map URL points to Google Maps without spoofing a GPS position', () {
    final url = googleMapsUrl(null);
    expect(url.scheme, 'https');
    expect(url.host, 'www.google.com');
    expect(url.queryParameters['api'], '1');
    expect(url.queryParameters['map_action'], 'map');
    expect(url.queryParameters.containsKey('query'), isFalse);
  });

  test('location URL encodes coordinates and is a single snapshot', () {
    final url = googleMapsUrl(const LatLng(26.5, -81.25));
    expect(url.path, '/maps/search/');
    expect(url.queryParameters['query'], '26.5,-81.25');
    expect(url.queryParameters['api'], '1');
    expect(url.toString(), contains('%2C'));
    expect(Uri.parse(url.toString()).queryParameters['query'], '26.5,-81.25');
  });
}
