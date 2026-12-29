import 'dart:async';

// flutter_quill utilise encore cette bibliothèque : passer à material_ui avec lui.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Affiche une première image immédiatement, puis charge les données.
///
/// Android garde le logo de démarrage tant que Flutter n’a rien dessiné. Le
/// chargement ne doit donc jamais précéder `runApp` : une erreur ou une lenteur
/// y laisserait l’application bloquée sur le logo, sans aucune explication.
class StartupPage<T> extends StatefulWidget {
  const StartupPage({
    required this.load,
    required this.builder,
    this.timeout = const Duration(seconds: 20),
    super.key,
  });

  final Future<T> Function() load;
  final Widget Function(T data) builder;
  final Duration timeout;

  @override
  State<StartupPage<T>> createState() => _StartupPageState<T>();
}

class _StartupPageState<T> extends State<StartupPage<T>> {
  late Future<T> _loading;

  @override
  void initState() {
    super.initState();
    // Laisse la première image s’afficher avant de lire les données.
    _loading = WidgetsBinding.instance.endOfFrame.then((_) => _load());
  }

  Future<T> _load() => Future<T>.sync(widget.load).timeout(widget.timeout);

  void _retry() {
    setState(() {
      _loading = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _loading,
      builder: (context, snapshot) {
        final isDone = snapshot.connectionState == ConnectionState.done;
        if (isDone && !snapshot.hasError) {
          return widget.builder(snapshot.data as T);
        }
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFFB9472E),
            ),
            scaffoldBackgroundColor: const Color(0xFFFFFBF8),
          ),
          home: Scaffold(
            body: SafeArea(
              child: Center(
                child: isDone
                    ? _StartupError(error: snapshot.error!, onRetry: _retry)
                    : const CircularProgressIndicator(),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _StartupError extends StatelessWidget {
  const _StartupError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Column(
        children: [
          const Icon(Icons.error_outline_rounded, size: 64),
          const SizedBox(height: 16),
          Text(
            'Impossible de charger les recettes',
            style: Theme.of(context).textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          const Text(
            'Vos données n’ont pas été modifiées. Réessayez, puis transmettez '
            'le message ci-dessous si le problème persiste.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          SelectableText(
            error.toString(),
            maxLines: 8,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: onRetry, child: const Text('Réessayer')),
        ],
      ),
    );
  }
}
