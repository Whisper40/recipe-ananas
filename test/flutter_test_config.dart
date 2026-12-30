import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:recette_box/services/recipe_repository.dart';

/// Donne à chaque dépôt créé dans un test son propre dossier vide.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final root = Directory.systemTemp.createTempSync('recette_box_test');
  RecipeRepository.defaultDirectory = () async => root.createTempSync();
  tearDownAll(() => root.deleteSync(recursive: true));
  await testMain();
}
