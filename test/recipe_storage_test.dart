import 'dart:convert';
import 'dart:io';

// flutter_quill utilise encore cette bibliothèque : passer à material_ui avec lui.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:recette_box/models/recipe.dart';
import 'package:recette_box/screens/home_page.dart';
import 'package:recette_box/services/recipe_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _legacyKey = 'recette_box_recipes_v1';
const _legacyCategoriesKey = 'recette_box_categories_v1';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('stockage'));
  tearDown(() => root.deleteSync(recursive: true));

  Future<RecipeRepository> open() async {
    final repository = RecipeRepository(directory: () async => root);
    await repository.init();
    return repository;
  }

  List<File> images() =>
      Directory('${root.path}/recipes/images').listSync().cast<File>();

  Recipe recipe(String title, {String? image}) => Recipe.create(
    title: title,
    ingredients: 'Ingrédients de $title',
    description: 'Cuire.',
    rating: 3,
    categories: ['Dessert'],
    imageBase64: image,
  );

  test('les données des anciennes versions sont reprises sans perte', () async {
    final legacy = jsonEncode([
      {
        'id': '1',
        'title': 'Tarte',
        'ingredients': 'Pommes',
        'description': 'Cuire.',
        'rating': 4,
        'categories': ['Dessert'],
        'imageBase64': base64Encode([1, 2, 3]),
        'updatedAt': '2026-08-05T12:00:00.000',
      },
      {'id': '2', 'title': 'Soupe', 'imageBase64': 'https://example.com/a.png'},
      {'id': '3', 'title': 'Salade'},
    ]);
    SharedPreferences.setMockInitialValues({
      _legacyKey: legacy,
      _legacyCategoriesKey: ['Dessert', 'Vide'],
      'recette_box_update_channel_v1': 'beta',
    });

    for (final repository in [await open(), await open()]) {
      expect(repository.recipes.map((item) => item.title), [
        'Tarte',
        'Soupe',
        'Salade',
      ]);
      expect(repository.categories, ['Dessert', 'Vide']);
      final tarte = repository.recipes.first;
      expect(tarte.ingredients, 'Pommes');
      expect(tarte.rating, 4);
      expect(tarte.updatedAt, DateTime(2026, 8, 5, 12));
      expect(File(tarte.imagePath!).readAsBytesSync(), [1, 2, 3]);
      expect(repository.recipes[1].imageBase64, 'https://example.com/a.png');
    }

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getKeys(), {'recette_box_update_channel_v1'});
    expect(
      File('${root.path}/recipes/legacy_recipes_v1.json').readAsStringSync(),
      legacy,
    );
  });

  test('une reprise impossible conserve les anciennes données', () async {
    SharedPreferences.setMockInitialValues({
      _legacyKey: '[{"id": "1", "title": "Tarte"}]',
    });
    // Un fichier à la place du dossier fait échouer l’écriture.
    final blocker = File('${root.path}/recipes')..writeAsStringSync('');
    await expectLater(open(), throwsA(isA<FileSystemException>()));
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString(_legacyKey), contains('Tarte'));

    blocker.deleteSync();
    expect((await open()).recipes.single.title, 'Tarte');
  });

  test('des données illisibles restent dans le fichier de secours', () async {
    SharedPreferences.setMockInitialValues({_legacyKey: '[{"title": "Tar'});
    expect((await open()).recipes, isEmpty);
    expect(
      File('${root.path}/recipes/legacy_recipes_v1.json').readAsStringSync(),
      '[{"title": "Tar',
    );
  });

  test('modifier une recette garde, remplace ou retire sa photo', () async {
    SharedPreferences.setMockInitialValues({});
    final repository = await open();
    await repository.upsert(recipe('Tarte', image: base64Encode([1])));
    final path = repository.recipes.single.imagePath;

    await repository.upsert(repository.recipes.single.copyWith(rating: 5));
    expect(repository.recipes.single.imagePath, path);

    await repository.upsert(
      repository.recipes.single.copyWith(imageBase64: base64Encode([2])),
    );
    expect(images().single.readAsBytesSync(), [2]);
    expect((await open()).recipes.single.rating, 5);

    await repository.upsert(
      repository.recipes.single.copyWith(clearImage: true),
    );
    expect(images(), isEmpty);
    expect((await open()).recipes.single.imagePath, isNull);
  });

  test('une sauvegarde contient les photos et se restaure', () async {
    SharedPreferences.setMockInitialValues({});
    final repository = await open();
    await repository.upsert(recipe('Tarte', image: base64Encode([1, 2])));

    final backup = repository.parseBackupData(repository.exportJson());
    expect(backup.recipes.single.imageBase64, base64Encode([1, 2]));
    await repository.saveAll(backup.recipes, categories: backup.categories);
    expect(images().single.readAsBytesSync(), [1, 2]);
    expect((await open()).categories, ['Dessert']);
  });

  testWidgets('la photo enregistrée survit à une modification', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final repository = await open();
    const pixel =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
    await repository.upsert(recipe('Tarte', image: pixel));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(repository: repository)),
    );
    expect(find.byType(Image), findsOneWidget);

    await tester.tap(find.text('Tarte'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    await tester.tap(find.byTooltip('Modifier la recette'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(images().single.readAsBytesSync(), base64Decode(pixel));
    expect(repository.recipes.single.imagePath, images().single.path);
  });
}
