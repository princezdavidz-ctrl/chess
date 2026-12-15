import 'package:chess_interface/providers/chess_board_provider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/theme/underground_theme.dart';
import 'features/splash/presentation/splash_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ListenableProvider(
      create: (_) => ChessBoardProvider(),
      child: const ChessUndergroundApp(),
    ),
  );
}

class ChessUndergroundApp extends StatelessWidget {
  const ChessUndergroundApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chess Underground',
      debugShowCheckedModeBanner: false,
      theme: UndergroundTheme.dark,
      home: const SplashScreen(),
    );
  }
}
