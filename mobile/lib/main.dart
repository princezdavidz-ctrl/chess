import 'package:chess_interface/providers/chess_board_provider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'features/navigation/presentation/chess_home_shell.dart';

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
      theme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFB98B45),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF101216),
        useMaterial3: true,
      ),
      home: const ChessHomeShell(),
    );
  }
}
