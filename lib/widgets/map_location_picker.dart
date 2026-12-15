// Map pin picker for the pharmacy store location.
//
// The pharmacy taps the map to place a pin. The picked point is the pickup
// coordinate saved on the pharmacy doc (`location` GeoPoint + lat/lng) and
// copied onto orders so the rider can open that exact point in Google Maps.
//
// Uses OpenStreetMap tiles through flutter_map: no API key, works on web
// and Android/iOS.
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';

import '../theme/app_theme.dart';

/// Default map centre when no pin exists yet (Dehradun).
const LatLng klinixyDefaultStoreCenter = LatLng(30.3165, 78.0322);

class MapLocationPicker extends StatefulWidget {
  final LatLng? value;
  final ValueChanged<LatLng> onPicked;
  final double height;

  const MapLocationPicker({
    super.key,
    required this.value,
    required this.onPicked,
    this.height = 240,
  });

  @override
  State<MapLocationPicker> createState() => _MapLocationPickerState();
}

class _MapLocationPickerState extends State<MapLocationPicker> {
  final MapController _mapController = MapController();
  late LatLng _center;

  @override
  void initState() {
    super.initState();
    _center = widget.value ?? klinixyDefaultStoreCenter;
  }

  @override
  void didUpdateWidget(covariant MapLocationPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.value;
    final prev = oldWidget.value;
    // Follow an outside change (e.g. "Use current GPS") without fighting
    // the user's own map panning.
    if (next != null &&
        (prev == null ||
            prev.latitude != next.latitude ||
            prev.longitude != next.longitude)) {
      _center = next;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          _mapController.move(next, _mapController.camera.zoom);
        } catch (_) {}
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final pin = widget.value;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: widget.height,
        decoration: BoxDecoration(
          color: colors.surfaceLight,
          border: Border.all(color: colors.surfaceLight),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _center,
                initialZoom: 14,
                minZoom: 5,
                maxZoom: 19,
                onTap: (_, point) => widget.onPicked(point),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.klinixy.pharmacy',
                ),
                if (pin != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: pin,
                        width: 44,
                        height: 44,
                        alignment: Alignment.topCenter,
                        child: const Icon(
                          Icons.location_on,
                          size: 44,
                          color: AppColors.error,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  pin == null
                      ? 'Tap the map to place your pharmacy pickup pin.'
                      : 'Pickup pin: ${pin.latitude.toStringAsFixed(6)}, ${pin.longitude.toStringAsFixed(6)} — tap the map to move it.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
