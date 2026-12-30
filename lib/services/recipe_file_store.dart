import 'dart:convert';
import 'dart:io';

import '../models/recipe.dart';

/// Stocke les recettes dans un fichier JSON léger et chaque photo à part.
///
/// Les lectures et écritures sont synchrones pour que deux enregistrements ne
/// puissent pas s’entremêler ; seules les nouvelles photos sont écrites.
class RecipeFileStore {
  RecipeFileStore(Directory root)
    : _directory = Directory('${root.path}/recipes');

  final Directory _directory;

  File get _dataFile => File('${_directory.path}/recipes.json');
  File get _legacyFile => File('${_directory.path}/legacy_recipes_v1.json');
  Directory get _imagesDirectory => Directory('${_directory.path}/images');

  bool get exists => _dataFile.existsSync();

  ({List<Recipe> recipes, List<String> categories}) read() {
    final data = jsonDecode(_dataFile.readAsStringSync());
    if (data is! Map || data['recipes'] is! List) {
      throw const FormatException('Fichier de recettes illisible.');
    }
    final recipes = (data['recipes'] as List).whereType<Map>().map((item) {
      final json = Map<String, dynamic>.from(item);
      final recipe = Recipe.fromJson(json);
      final imageFile = json['imageFile'];
      return imageFile is String
          ? recipe.withImagePath('${_imagesDirectory.path}/$imageFile')
          : recipe;
    }).toList();
    final categories = data['categories'];
    return (
      recipes: recipes,
      categories: categories is List
          ? categories.map((item) => item.toString()).toList()
          : <String>[],
    );
  }

  /// Enregistre tout et retourne les recettes, photos remplacées par leur
  /// chemin. Les anciennes données restent intactes si une écriture échoue.
  List<Recipe> write(List<Recipe> recipes, List<String> categories) {
    _imagesDirectory.createSync(recursive: true);
    final prefix = DateTime.now().microsecondsSinceEpoch;
    final stored = <Recipe>[];
    final usedImages = <String>{};
    final items = <Map<String, dynamic>>[];
    for (var index = 0; index < recipes.length; index++) {
      final recipe = _storeImage(recipes[index], '$prefix-$index');
      stored.add(recipe);
      final json = recipe.toJson();
      if (recipe.imagePath case final path?) {
        final name = path.split('/').last;
        usedImages.add(name);
        json['imageFile'] = name;
      }
      items.add(json);
    }

    final temporary = File('${_dataFile.path}.tmp');
    temporary.writeAsStringSync(
      jsonEncode({'version': 2, 'categories': categories, 'recipes': items}),
      flush: true,
    );
    temporary.renameSync(_dataFile.path);
    _deleteUnusedImages(usedImages);
    return stored;
  }

  /// Reprend la chaîne unique des anciennes versions, conservée telle quelle
  /// dans un fichier au cas où elle serait à nouveau nécessaire.
  void migrate(String encoded, List<String>? categories) {
    _directory.createSync(recursive: true);
    _legacyFile.writeAsStringSync(encoded, flush: true);

    var recipes = <Recipe>[];
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is List) {
        recipes = decoded
            .whereType<Map>()
            .map((item) => Recipe.fromJson(Map<String, dynamic>.from(item)))
            .where((recipe) => recipe.title.isNotEmpty)
            .toList();
      }
    } on FormatException {
      // Données illisibles : l’original reste dans le fichier de secours.
    }
    write(
      recipes,
      Recipe.normaliseCategories(
        categories ?? recipes.expand((recipe) => recipe.categories),
      ),
    );
    if (read().recipes.length != recipes.length) {
      _dataFile.deleteSync();
      throw StateError('La reprise des recettes est incomplète.');
    }
  }

  Recipe _storeImage(Recipe recipe, String name) {
    final encoded = recipe.imageBase64;
    if (encoded == null || encoded.isEmpty) return recipe;
    final List<int> bytes;
    try {
      bytes = base64Decode(encoded);
    } on FormatException {
      // Ce n’est pas une photo (une URL, par exemple) : garder la valeur.
      return recipe;
    }
    final file = File('${_imagesDirectory.path}/$name');
    file.writeAsBytesSync(bytes, flush: true);
    return recipe.withImagePath(file.path);
  }

  void _deleteUnusedImages(Set<String> usedImages) {
    try {
      for (final file in _imagesDirectory.listSync().whereType<File>()) {
        if (!usedImages.contains(file.path.split('/').last)) file.deleteSync();
      }
    } on FileSystemException {
      // Une photo inutile de plus n’empêche pas l’enregistrement.
    }
  }
}
