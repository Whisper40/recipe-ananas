import 'dart:async';

// flutter_quill utilise encore cette bibliothèque : passer à material_ui avec lui.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:recette_box/main.dart' as app;
import 'package:recette_box/screens/home_page.dart';
import 'package:recette_box/screens/startup_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('main affiche une image puis la page d’accueil', (tester) async {
    SharedPreferences.setMockInitialValues({});
    app.main();
    await tester.pump();
    expect(find.byType(StartupPage<app.RecipeBoxApp>), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(HomePage), findsOneWidget);
    // Laisse expirer les délais de la vérification de mise à jour.
    await tester.pump(const Duration(seconds: 20));
  });

  testWidgets('une erreur est affichée et le chargement peut être relancé', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      StartupPage<String>(
        load: () async {
          attempts++;
          if (attempts == 1) throw StateError('stockage illisible');
          return 'prêt';
        },
        builder: (data) => MaterialApp(home: Text(data)),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.textContaining('stockage illisible'), findsOneWidget);

    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(find.text('prêt'), findsOneWidget);
  });

  testWidgets('un chargement sans réponse finit par afficher une erreur', (
    tester,
  ) async {
    await tester.pumpWidget(
      StartupPage<String>(
        load: () => Completer<String>().future,
        builder: Text.new,
        timeout: const Duration(seconds: 2),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('Impossible de charger les recettes'), findsOneWidget);
  });
}
