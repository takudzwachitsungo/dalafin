import 'package:blobatar/flutter.dart';
import 'package:flutter/material.dart';

/// Each person's own blob with eyes (blobatar, drawn on the phone). The same
/// seed (the account email) always gives the same blob. It breathes and blinks.
class BlobAvatar extends StatelessWidget {
  const BlobAvatar({super.key, required this.seed, this.size = 56});
  final String seed;
  final double size;

  /// Tests turn the idle motion off so frames settle.
  static bool animate = true;

  @override
  Widget build(BuildContext context) => AnimatedBlobatar(
        name: seed,
        size: size,
        animation: BlobatarAnimation.always,
        active: animate,
        semanticLabel: 'Your avatar',
        options: const BlobatarOptions(background: Backdrop.circle),
      );
}
