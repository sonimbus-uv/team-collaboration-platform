import 'dart:math' as math;

import 'package:flutter/material.dart';

// Coordinates and Unicode values match the desktop reaction artwork.
const reactionArtwork = {
  '👋': (label: 'Hola', frame: Rect.fromLTWH(148, 157, 367, 320)),
  '😍': (label: 'Me encanta', frame: Rect.fromLTWH(641, 157, 293, 281)),
  '😡': (label: 'Enojo', frame: Rect.fromLTWH(1107, 157, 306, 281)),
  '👍': (label: 'Me gusta', frame: Rect.fromLTWH(1599, 174, 267, 251)),
  '👎': (label: 'No me gusta', frame: Rect.fromLTWH(182, 646, 265, 251)),
  '😴': (label: 'Sueño', frame: Rect.fromLTWH(632, 621, 311, 296)),
  '🎉': (label: 'Buen trabajo', frame: Rect.fromLTWH(1092, 621, 337, 300)),
  '😮': (label: 'Sorpresa', frame: Rect.fromLTWH(1589, 626, 289, 281)),
  '😢': (label: 'Tristeza', frame: Rect.fromLTWH(173, 1096, 285, 281)),
  '🤔': (label: 'Pensando', frame: Rect.fromLTWH(636, 1083, 303, 320)),
  '😎': (label: 'Genial', frame: Rect.fromLTWH(1101, 1089, 333, 314)),
  '😆': (label: 'Risa', frame: Rect.fromLTWH(1578, 1096, 297, 281)),
};

class ReactionGraphic extends StatelessWidget {
  const ReactionGraphic(this.emoji, {super.key, required this.size});

  final String emoji;
  final double size;

  @override
  Widget build(BuildContext context) {
    final frame = reactionArtwork[emoji]?.frame;
    if (frame == null) return Text(emoji, style: TextStyle(fontSize: size));

    final scale = size / math.max(frame.width, frame.height);
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: SizedBox(
          width: frame.width * scale,
          height: frame.height * scale,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(size * .17),
            child: Stack(
              children: [
                Positioned(
                  left: -frame.left * scale,
                  top: -frame.top * scale,
                  width: 2048 * scale,
                  height: 1536 * scale,
                  child: Image.asset(
                    'assets/reactions/sonimbus.png',
                    fit: BoxFit.fill,
                    cacheWidth: 1024,
                    excludeFromSemantics: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
