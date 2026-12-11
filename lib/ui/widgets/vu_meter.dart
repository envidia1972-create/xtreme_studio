import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Vumetro de barras segmentadas con pico y RMS, **canal por canal**.
///
/// Se dibuja a mano (en vez de usar un widget de progreso) porque en cabina
/// importa ver la escala real en dBFS y donde esta el limite de saturacion:
/// el verde indica margen, el amarillo atencion y el rojo recorte inminente.
///
/// Muestra dos barras etiquetadas L y R. Si solo se pasan los niveles
/// generales ([peakDb]/[rmsDb]) ambas barras repiten el mismo valor, que es lo
/// que corresponde a una captura mono. El motor pasa los seis valores por
/// canal, de modo que en estereo cada barra mide lo suyo.
class VuMeter extends StatelessWidget {
  const VuMeter({
    super.key,
    required this.peakDb,
    required this.rmsDb,
    this.holdDb,
    this.peakDbLeft,
    this.peakDbRight,
    this.rmsDbLeft,
    this.rmsDbRight,
    this.holdDbLeft,
    this.holdDbRight,
  });

  /// Pico general en dBFS (-60 a 0). Se usa si faltan los valores por canal.
  final double peakDb;

  /// Nivel promedio percibido general.
  final double rmsDb;

  /// Pico retenido general. Si es `null`, se usa [peakDb].
  final double? holdDb;

  /// Pico instantaneo del canal izquierdo.
  final double? peakDbLeft;

  /// Pico instantaneo del canal derecho.
  final double? peakDbRight;

  /// RMS del canal izquierdo.
  final double? rmsDbLeft;

  /// RMS del canal derecho.
  final double? rmsDbRight;

  /// Pico retenido del canal izquierdo.
  final double? holdDbLeft;

  /// Pico retenido del canal derecho.
  final double? holdDbRight;

  /// Rango visible del vumetro.
  static const double floorDb = -48;
  static const double ceilDb = 0;

  double get _leftPeak => peakDbLeft ?? peakDb;
  double get _rightPeak => peakDbRight ?? peakDb;
  double get _leftRms => rmsDbLeft ?? rmsDb;
  double get _rightRms => rmsDbRight ?? rmsDb;
  double get _leftHold => holdDbLeft ?? holdDb ?? _leftPeak;
  double get _rightHold => holdDbRight ?? holdDb ?? _rightPeak;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'NIVEL DE ENTRADA',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        _ChannelMeter(
          label: 'L',
          peakDb: _leftPeak,
          rmsDb: _leftRms,
          holdDb: _leftHold,
        ),
        const SizedBox(height: 4),
        _ChannelMeter(
          label: 'R',
          peakDb: _rightPeak,
          rmsDb: _rightRms,
          holdDb: _rightHold,
        ),
      ],
    );
  }

  /// Color segun el nivel: verde con margen, ambar cerca del limite, rojo
  /// cuando ya hay riesgo de recorte.
  static Color _colorFor(double db) {
    if (db >= -3) return AppColors.meterHot;
    if (db >= -12) return AppColors.meterWarn;
    return AppColors.meterSafe;
  }

  static String _dbText(double db) =>
      db <= floorDb ? '-∞' : db.toStringAsFixed(1);
}

/// Una barra con su etiqueta (L o R) y sus lecturas de pico y RMS.
class _ChannelMeter extends StatelessWidget {
  const _ChannelMeter({
    required this.label,
    required this.peakDb,
    required this.rmsDb,
    required this.holdDb,
  });

  final String label;
  final double peakDb;
  final double rmsDb;
  final double holdDb;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 12,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: VuMeter._colorFor(holdDb),
            ),
          ),
        ),
        // Sin `const` a proposito: el painter recibe los niveles actuales, que
        // cambian en cada fotograma. Hacerlo constante congelaria el vumetro.
        Expanded(
          child: SizedBox(
            height: 20,
            child: CustomPaint(
              painter: _MeterPainter(peakDb: peakDb, rmsDb: rmsDb),
              size: Size.infinite,
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 76,
          child: Text(
            '${VuMeter._dbText(holdDb)} dBFS',
            textAlign: TextAlign.end,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.mono.copyWith(
              fontSize: 10.5,
              color: VuMeter._colorFor(holdDb),
            ),
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: 64,
          child: Text(
            'RMS ${VuMeter._dbText(rmsDb)}',
            textAlign: TextAlign.end,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.mono.copyWith(
              fontSize: 10.5,
              color: AppColors.textMuted,
            ),
          ),
        ),
      ],
    );
  }
}

class _MeterPainter extends CustomPainter {
  _MeterPainter({required this.peakDb, required this.rmsDb});

  final double peakDb;
  final double rmsDb;

  /// Numero de segmentos del vumetro.
  static const int segments = 32;

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 2.0;
    final segWidth = (size.width - gap * (segments - 1)) / segments;
    if (segWidth <= 0) return;
    final radius = Radius.circular(math.min(3, segWidth / 2));

    // Posicion normalizada de 0 a 1 para un nivel en dBFS.
    double norm(double db) {
      final clamped = db.clamp(VuMeter.floorDb, VuMeter.ceilDb);
      return (clamped - VuMeter.floorDb) / (VuMeter.ceilDb - VuMeter.floorDb);
    }

    final peakNorm = norm(peakDb);
    final rmsNorm = norm(rmsDb);

    for (var i = 0; i < segments; i++) {
      final segNorm = (i + 1) / segments;
      final dbAtSegment =
          VuMeter.floorDb + segNorm * (VuMeter.ceilDb - VuMeter.floorDb);

      final active = segNorm <= peakNorm;
      // El RMS se pinta mas brillante para distinguirlo del pico.
      final isRms = segNorm <= rmsNorm;

      Color color;
      if (active) {
        color = VuMeter._colorFor(dbAtSegment);
        if (isRms) color = color.withValues(alpha: 1.0);
      } else {
        // Segmento apagado: se ve la escala pero sin llamar la atencion.
        color = AppColors.surfaceAlt;
      }

      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(i * (segWidth + gap), 0, segWidth, size.height),
        radius,
      );
      canvas.drawRRect(rect, Paint()..color = color);

      // Marca de referencia en -12 y -3 dBFS.
      if (dbAtSegment.abs() < 2.5 || (dbAtSegment + 12).abs() < 1.0) {
        canvas.drawLine(
          Offset(rect.left, size.height),
          Offset(rect.right, size.height),
          Paint()
            ..color = AppColors.background.withValues(alpha: 0.8)
            ..strokeWidth = 2,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MeterPainter old) =>
      old.peakDb != peakDb || old.rmsDb != rmsDb;
}
