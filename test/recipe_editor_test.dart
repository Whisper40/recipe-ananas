// flutter_quill utilise encore cette bibliothèque : passer à material_ui avec lui.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:recette_box/screens/recipe_editor_page.dart';

void main() {
  testWidgets('monte les éditeurs vides pour une nouvelle recette', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: RecipeEditorPage()));
    await tester.pump();

    final scrollable = find.byType(Scrollable).first;
    await tester.drag(scrollable, const Offset(0, -700));
    await tester.pump();
    expect(find.byType(QuillRawEditor), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  group('deux blocs de texte', () {
    final ingredients = find.byType(QuillRawEditor).at(0);
    final description = find.byType(QuillRawEditor).at(1);

    QuillController controllerOf(WidgetTester tester, Finder editor) =>
        tester.widget<QuillRawEditor>(editor).controller;
    bool hasFocus(WidgetTester tester, Finder editor) =>
        tester.widget<QuillRawEditor>(editor).config.focusNode.hasFocus;
    String textOf(WidgetTester tester, Finder editor) =>
        controllerOf(tester, editor).document.toPlainText();
    Offset startOf(WidgetTester tester, Finder editor) =>
        tester.getTopLeft(editor) + const Offset(30, 24);

    /// Simule le clavier : remplace la sélection du bloc relié au clavier.
    Future<void> type(WidgetTester tester, String text) async {
      final state = tester.testTextInput.editingState!;
      final value = TextEditingValue.fromJSON(state);
      tester.testTextInput.updateEditingValue(
        value.replaced(value.selection, text),
      );
      await tester.pump();
    }

    Future<void> openWithFocusOnIngredients(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1000, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: RecipeEditorPage()));
      await tester.pump();
      controllerOf(
        tester,
        ingredients,
      ).replaceText(0, 0, 'farine', const TextSelection.collapsed(offset: 6));
      controllerOf(tester, description).replaceText(
        0,
        0,
        'melanger doucement',
        const TextSelection.collapsed(offset: 0),
      );
      await tester.pump();
      await tester.tapAt(startOf(tester, ingredients));
      await tester.pump(const Duration(seconds: 1));
      expect(hasFocus(tester, ingredients), isTrue);
    }

    testWidgets('supprimer agit sur le bloc où le texte est sélectionné', (
      tester,
    ) async {
      await openWithFocusOnIngredients(tester);

      await tester.longPressAt(startOf(tester, description));
      await tester.pump(const Duration(seconds: 1));
      expect(
        controllerOf(tester, description).selection,
        const TextSelection(baseOffset: 0, extentOffset: 8),
      );
      expect(hasFocus(tester, description), isTrue);
      expect(hasFocus(tester, ingredients), isFalse);

      await type(tester, '');
      expect(textOf(tester, description), ' doucement\n');
      expect(textOf(tester, ingredients), 'farine\n');
    });

    testWidgets('garde le focus quand la page se reconstruit', (tester) async {
      await openWithFocusOnIngredients(tester);

      await tester.tap(find.byTooltip('3 étoiles'));
      await tester.pump();
      expect(hasFocus(tester, ingredients), isTrue);
    });

    for (final (name, on, off, attribute) in [
      ('gras', 'Mettre en gras', 'Désactiver le gras', Attribute.bold),
      (
        'souligné',
        'Souligner le texte',
        'Désactiver le soulignement',
        Attribute.underline,
      ),
    ]) {
      testWidgets('$name : s’applique puis se retire de la sélection', (
        tester,
      ) async {
        await openWithFocusOnIngredients(tester);
        await tester.longPressAt(startOf(tester, description));
        await tester.pump(const Duration(seconds: 1));

        await tester.tap(find.byTooltip(on).at(1));
        await tester.pump();
        expect(controllerOf(tester, description).document.toDelta().toJson(), [
          {
            'insert': 'melanger',
            'attributes': {attribute.key: true},
          },
          {'insert': ' doucement\n'},
        ]);
        expect(controllerOf(tester, ingredients).document.toDelta().toJson(), [
          {'insert': 'farine\n'},
        ]);

        await tester.tap(find.byTooltip(off));
        await tester.pump();
        expect(controllerOf(tester, description).document.toDelta().toJson(), [
          {'insert': 'melanger doucement\n'},
        ]);
      });

      testWidgets('$name : le bouton d’un bloc y place le clavier', (
        tester,
      ) async {
        await openWithFocusOnIngredients(tester);

        await tester.tap(find.byTooltip(on).at(1));
        await tester.pump(const Duration(seconds: 1));
        expect(hasFocus(tester, description), isTrue);

        await type(tester, 'Bien ');
        expect(controllerOf(tester, description).document.toDelta().toJson(), [
          {
            'insert': 'Bien ',
            'attributes': {attribute.key: true},
          },
          {'insert': 'melanger doucement\n'},
        ]);
        expect(textOf(tester, ingredients), 'farine\n');
      });
    }
  });
}
