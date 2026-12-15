import 'package:flutter_test/flutter_test.dart';

import 'package:chess_underground/main.dart';

void main() {
  testWidgets('shows the Chess Underground splash screen', (WidgetTester tester) async {
    await tester.pumpWidget(const ChessUndergroundApp());

    expect(find.text('CHESS'), findsOneWidget);
    expect(find.text('UNDERGROUND'), findsOneWidget);
    expect(find.text('PLAY  ·  COMPETE  ·  IMPROVE'), findsOneWidget);
    expect(find.text('MAKE EVERY MOVE COUNT'), findsOneWidget);
  });
}
