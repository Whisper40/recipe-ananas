// flutter_quill utilise encore cette bibliothèque : passer à material_ui avec lui.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:recette_box/models/recipe.dart';
import 'package:recette_box/screens/home_page.dart';
import 'package:recette_box/screens/recipe_editor_page.dart';
import 'package:recette_box/services/recipe_repository.dart';
import 'package:recette_box/services/update_checker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('des recettes importées sans identifiant restent distinctes', () {
    final recipes = RecipeRepository().parseBackup('''
      [
        {"title": "Tarte", "lastModifiedDate": "2026-05-23 10:00:00"},
        {"title": "Soupe", "lastModifiedDate": "2026-05-23 10:00:00"},
        {"title": "Salade", "id": "a"},
        {"title": "Gratin", "id": "a"}
      ]
    ''');

    expect(recipes, hasLength(4));
    expect(recipes.map((recipe) => recipe.id).toSet(), hasLength(4));
  });

  testWidgets('une photo illisible n’empêche pas d’ouvrir la recette', (
    tester,
  ) async {
    final recipe = Recipe.create(
      title: 'Tarte',
      ingredients: '',
      description: '',
      rating: 0,
      imageBase64: 'https://example.com/tarte.png',
    );
    await tester.pumpWidget(
      MaterialApp(home: RecipeEditorPage(recipe: recipe)),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Tarte'), findsOneWidget);
  });

  testWidgets('une catégorie existante n’est pas affichée en double', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: RecipeEditorPage(
          categories: const ['Dessert'],
          onCreateCategory: () async => 'Dessert',
        ),
      ),
    );
    final addButton = find.text('Nouvelle catégorie');
    await tester.scrollUntilVisible(
      addButton,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(addButton);
    await tester.pump();

    expect(find.widgetWithText(FilterChip, 'Dessert'), findsOneWidget);
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Dessert'))
          .selected,
      isTrue,
    );
  });

  testWidgets('créer une catégorie ferme la boîte de dialogue sans erreur', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final repository = RecipeRepository();
    await repository.init();
    await tester.pumpWidget(
      MaterialApp(home: HomePage(repository: repository)),
    );
    await tester.tap(find.text('Créer une catégorie'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Apéro');
    await tester.tap(find.text('Créer'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(repository.categories, ['Apéro']);
  });

  testWidgets('un téléchargement échoué affiche une erreur', (tester) async {
    final checker = UpdateChecker(
      owner: 'o',
      repo: 'r',
      client: MockClient((_) async => http.Response('', 404)),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => checker.downloadAndInstall(
                context,
                GitHubRelease(
                  tagName: 'v9.0.0',
                  downloadUrl: 'https://example.com/app.apk',
                  body: '',
                  createdAt: DateTime(2026),
                ),
                onInstallComplete: () {},
              ),
              child: const Text('Installer'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Installer'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Téléchargement impossible'), findsOneWidget);
    await tester.tap(find.text('Fermer'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });
}
