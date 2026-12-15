import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/underground_theme.dart';
import '../../auth/presentation/player_auth_screen.dart';
import '../../navigation/presentation/chess_home_shell.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 1500), _openHome);
  }

  void _openHome() {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => PlayerAuthScreen(
          onAuthenticated: (authContext) {
            Navigator.of(authContext).pushReplacement(
              MaterialPageRoute<void>(builder: (_) => const ChessHomeShell()),
            );
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0, -.2),
                radius: 1.0,
                colors: [Color(0xFF352719), UndergroundColors.background, Color(0xFF050609)],
              ),
            ),
          ),
          Positioned.fill(
            child: CustomPaint(painter: _BoardPatternPainter()),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const UndergroundMark(size: 112, withGlow: true),
                const SizedBox(height: 24),
                const Text(
                  'CHESS',
                  style: TextStyle(color: UndergroundColors.ivory, fontSize: 34, height: 1, fontWeight: FontWeight.w900, letterSpacing: 5),
                ),
                const SizedBox(height: 3),
                const Text(
                  'UNDERGROUND',
                  style: TextStyle(color: UndergroundColors.goldBright, fontSize: 23, fontWeight: FontWeight.w900, letterSpacing: 2.1),
                ),
                const SizedBox(height: 12),
                const Text('PLAY  ·  COMPETE  ·  IMPROVE', style: TextStyle(color: UndergroundColors.muted, fontSize: 10, letterSpacing: 2.1, fontWeight: FontWeight.w700)),
                const SizedBox(height: 42),
                const SizedBox(width: 25, height: 25, child: CircularProgressIndicator(strokeWidth: 2.2, color: UndergroundColors.gold)),
              ],
            ),
          ),
          const Positioned(bottom: 34, left: 0, right: 0, child: Center(child: Text('MAKE EVERY MOVE COUNT', style: TextStyle(color: Colors.white38, fontSize: 9, letterSpacing: 2)))),
        ],
      ),
    );
  }
}

class _BoardPatternPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = UndergroundColors.gold.withValues(alpha: .035);
    const cell = 34.0;
    for (var row = 0; row < (size.height / cell).ceil(); row++) {
      for (var col = 0; col < (size.width / cell).ceil(); col++) {
        if ((row + col).isEven) {
          canvas.drawRect(Rect.fromLTWH(col * cell, row * cell, cell, cell), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
