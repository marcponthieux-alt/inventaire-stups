import 'package:flutter/material.dart';

import 'models.dart';
import 'ui.dart';

/// Schéma des colonnes et des tiroirs (haut / bas) : une case par zone. La zone [lit] est allumée ;
/// toucher une case appelle [onTap].
class ZoneSchema extends StatelessWidget {
  final List<Zone> zones;
  final int rows, cols;
  final String? lit;
  final void Function(String zone)? onTap;
  const ZoneSchema({super.key, required this.zones, required this.rows, required this.cols, this.lit, this.onTap});

  @override
  Widget build(BuildContext context) {
    final at = {for (final z in zones) '${z.r}:${z.c}': z};
    return Column(children: [
      for (var r = 0; r < rows; r++)
        Padding(
          padding: EdgeInsets.only(bottom: r == rows - 1 ? 0 : 4),
          child: Row(children: [
            for (var c = 0; c < cols; c++)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: c == cols - 1 ? 0 : 4),
                  child: _cell(at['$r:$c']),
                ),
              ),
          ]),
        ),
    ]);
  }

  Widget _cell(Zone? z) {
    if (z == null) return const SizedBox(height: 34);
    final on = z.name == lit;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap == null ? null : () => onTap!(z.name),
      child: Container(
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? const Color(0xFFFFC107) : Colors.white,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: on ? const Color(0xFFB88700) : const Color(0xFFB0BEC5), width: on ? 2 : 1),
        ),
        child: Text(z.name, maxLines: 1, overflow: TextOverflow.clip, style: TextStyle(fontSize: 11.5, fontWeight: on ? FontWeight.w900 : FontWeight.w600, color: on ? Colors.black : C.pri)),
      ),
    );
  }
}
