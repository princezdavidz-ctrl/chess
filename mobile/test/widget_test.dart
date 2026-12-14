import 'package:flutter_test/flutter_test.dart';

import 'package:chess_underground/main.dart';

void main() {
  testWidgets('shows the app splash screen', (WidgetTester tester) async {
    await tester.pumpWidget(const ChessUndergroundApp());

    expect(find.text('CHESS UNDERGROUND'), findsOneWidget);
    expect(find.text('Play. Compete. Improve.'), findsOneWidget);
  });
}
