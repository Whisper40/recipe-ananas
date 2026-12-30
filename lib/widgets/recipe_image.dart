import 'dart:convert';
import 'dart:io';

// flutter_quill utilise encore cette bibliothèque : passer à material_ui avec lui.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Photo d’une recette, lue dans son fichier ou depuis une valeur base64 qui
/// n’est pas encore enregistrée. [placeholder] remplace une photo absente ou
/// illisible.
class RecipeImage extends StatelessWidget {
  const RecipeImage({
    required this.imageBase64,
    required this.imagePath,
    required this.height,
    required this.placeholder,
    this.width,
    super.key,
  });

  final String? imageBase64;
  final String? imagePath;
  final double? width;
  final double height;
  final Widget placeholder;

  @override
  Widget build(BuildContext context) {
    final ImageProvider source;
    if (imageBase64 case final encoded? when encoded.isNotEmpty) {
      try {
        source = MemoryImage(base64Decode(encoded));
      } on FormatException {
        // Une sauvegarde externe peut contenir une image qui n’est pas en base64.
        return placeholder;
      }
    } else if (imagePath case final path?) {
      source = FileImage(File(path));
    } else {
      return placeholder;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // Décoder à la taille affichée : une photo d’appareil pleine définition
        // occupe sinon des dizaines de Mo en mémoire.
        final ratio = MediaQuery.devicePixelRatioOf(context);
        final displayWidth = width ?? constraints.maxWidth;
        final side = displayWidth > height ? displayWidth : height;
        final pixels = (side * ratio * 2).ceil();
        return Image(
          image: ResizeImage(
            source,
            width: pixels,
            height: pixels,
            policy: ResizeImagePolicy.fit,
          ),
          width: displayWidth,
          height: height,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => placeholder,
        );
      },
    );
  }
}
