import 'package:flutter/material.dart';
import 'utils/app_state.dart';
import 'ui/editor_screen.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    // We create the state here. In a real app, use Provider/Riverpod.
    final appState = AppState();

    return MaterialApp(
      title: 'PDF edit',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: EditorScreen(appState: appState),
    );
  }
}